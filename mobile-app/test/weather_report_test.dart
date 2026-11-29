import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wheat_agent_mobile/agent/weather_service.dart';
import 'package:wheat_agent_mobile/rules/rust_rules.dart';
import 'package:wheat_agent_mobile/rules/rust_weather.dart';

void main() {
  const t = WeatherService.rustThresholds;
  final summary = <String, double?>{
    'avg_temperature': 20, 'avg_humidity': 85, 'avg_precipitation': 1.2, 'avg_soil_moisture': 0.35,
    'avg_wind_speed': 5, 'daily_temp_max': 24, 'daily_temp_min': 12, 'daily_precipitation': 8,
  };
  String report(RustWeatherResult r) =>
      buildWeatherReport(label: 'Faisalabad', lat: 31.4, lon: 73.1, summary: summary, rust: r);

  test('an infection event gives HIGH risk and says to scout, not to spray', () {
    final r = assessRustWeather(
        HourlyWeather(tempC: List.filled(5, 10), rh: List.filled(5, 95), rainMm: List.filled(5, 0)), t);
    final text = report(r);
    expect(text, contains('Risk Level: HIGH'));
    expect(text, contains('5 hours in a row'));
    expect(text, contains('Scout the field within 3 days'));
    expect(text, contains('Weather alone is not a reason to spray'));
    expect(text, contains('El Jarroudi'));
  });

  test('warm, humid, rainy averages that the old heuristic called HIGH are LOW without an event', () {
    // 20C, 85% RH, 1.2 mm/h rain: the old 15-25C + humidity + rain rules scored HIGH.
    final r = assessRustWeather(
        HourlyWeather(tempC: List.filled(24, 20), rh: List.filled(24, 85), rainMm: List.filled(24, 1.2)), t);
    final text = report(r);
    expect(text, contains('Risk Level: LOW'));
    expect(text, contains('longest run of rust-friendly hours was 0 (4 needed)'));
    expect(text, isNot(contains('15-25')));
    expect(text, isNot(contains('precipitation increases rust')));
  });

  test('hot days are called out', () {
    final r = assessRustWeather(
        HourlyWeather(tempC: List.filled(6, 34), rh: List.filled(6, 30), rainMm: List.filled(6, 0)), t);
    expect(rustRiskLines(r).join('\n'), contains('stripe rust slows at 32C'));
  });

  test('no hourly data is UNKNOWN', () {
    expect(report(RustWeatherResult.unknown), contains('Risk Level: UNKNOWN'));
  });

  test('the rest of the report is unchanged', () {
    final text = report(RustWeatherResult.unknown);
    expect(text, startsWith('WEATHER INFORMATION FOR FAISALABAD'));
    expect(text, contains('Relative Humidity: 85.0%'));
    expect(text, contains('Daily Maximum: 24.0C'));
    expect(text, endsWith("Data provided by Open-Meteo API (past 3 days + today's forecast)"));
  });

  test('thresholds match the spray rules file', () {
    final file = RustRules.parse(File('assets/rules/rust_rules.json').readAsStringSync()).weather;
    expect([t.rhMin, t.tempMin, t.tempMax, t.minHours, t.rainMaxMm, t.hotC],
        [file.rhMin, file.tempMin, file.tempMax, file.minHours, file.rainMaxMm, file.hotC]);
  });
}
