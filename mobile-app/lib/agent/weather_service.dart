import 'dart:async';
import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import '../rules/rust_rules.dart';
import '../rules/rust_weather.dart';

/// Why the device could not be located, so the agent can tell the user
/// something actionable instead of one catch-all message.
///
/// The previous version collapsed every failure into "permission denied or
/// location services are off", which made a GPS timeout indoors
/// indistinguishable from a real denial — the user sees the app ask for a
/// location even though they granted permission, with no way to tell why.
enum LocationFailure { servicesOff, denied, deniedForever, timedOut, unknown }

/// Ports the desktop agent's `tools/weather.py` — free, keyless geocoding
/// (Nominatim) + weather (Open-Meteo) APIs. Stripe rust risk comes from the
/// infection-event model the spray rules use (see [buildWeatherReport]), not
/// the desktop agent's old temperature/rain heuristic.
///
/// Desktop always requires a typed location name (its system prompt tells
/// the LLM to ask the farmer for one). On a phone that's an unnecessary
/// step — [getWeatherReportForCurrentLocation] reads the device's GPS
/// directly, and the agent only falls back to asking for a location name
/// when permission/GPS aren't available (see WheatAgentService).
class WeatherService {
  static const _nominatimSearchUrl = 'https://nominatim.openstreetmap.org/search';
  static const _nominatimReverseUrl = 'https://nominatim.openstreetmap.org/reverse';
  static const _openMeteoUrl = 'https://api.open-meteo.com/v1/forecast';

  // Nominatim's usage policy requires a descriptive User-Agent identifying
  // the application (not a browser string) for non-browser API clients.
  static const _userAgent = 'WheatAgentMobile/1.0 (wheat rust research app)';

  Future<({double lat, double lon})?> _getCoordinates(String location) async {
    final uri = Uri.parse(_nominatimSearchUrl).replace(queryParameters: {
      'q': location,
      'format': 'json',
      'limit': '1',
    });
    final response = await http.get(uri, headers: {'User-Agent': _userAgent});
    if (response.statusCode != 200) return null;

    final data = jsonDecode(response.body) as List;
    if (data.isEmpty) return null;

    final first = data.first as Map<String, dynamic>;
    return (
      lat: double.parse(first['lat'] as String),
      lon: double.parse(first['lon'] as String),
    );
  }

  /// Best-effort human-readable name for GPS coordinates (e.g. "Lahore,
  /// Punjab, Pakistan"), for labeling a device-location report. Falls back
  /// to null on any failure — the caller labels with raw coordinates then.
  Future<String?> _reverseGeocode(double lat, double lon) async {
    try {
      final uri = Uri.parse(_nominatimReverseUrl).replace(queryParameters: {
        'lat': lat.toString(),
        'lon': lon.toString(),
        'format': 'json',
      });
      final response = await http.get(uri, headers: {'User-Agent': _userAgent});
      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final address = data['address'] as Map<String, dynamic>?;
      final parts = [
        address?['city'] ?? address?['town'] ?? address?['village'] ?? address?['county'],
        address?['state'],
        address?['country'],
      ].whereType<String>().toList();
      if (parts.isNotEmpty) return parts.join(', ');
      return data['display_name'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Returns the device's coordinates, or the reason it could not.
  ///
  /// [requestPermission] false never shows the system prompt (scans use this:
  /// the farmer is asked once, with an explanation, during onboarding).
  Future<({double lat, double lon})?> getDeviceLocation({
    void Function(LocationFailure reason)? onFailure,
    bool requestPermission = true,
  }) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      // Distinct from permission: the user can have granted the app location
      // access while the OS location toggle is off entirely.
      onFailure?.call(LocationFailure.servicesOff);
      return null;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied && requestPermission) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      onFailure?.call(LocationFailure.denied);
      return null;
    }
    if (permission == LocationPermission.deniedForever) {
      onFailure?.call(LocationFailure.deniedForever);
      return null;
    }

    // Try the cached fix FIRST. getCurrentPosition waits for a fresh satellite
    // fix, which routinely exceeds any sane timeout indoors or on a cold GPS —
    // the single most common reason a permission-granted device still fails to
    // locate. For weather over a whole district, a fix from a few minutes ago
    // is as good as a new one.
    try {
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) return (lat: last.latitude, lon: last.longitude);
    } catch (_) {
      // Fall through to a live fix.
    }

    try {
      final position = await Geolocator.getCurrentPosition(
        // `reduced`/city-block accuracy is satisfied far faster than `medium`
        // and is ample for a weather lookup.
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.low),
      ).timeout(const Duration(seconds: 20));
      return (lat: position.latitude, lon: position.longitude);
    } on TimeoutException {
      onFailure?.call(LocationFailure.timedOut);
      return null;
    } catch (_) {
      onFailure?.call(LocationFailure.unknown);
      return null;
    }
  }

  Future<({Map<String, double?> summary, HourlyWeather past})> _getOpenMeteoData(double lat, double lon) async {
    final uri = Uri.parse(_openMeteoUrl).replace(queryParameters: {
      'latitude': lat.toString(),
      'longitude': lon.toString(),
      'past_days': '3',
      'forecast_days': '1',
      'hourly':
          'precipitation,soil_moisture_0_to_1cm,temperature_2m,relative_humidity_2m,wind_speed_10m',
      'daily': 'temperature_2m_max,temperature_2m_min,precipitation_sum',
      // Local times, so the forecast hours can be told apart from past ones.
      'timezone': 'auto',
    });
    final response = await http.get(uri);
    if (response.statusCode != 200) {
      throw Exception('Open-Meteo API request failed with status ${response.statusCode}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final hourly = (data['hourly'] as Map<String, dynamic>?) ?? {};
    final daily = (data['daily'] as Map<String, dynamic>?) ?? {};

    double avg(List<dynamic>? values) {
      if (values == null || values.isEmpty) return 0;
      final nums = values.whereType<num>();
      if (nums.isEmpty) return 0;
      return nums.reduce((a, b) => a + b) / nums.length;
    }

    double? first(List<dynamic>? values) =>
        (values != null && values.isNotEmpty) ? (values.first as num?)?.toDouble() : null;

    // Infection events can only be judged on hours that have happened.
    final times = (hourly['time'] as List?)?.cast<String>() ?? const [];
    final now = DateTime.now();
    final pastCount = times.where((t) => !DateTime.parse(t).isAfter(now)).length;
    List<double?> past(String k) =>
        ((hourly[k] as List?) ?? const []).take(pastCount).map((e) => (e as num?)?.toDouble()).toList();

    return (
      summary: {
        'avg_precipitation': avg(hourly['precipitation'] as List<dynamic>?),
        'avg_soil_moisture': avg(hourly['soil_moisture_0_to_1cm'] as List<dynamic>?),
        'avg_temperature': avg(hourly['temperature_2m'] as List<dynamic>?),
        'avg_humidity': avg(hourly['relative_humidity_2m'] as List<dynamic>?),
        'avg_wind_speed': avg(hourly['wind_speed_10m'] as List<dynamic>?),
        'daily_temp_max': first(daily['temperature_2m_max'] as List<dynamic>?),
        'daily_temp_min': first(daily['temperature_2m_min'] as List<dynamic>?),
        'daily_precipitation': first(daily['precipitation_sum'] as List<dynamic>?),
      },
      past: HourlyWeather(tempC: past('temperature_2m'), rh: past('relative_humidity_2m'), rainMm: past('precipitation')),
    );
  }

  /// Returns a formatted weather + rust-risk report for a typed [location]
  /// name, mirroring desktop's `weather_info_tool` output text.
  Future<String> getWeatherReport(String location) async {
    final coords = await _getCoordinates(location);
    if (coords == null) {
      return 'Unable to find coordinates for location: $location. '
          'Please check if the location name is correct.';
    }
    try {
      return await _buildReport(location, coords.lat, coords.lon);
    } catch (e) {
      return 'Unable to fetch weather data for $location. Error: $e. '
          'Please check if the location is valid or try again later.';
    }
  }

  /// Same report, but for the device's current GPS location instead of a
  /// typed name. Returns null if location services/permission aren't
  /// available — the caller should fall back to asking for a location name.
  Future<String?> getWeatherReportForCurrentLocation({
    void Function(LocationFailure reason)? onFailure,
  }) async {
    final coords = await getDeviceLocation(onFailure: onFailure);
    if (coords == null) return null;
    final name = await _reverseGeocode(coords.lat, coords.lon) ?? 'your current location';
    try {
      return await _buildReport(name, coords.lat, coords.lon);
    } catch (e) {
      return 'Unable to fetch weather data for your current location. Error: $e.';
    }
  }

  Future<String> _buildReport(String label, double lat, double lon) async {
    final w = await _getOpenMeteoData(lat, lon);
    return buildWeatherReport(
      label: label,
      lat: lat,
      lon: lon,
      summary: w.summary,
      rust: assessRustWeather(w.past, rustThresholds),
    );
  }

  /// Same values as assets/rules/rust_rules.json `weather` (a test checks).
  static const rustThresholds = RustWeatherThresholds();
}

/// The text report the agent's weather tool returns. Pure, so the wording is
/// unit-tested.
///
/// Rust risk uses the same infection-event model as the farmer spray rules
/// (lib/rules/rust_weather.dart; El Jarroudi et al. 2017, rag_v4 rv4_0007):
/// RH above 92% at 4-16 C for 4+ hours in a row with almost no rain. It
/// replaces the desktop agent's old heuristic, which treated 15-25 C and rain
/// as favourable; the knowledge base says 10-18 C with dew, and heavy rain
/// washes spores off (rv4_0004, rv4_0008).
String buildWeatherReport({
  required String label,
  required double lat,
  required double lon,
  required Map<String, double?> summary,
  required RustWeatherResult rust,
  RustWeatherThresholds t = WeatherService.rustThresholds,
}) {
  final w = summary;
  final temp = w['avg_temperature'] ?? 0;
  final humidity = w['avg_humidity'] ?? 0;
  final precipitation = w['avg_precipitation'] ?? 0;
  final soilMoisture = w['avg_soil_moisture'] ?? 0;

  final buffer = StringBuffer()
    ..writeln('WEATHER INFORMATION FOR ${label.toUpperCase()}')
    ..writeln()
    ..writeln('COORDINATES:')
    ..writeln('  Latitude: ${lat.toStringAsFixed(4)} deg')
    ..writeln('  Longitude: ${lon.toStringAsFixed(4)} deg')
    ..writeln()
    ..writeln('TEMPERATURE:')
    ..writeln('  Current Average: ${temp.toStringAsFixed(1)}C')
    ..writeln('  Daily Maximum: ${(w['daily_temp_max'] ?? temp).toStringAsFixed(1)}C')
    ..writeln('  Daily Minimum: ${(w['daily_temp_min'] ?? temp).toStringAsFixed(1)}C')
    ..writeln()
    ..writeln('PRECIPITATION & MOISTURE:')
    ..writeln('  Average Precipitation: ${precipitation.toStringAsFixed(2)} mm/hour')
    ..writeln('  Daily Precipitation: ${(w['daily_precipitation'] ?? 0).toStringAsFixed(1)} mm')
    ..writeln('  Soil Moisture (0-1cm): ${soilMoisture.toStringAsFixed(3)} m3/m3')
    ..writeln()
    ..writeln('ATMOSPHERIC CONDITIONS:')
    ..writeln('  Relative Humidity: ${humidity.toStringAsFixed(1)}%')
    ..writeln('  Wind Speed: ${(w['avg_wind_speed'] ?? 0).toStringAsFixed(1)} km/h')
    ..writeln();
  for (final line in rustRiskLines(rust, t)) {
    buffer.writeln(line);
  }
  buffer.write("Data provided by Open-Meteo API (past 3 days + today's forecast)");
  return buffer.toString();
}

/// The stripe rust part of the report.
List<String> rustRiskLines(RustWeatherResult rust, [RustWeatherThresholds t = WeatherService.rustThresholds]) {
  final model = '  Model: an infection event is relative humidity above ${t.rhMin.round()}% at '
      '${t.tempMin.round()}-${t.tempMax.round()}C for at least ${t.minHours} hours in a row, with rain of '
      '${t.rainMaxMm} mm/hour or less (El Jarroudi et al. 2017). Heavy rain washes spores off; dew is what matters.';
  final lines = <String>['WHEAT STRIPE RUST WEATHER RISK (past 3 days):'];
  switch (rust.risk) {
    case WeatherRisk.favourable:
      lines
        ..add('  Risk Level: HIGH')
        ..add('  - Infection event found: ${rust.longestRunHours} hours in a row of cool, very humid, dry weather')
        ..add(model)
        ..add('')
        ..add('RECOMMENDATIONS:')
        ..add('  - Scout the field within 3 days: a new spore generation can appear in as few as 10 days')
        ..add('  - Weather alone is not a reason to spray. Scan a leaf: the spray decision follows the rust severity');
    case WeatherRisk.unfavourable:
      lines
        ..add('  Risk Level: LOW')
        ..add('  - No infection event: the longest run of rust-friendly hours was ${rust.longestRunHours} '
            '(${t.minHours} needed)');
      if (rust.hot(t)) {
        lines.add('  - Hot weather (${rust.maxTempC!.toStringAsFixed(0)}C reached): stripe rust slows at '
            '${t.hotC.round()}C and above');
      }
      lines
        ..add(model)
        ..add('')
        ..add('RECOMMENDATIONS:')
        ..add('  - Keep scouting about twice a week from tillering')
        ..add('  - Low weather risk does not clear rust already in the field. Scan a leaf if you see yellow stripes');
    case WeatherRisk.unknown:
      lines
        ..add('  Risk Level: UNKNOWN (no hourly data for the past days)')
        ..add('')
        ..add('RECOMMENDATIONS:')
        ..add('  - Keep scouting about twice a week from tillering');
  }
  lines.add('');
  return lines;
}
