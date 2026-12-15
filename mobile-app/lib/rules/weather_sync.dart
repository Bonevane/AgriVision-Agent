import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:workmanager/workmanager.dart';

import 'weather_cache.dart';

const _task = 'weather_sync';

/// Runs in a background isolate when Android starts the job: refreshes the
/// saved weather at the last known location. No location request, no UI.
@pragma('vm:entry-point')
void weatherSyncDispatcher() {
  Workmanager().executeTask((task, _) async {
    DartPluginRegistrant.ensureInitialized();
    final ok = await WeatherCache.shared.refreshSaved();
    debugPrint('Weather sync: ${ok ? 'saved weather is current' : 'nothing refreshed'}');
    // Never ask Android to retry: the next run comes anyway.
    return true;
  });
}

/// Asks Android to refresh the saved weather about every 6 hours whenever
/// there is a connection, even with the app closed. Android only; any
/// failure just leaves the in-app refresh.
Future<void> scheduleWeatherSync() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await Workmanager().initialize(weatherSyncDispatcher);
    await Workmanager().registerPeriodicTask(
      _task,
      _task,
      frequency: const Duration(hours: 6),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  } catch (e) {
    debugPrint('Weather sync: not scheduled ($e)');
  }
}
