package com.wheatagent.wheat_agent_mobile

import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.wheatagent/battery"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "sample") {
                    result.success(sampleBattery())
                } else {
                    result.notImplemented()
                }
            }
    }

    // BATTERY_PROPERTY_CURRENT_NOW is in microamps; sign convention is
    // OEM-dependent (some report negative while discharging, some positive)
    // so we take the absolute value -- direction isn't useful here, only
    // magnitude. Voltage isn't exposed via BatteryManager's int-property
    // API at all, only via the sticky ACTION_BATTERY_CHANGED intent's
    // EXTRA_VOLTAGE (millivolts), so both come from different APIs.
    private fun sampleBattery(): Map<String, Any> {
        val bm = getSystemService(BATTERY_SERVICE) as BatteryManager
        val currentUa = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW)

        val batteryIntent = registerReceiver(
            null,
            IntentFilter(Intent.ACTION_BATTERY_CHANGED)
        )
        val voltageMv = batteryIntent?.getIntExtra(BatteryManager.EXTRA_VOLTAGE, -1) ?: -1
        val levelPercent = batteryIntent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1

        val currentUaAbs = kotlin.math.abs(currentUa)
        // power_mW = current_uA * voltage_mV / 1_000_000
        val powerMw = if (voltageMv > 0) (currentUaAbs.toDouble() * voltageMv.toDouble()) / 1_000_000.0 else -1.0

        return mapOf(
            "currentUa" to currentUaAbs,
            "voltageMv" to voltageMv,
            "powerMw" to powerMw,
            "levelPercent" to levelPercent,
        )
    }
}
