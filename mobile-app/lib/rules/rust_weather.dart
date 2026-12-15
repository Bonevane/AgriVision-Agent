import 'dart:convert';

import 'package:http/http.dart' as http;

import 'rust_rules.dart';

/// Hourly weather for the last few days, and whether it allowed a stripe
/// rust infection event (El Jarroudi et al. 2017; rust_rules.json `weather`).
class HourlyWeather {
  final List<double?> tempC;
  final List<double?> rh;
  final List<double?> rainMm;

  /// When this was fetched, if it came from the phone's saved weather; null when live.
  final DateTime? savedAt;

  const HourlyWeather({required this.tempC, required this.rh, required this.rainMm, this.savedAt});
}

class RustWeatherResult {
  final WeatherRisk risk;

  /// Longest run of infection-friendly hours found.
  final int longestRunHours;
  final double? maxTempC;

  const RustWeatherResult(this.risk, this.longestRunHours, this.maxTempC);

  bool hot(RustWeatherThresholds t) => maxTempC != null && maxTempC! >= t.hotC;

  static const unknown = RustWeatherResult(WeatherRisk.unknown, 0, null);
}

/// favourable: at least one infection event (RH > rhMin, tempMin..tempMax C,
/// rain <= rainMaxMm, for minHours in a row). unfavourable: hours were
/// available and none lined up. unknown: no hourly data. [RustWeatherResult.hot]
/// says whether the days reached hotC, when rust slows down.
RustWeatherResult assessRustWeather(HourlyWeather w, RustWeatherThresholds t) {
  final n = [w.tempC.length, w.rh.length, w.rainMm.length].reduce((a, b) => a < b ? a : b);
  if (n == 0) return RustWeatherResult.unknown;
  var run = 0, longest = 0;
  double? maxT;
  for (var i = 0; i < n; i++) {
    final temp = w.tempC[i], rh = w.rh[i], rain = w.rainMm[i] ?? 0;
    if (temp != null) maxT = maxT == null || temp > maxT ? temp : maxT;
    final ok = temp != null && rh != null && rh > t.rhMin && temp >= t.tempMin && temp <= t.tempMax && rain <= t.rainMaxMm;
    run = ok ? run + 1 : 0;
    if (run > longest) longest = run;
  }
  final risk = longest >= t.minHours ? WeatherRisk.favourable : WeatherRisk.unfavourable;
  return RustWeatherResult(risk, longest, maxT);
}

/// Last 3 days of hourly weather from Open-Meteo (free, no key). Needs
/// internet; returns null offline, and the rules then treat weather as unknown.
Future<HourlyWeather?> fetchHourlyWeather(double lat, double lon, {http.Client? client}) async {
  final uri = Uri.parse('https://api.open-meteo.com/v1/forecast').replace(queryParameters: {
    'latitude': lat.toStringAsFixed(3),
    'longitude': lon.toStringAsFixed(3),
    'past_days': '3',
    'forecast_days': '1',
    'hourly': 'temperature_2m,relative_humidity_2m,precipitation',
    // Times in the place's own timezone, which is the phone's: lets us drop
    // the forecast hours by comparing with DateTime.now().
    'timezone': 'auto',
  });
  try {
    final c = client ?? http.Client();
    final r = await c.get(uri).timeout(const Duration(seconds: 10));
    if (client == null) c.close();
    if (r.statusCode != 200) return null;
    final h = (jsonDecode(r.body) as Map<String, dynamic>)['hourly'] as Map<String, dynamic>;
    final times = (h['time'] as List).cast<String>();
    // Only hours up to now: the forecast part hasn't happened yet.
    final now = DateTime.now();
    final keep = times.where((t) => !DateTime.parse(t).isAfter(now)).length;
    List<double?> col(String k) =>
        (h[k] as List).take(keep).map((e) => (e as num?)?.toDouble()).toList();
    return HourlyWeather(tempC: col('temperature_2m'), rh: col('relative_humidity_2m'), rainMm: col('precipitation'));
  } catch (_) {
    return null;
  }
}

/// One day of the coming forecast, for the Advisor's "will it rain?" answers.
class DayForecast {
  final DateTime day;
  final double? minC;
  final double? maxC;
  final double? rainMm;

  /// Chance of rain that day, 0-100.
  final int? rainChance;
  const DayForecast({required this.day, this.minC, this.maxC, this.rainMm, this.rainChance});
}

/// The next [days] days from Open-Meteo, today first; null without network.
Future<List<DayForecast>?> fetchDailyForecast(double lat, double lon, {int days = 5, http.Client? client}) async {
  final uri = Uri.parse('https://api.open-meteo.com/v1/forecast').replace(queryParameters: {
    'latitude': lat.toStringAsFixed(3),
    'longitude': lon.toStringAsFixed(3),
    'forecast_days': '$days',
    'daily': 'temperature_2m_min,temperature_2m_max,precipitation_sum,precipitation_probability_max',
    'timezone': 'auto',
  });
  try {
    final c = client ?? http.Client();
    final r = await c.get(uri).timeout(const Duration(seconds: 10));
    if (client == null) c.close();
    if (r.statusCode != 200) return null;
    return parseDailyForecast(r.body);
  } catch (_) {
    return null;
  }
}

/// Parses Open-Meteo's `daily` block. Pure, so it is unit-tested.
List<DayForecast> parseDailyForecast(String body) {
  final d = (jsonDecode(body) as Map<String, dynamic>)['daily'] as Map<String, dynamic>;
  final times = (d['time'] as List).cast<String>();
  double? at(String k, int i) => ((d[k] as List?)?[i] as num?)?.toDouble();
  return [
    for (var i = 0; i < times.length; i++)
      DayForecast(
        day: DateTime.parse(times[i]),
        minC: at('temperature_2m_min', i),
        maxC: at('temperature_2m_max', i),
        rainMm: at('precipitation_sum', i),
        rainChance: at('precipitation_probability_max', i)?.round(),
      ),
  ];
}
