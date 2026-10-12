import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// One instantaneous battery sample: current draw, voltage, and the
/// derived instantaneous power, plus battery level for context.
///
/// This is a live, whole-device reading via Android's BatteryManager --
/// not per-component attribution (that requires an offline Perfetto/Wattson
/// trace capture and analysis, which isn't something the running app can
/// surface live; see Status.md's power-consumption-methodology section).
/// Useful as an at-a-glance "how much power is the device drawing right
/// now" companion to the per-component memory breakdown.
class BatterySample {
  final int currentUa;
  final int voltageMv;
  final double powerMw;
  final int levelPercent;

  const BatterySample({
    required this.currentUa,
    required this.voltageMv,
    required this.powerMw,
    required this.levelPercent,
  });

  bool get isAvailable => voltageMv > 0 && powerMw >= 0;

  factory BatterySample.unavailable() => const BatterySample(
        currentUa: -1,
        voltageMv: -1,
        powerMw: -1,
        levelPercent: -1,
      );
}

/// Polls the platform-side BatteryManager reading on an interval, exposing
/// the latest sample via a ValueNotifier for a UI to listen to while a
/// detail view is open. Not started automatically -- callers should
/// [start] when the relevant UI becomes visible and [dispose] when it
/// closes, since polling has no reason to run while nothing is displaying it.
class BatteryMonitor {
  static const _channel = MethodChannel('com.wheatagent/battery');

  final ValueNotifier<BatterySample> latest = ValueNotifier(
    BatterySample.unavailable(),
  );
  Timer? _timer;

  Future<BatterySample> _sampleOnce() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('sample');
      if (raw == null) return BatterySample.unavailable();
      return BatterySample(
        currentUa: raw['currentUa'] as int,
        voltageMv: raw['voltageMv'] as int,
        powerMw: (raw['powerMw'] as num).toDouble(),
        levelPercent: raw['levelPercent'] as int,
      );
    } on PlatformException {
      return BatterySample.unavailable();
    } on MissingPluginException {
      return BatterySample.unavailable();
    }
  }

  void start({Duration interval = const Duration(seconds: 1)}) {
    _timer?.cancel();
    _tick();
    _timer = Timer.periodic(interval, (_) => _tick());
  }

  void _tick() {
    _sampleOnce().then((sample) => latest.value = sample);
  }

  void dispose() => _timer?.cancel();
}
