import 'dart:async';
import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

/// Why the device could not be located, so the agent can tell the user
/// something actionable instead of one catch-all message.
///
/// The previous version collapsed every failure into "permission denied or
/// location services are off", which made a GPS timeout indoors
/// indistinguishable from a real denial — the user sees the app ask for a
/// location even though they granted permission, with no way to tell why.
enum LocationFailure { servicesOff, denied, deniedForever, timedOut, unknown }

/// Ports the desktop agent's `tools/weather.py` — free, keyless geocoding
/// (Nominatim) + weather (Open-Meteo) APIs, plus the same rust-disease risk
/// heuristic (temperature/humidity/precipitation/soil-moisture thresholds).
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
  Future<({double lat, double lon})?> getDeviceLocation({
    void Function(LocationFailure reason)? onFailure,
  }) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      // Distinct from permission: the user can have granted the app location
      // access while the OS location toggle is off entirely.
      onFailure?.call(LocationFailure.servicesOff);
      return null;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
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

  Future<Map<String, double?>> _getOpenMeteoData(double lat, double lon) async {
    final uri = Uri.parse(_openMeteoUrl).replace(queryParameters: {
      'latitude': lat.toString(),
      'longitude': lon.toString(),
      'past_days': '3',
      'forecast_days': '1',
      'hourly':
          'precipitation,soil_moisture_0_to_1cm,temperature_2m,relative_humidity_2m,wind_speed_10m',
      'daily': 'temperature_2m_max,temperature_2m_min,precipitation_sum',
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

    return {
      'avg_precipitation': avg(hourly['precipitation'] as List<dynamic>?),
      'avg_soil_moisture': avg(hourly['soil_moisture_0_to_1cm'] as List<dynamic>?),
      'avg_temperature': avg(hourly['temperature_2m'] as List<dynamic>?),
      'avg_humidity': avg(hourly['relative_humidity_2m'] as List<dynamic>?),
      'avg_wind_speed': avg(hourly['wind_speed_10m'] as List<dynamic>?),
      'daily_temp_max': first(daily['temperature_2m_max'] as List<dynamic>?),
      'daily_temp_min': first(daily['temperature_2m_min'] as List<dynamic>?),
      'daily_precipitation': first(daily['precipitation_sum'] as List<dynamic>?),
    };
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

    final temp = w['avg_temperature'] ?? 0;
    final humidity = w['avg_humidity'] ?? 0;
    final precipitation = w['avg_precipitation'] ?? 0;
    final soilMoisture = w['avg_soil_moisture'] ?? 0;

    final riskFactors = <String>[];
    var riskLevel = 'LOW';

    // Temperature risk (optimal rust temperature: 15-25C).
    if (temp >= 15 && temp <= 25) {
      riskFactors.add('Temperature favorable for rust development (15-25C)');
      riskLevel = 'MODERATE';
    } else if (temp < 10 || temp > 30) {
      riskFactors.add('Temperature unfavorable for rust (too cold/hot)');
    } else {
      riskFactors.add('Temperature moderately suitable for rust');
    }

    // Humidity risk (high humidity favors rust).
    if (humidity >= 80) {
      riskFactors.add('High humidity favorable for rust spore germination (>=80%)');
      riskLevel = riskLevel != 'LOW' ? 'HIGH' : 'MODERATE';
    } else if (humidity >= 60) {
      riskFactors.add('Moderate humidity, some rust risk (60-80%)');
      riskLevel = riskLevel == 'LOW' ? 'MODERATE' : riskLevel;
    } else {
      riskFactors.add('Low humidity unfavorable for rust (<60%)');
    }

    // Precipitation risk.
    if (precipitation > 0.5) {
      riskFactors.add('Recent precipitation increases rust infection risk');
      riskLevel = riskLevel != 'LOW' ? 'HIGH' : 'MODERATE';
    } else if (precipitation > 0.1) {
      riskFactors.add('Light precipitation, moderate rust risk');
      riskLevel = riskLevel == 'LOW' ? 'MODERATE' : riskLevel;
    } else {
      riskFactors.add('Dry conditions unfavorable for rust');
    }

    // Soil moisture consideration.
    if (soilMoisture > 0.3) {
      riskFactors.add('High soil moisture may increase disease pressure');
    }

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
      ..writeln()
      ..writeln('WHEAT RUST DISEASE RISK ASSESSMENT:')
      ..writeln('  Risk Level: $riskLevel');
    for (final factor in riskFactors) {
      buffer.writeln('  - $factor');
    }
    buffer
      ..writeln()
      ..writeln('RECOMMENDATIONS:')
      ..writeln('  - Monitor fields closely if risk level is MODERATE or HIGH')
      ..writeln('  - Consider preventive fungicide application in HIGH risk conditions')
      ..writeln('  - Check weather forecast for extended periods of favorable conditions')
      ..writeln('  - Scout fields more frequently during favorable weather periods')
      ..writeln()
      ..write('Data provided by Open-Meteo API (past 3 days average + today\'s forecast)');

    return buffer.toString();
  }
}
