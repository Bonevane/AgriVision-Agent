import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'rust_weather.dart';

/// Weather saved on the phone, so rust risk and the forecast still work
/// offline. One Open-Meteo call fills it: the last 3 days and the next 5,
/// hourly and daily. It is refreshed whenever the app gets weather, when the
/// app opens or comes back (if older than [WeatherCache.refreshAfter]), and
/// every few hours by an Android background job ([WeatherCache.refreshSaved]).
class WeatherSnapshot {
  final double lat;
  final double lon;
  final DateTime fetchedAt;

  /// Local times (the place's timezone, which is the phone's), oldest first.
  final List<DateTime> hours;
  final List<double?> tempC;
  final List<double?> rh;
  final List<double?> rainMm;
  final List<DayForecast> days;

  const WeatherSnapshot({
    required this.lat,
    required this.lon,
    required this.fetchedAt,
    required this.hours,
    required this.tempC,
    required this.rh,
    required this.rainMm,
    required this.days,
  });

  /// The 72 hours before [now]. Hours that were a forecast when saved count
  /// once they have passed: the nearest thing to a measurement offline.
  HourlyWeather pastAt(DateTime now) {
    final from = now.subtract(const Duration(hours: 72));
    final keep = [
      for (var i = 0; i < hours.length; i++)
        if (!hours[i].isAfter(now) && hours[i].isAfter(from)) i,
    ];
    return HourlyWeather(
      tempC: [for (final i in keep) tempC[i]],
      rh: [for (final i in keep) rh[i]],
      rainMm: [for (final i in keep) rainMm[i]],
      savedAt: fetchedAt,
    );
  }

  /// Days from [now]'s date on.
  List<DayForecast> daysFrom(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return days.where((d) => !d.day.isBefore(today)).toList();
  }

  /// Kilometres between this snapshot and a spot (haversine).
  double kmTo(double lat2, double lon2) {
    const r = 6371.0;
    double rad(double d) => d * math.pi / 180;
    final dLat = rad(lat2 - lat), dLon = rad(lon2 - lon);
    final a = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(lat)) * math.cos(rad(lat2)) * math.pow(math.sin(dLon / 2), 2);
    return 2 * r * math.asin(math.sqrt(a));
  }

  Map<String, Object?> toJson() => {
        'lat': lat,
        'lon': lon,
        'fetched_at': fetchedAt.millisecondsSinceEpoch,
        'hours': [for (final h in hours) h.toIso8601String()],
        'temp_c': tempC,
        'rh': rh,
        'rain_mm': rainMm,
        'days': [
          for (final d in days)
            {'day': d.day.toIso8601String(), 'min_c': d.minC, 'max_c': d.maxC, 'rain_mm': d.rainMm, 'rain_chance': d.rainChance},
        ],
      };

  static WeatherSnapshot fromJson(Map<String, dynamic> j) {
    List<double?> nums(String k) => [for (final v in j[k] as List) (v as num?)?.toDouble()];
    return WeatherSnapshot(
      lat: (j['lat'] as num).toDouble(),
      lon: (j['lon'] as num).toDouble(),
      fetchedAt: DateTime.fromMillisecondsSinceEpoch(j['fetched_at'] as int),
      hours: [for (final h in j['hours'] as List) DateTime.parse(h as String)],
      tempC: nums('temp_c'),
      rh: nums('rh'),
      rainMm: nums('rain_mm'),
      days: [
        for (final d in j['days'] as List)
          DayForecast(
            day: DateTime.parse(d['day'] as String),
            minC: (d['min_c'] as num?)?.toDouble(),
            maxC: (d['max_c'] as num?)?.toDouble(),
            rainMm: (d['rain_mm'] as num?)?.toDouble(),
            rainChance: d['rain_chance'] as int?,
          ),
      ],
    );
  }

  /// Parses Open-Meteo's answer. Pure, so it is unit-tested.
  static WeatherSnapshot parse(String body, {required double lat, required double lon, required DateTime fetchedAt}) {
    final j = jsonDecode(body) as Map<String, dynamic>;
    final h = j['hourly'] as Map<String, dynamic>;
    List<double?> col(String k) => [for (final v in (h[k] as List? ?? const [])) (v as num?)?.toDouble()];
    return WeatherSnapshot(
      lat: lat,
      lon: lon,
      fetchedAt: fetchedAt,
      hours: [for (final t in h['time'] as List) DateTime.parse(t as String)],
      tempC: col('temperature_2m'),
      rh: col('relative_humidity_2m'),
      rainMm: col('precipitation'),
      days: j['daily'] == null ? const [] : parseDailyForecast(body),
    );
  }
}

class WeatherCache {
  WeatherCache({this.client, DateTime Function()? now, this.fetchOverride}) : _now = now ?? DateTime.now;

  /// Tests pass a fake client.
  final http.Client? client;
  final DateTime Function() _now;

  /// Tests replace the network call.
  final Future<WeatherSnapshot?> Function(double lat, double lon)? fetchOverride;

  /// The app's one cache.
  static final shared = WeatherCache();

  static const _key = 'weather_cache_v1';

  /// Same key as WeatherService's last location fix.
  static const _locationKey = 'last_location_v1';

  /// Younger than this, the saved weather is used without asking the network.
  static const fresh = Duration(minutes: 30);

  /// Older than this, the app refreshes it in the background when it can.
  static const refreshAfter = Duration(hours: 3);

  /// Older than this, saved weather is not used: too few real hours are left
  /// in the 3-day rust window.
  static const maxAge = Duration(hours: 48);

  /// Saved weather counts for a spot this close to where it was fetched.
  static const maxKm = 25.0;

  Future<WeatherSnapshot?> load() async {
    try {
      final s = (await SharedPreferences.getInstance()).getString(_key);
      return s == null ? null : WeatherSnapshot.fromJson(jsonDecode(s) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('Weather cache: unreadable ($e)');
      return null;
    }
  }

  Future<void> save(WeatherSnapshot s) async {
    try {
      await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(s.toJson()));
    } catch (e) {
      debugPrint('Weather cache: not saved ($e)');
    }
  }

  /// Fetches from Open-Meteo and saves. Null offline.
  Future<WeatherSnapshot?> refresh(double lat, double lon) async {
    final s = fetchOverride != null ? await fetchOverride!(lat, lon) : await _fetch(lat, lon);
    if (s != null) await save(s);
    return s;
  }

  Future<WeatherSnapshot?> _fetch(double lat, double lon) async {
    final uri = Uri.parse('https://api.open-meteo.com/v1/forecast').replace(queryParameters: {
      'latitude': lat.toStringAsFixed(3),
      'longitude': lon.toStringAsFixed(3),
      'past_days': '3',
      'forecast_days': '5',
      'hourly': 'temperature_2m,relative_humidity_2m,precipitation',
      'daily': 'temperature_2m_min,temperature_2m_max,precipitation_sum,precipitation_probability_max',
      'timezone': 'auto',
    });
    try {
      final c = client ?? http.Client();
      final r = await c.get(uri).timeout(const Duration(seconds: 10));
      if (client == null) c.close();
      if (r.statusCode != 200) return null;
      return WeatherSnapshot.parse(r.body, lat: lat, lon: lon, fetchedAt: _now());
    } catch (_) {
      return null;
    }
  }

  /// Saved weather for this spot if fresh enough, else a new fetch, else
  /// older saved weather (up to [maxAge]). Null if there is none.
  Future<WeatherSnapshot?> get(double lat, double lon) async {
    final saved = await load();
    final near = saved != null && saved.kmTo(lat, lon) <= maxKm;
    final age = near ? _now().difference(saved.fetchedAt) : null;
    if (age != null && age < fresh) return saved;
    final live = await refresh(lat, lon);
    if (live != null) return live;
    if (age != null && age < maxAge) return saved;
    return null;
  }

  /// Drop-in for [fetchHourlyWeather]: last 3 days, from the network or saved.
  Future<HourlyWeather?> pastWeather(double lat, double lon) async {
    final s = await get(lat, lon);
    if (s == null) return null;
    final past = s.pastAt(_now());
    return past.tempC.isEmpty ? null : past;
  }

  /// Drop-in for [fetchDailyForecast]: the next days, from the network or saved.
  Future<List<DayForecast>?> forecast(double lat, double lon) async {
    final s = await get(lat, lon);
    if (s == null) return null;
    final days = s.daysFrom(_now());
    return days.isEmpty ? null : days;
  }

  /// Background refresh at the last known location, without asking for
  /// location (the background job has no permission to). True if the saved
  /// weather is now current.
  Future<bool> refreshSaved({bool onlyIfStale = true}) async {
    try {
      final parts = (await SharedPreferences.getInstance()).getString(_locationKey)?.split(',');
      if (parts == null || parts.length != 3) return false;
      final lat = double.parse(parts[0]), lon = double.parse(parts[1]);
      if (onlyIfStale) {
        final saved = await load();
        if (saved != null && saved.kmTo(lat, lon) <= maxKm && _now().difference(saved.fetchedAt) < refreshAfter) return true;
      }
      return await refresh(lat, lon) != null;
    } catch (e) {
      debugPrint('Weather cache: background refresh failed ($e)');
      return false;
    }
  }
}
