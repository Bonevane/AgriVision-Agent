import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:wheat_agent_mobile/rules/weather_cache.dart';

/// Open-Meteo-shaped answer: hourly from [start] for [hours] hours, cool and
/// very humid (an infection event), plus two daily rows.
String body(DateTime start, {int hours = 192}) => jsonEncode({
      'hourly': {
        'time': [for (var i = 0; i < hours; i++) start.add(Duration(hours: i)).toIso8601String().substring(0, 16)],
        'temperature_2m': List.filled(hours, 10.0),
        'relative_humidity_2m': List.filled(hours, 97.0),
        'precipitation': List.filled(hours, 0.0),
      },
      'daily': {
        'time': ['2026-12-15', '2026-12-16'],
        'temperature_2m_min': [6.0, 7.0],
        'temperature_2m_max': [18.0, 19.0],
        'precipitation_sum': [0.0, 2.5],
        'precipitation_probability_max': [10, 60],
      },
    });

void main() {
  final now = DateTime(2026, 12, 15, 12);
  const lat = 31.52, lon = 74.36; // Lahore

  setUp(() => SharedPreferences.setMockInitialValues({}));

  WeatherCache cache({required List<int> calls, bool online = true, DateTime? at}) => WeatherCache(
        now: () => at ?? now,
        fetchOverride: (la, lo) async {
          calls.add(1);
          if (!online) return null;
          return WeatherSnapshot.parse(body(now.subtract(const Duration(hours: 72))), lat: la, lon: lo, fetchedAt: at ?? now);
        },
      );

  test('a fetch is saved and survives a round trip', () async {
    final calls = <int>[];
    final s = await cache(calls: calls).get(lat, lon);
    expect(s, isNotNull);
    final loaded = await WeatherCache().load();
    expect(loaded!.hours.length, s!.hours.length);
    expect(loaded.days.last.rainChance, 60);
  });

  test('fresh saved weather is used without the network', () async {
    final calls = <int>[];
    await cache(calls: calls).get(lat, lon);
    await cache(calls: calls, at: now.add(const Duration(minutes: 10))).pastWeather(lat, lon);
    expect(calls.length, 1);
  });

  test('offline: saved weather is used, marked with when it was saved', () async {
    await cache(calls: []).get(lat, lon);
    final later = now.add(const Duration(hours: 20));
    final past = await cache(calls: [], online: false, at: later).pastWeather(lat, lon);
    expect(past, isNotNull);
    expect(past!.savedAt, now);
    // The 72 hours before "later", hours forecast when saved included.
    expect(past.tempC.length, 72);
    final days = await cache(calls: [], online: false, at: later).forecast(lat, lon);
    // 20 hours after noon on the 15th is the 16th: past days are dropped.
    expect(days!.map((d) => d.day.day), [16]);
  });

  test('offline: weather older than 48 hours, or from far away, is not used', () async {
    await cache(calls: []).get(lat, lon);
    expect(await cache(calls: [], online: false, at: now.add(const Duration(hours: 49))).pastWeather(lat, lon), isNull);
    expect(await cache(calls: [], online: false).pastWeather(33.68, 73.05), isNull); // Islamabad, ~270 km
  });

  test('background refresh uses the last saved location and skips fresh weather', () async {
    SharedPreferences.setMockInitialValues({'last_location_v1': '$lat,$lon,${now.millisecondsSinceEpoch}'});
    final calls = <int>[];
    expect(await cache(calls: calls).refreshSaved(), isTrue);
    expect(calls.length, 1);
    expect(await cache(calls: calls, at: now.add(const Duration(hours: 1))).refreshSaved(), isTrue);
    expect(calls.length, 1); // still fresh
    expect(await cache(calls: calls, at: now.add(const Duration(hours: 4))).refreshSaved(), isTrue);
    expect(calls.length, 2);
  });

  test('no saved location: background refresh does nothing', () async {
    final calls = <int>[];
    expect(await cache(calls: calls).refreshSaved(), isFalse);
    expect(calls, isEmpty);
  });
}
