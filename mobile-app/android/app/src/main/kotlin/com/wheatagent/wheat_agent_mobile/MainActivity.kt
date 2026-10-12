package com.wheatagent.wheat_agent_mobile

import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Debug
import android.os.Handler
import android.os.HandlerThread
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val batteryChannelName = "com.wheatagent/battery"
    private val memoryChannelName = "com.wheatagent/memory"

    // Sampling runs on its own HandlerThread rather than on the Flutter
    // platform thread or a Dart Timer. The Dart main isolate's event loop is
    // congested during exactly the phases we most need to sample (platform
    // channel round-trips for every ONNX call, compute() isolate spawns for
    // preprocessing), so a Dart-side timer's sample spacing degrades
    // precisely when memory is peaking. A dedicated native thread is
    // unaffected by that.
    private var samplerThread: HandlerThread? = null
    private var samplerHandler: Handler? = null
    private val samples = mutableListOf<Map<String, Any>>()
    private val samplesLock = Any()

    @Volatile private var currentPhase: String = "idle"
    @Volatile private var sampling: Boolean = false
    private var samplerIntervalMs: Long = 25L
    private var samplerStartNs: Long = 0L
    private var maxSamples: Int = 20000

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, batteryChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "sample") {
                    result.success(sampleBattery())
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, memoryChannelName)
            .setMethodCallHandler { call, result ->
                // Any uncaught throw here surfaces on the Dart side as an
                // opaque PlatformException; returning result.error with the
                // real message keeps failures diagnosable instead of
                // collapsing to "probe unavailable".
                try {
                    when (call.method) {
                        // Cheap metrics only -- safe to call at any frequency.
                        "sample" -> result.success(cheapSample())
                        // Includes Debug.getMemoryInfo(), which takes
                        // milliseconds and walks /proc/self/smaps. On-demand
                        // only, never in the sampling loop.
                        "snapshot" -> result.success(fullSnapshot())
                        "startSampling" -> {
                            samplerIntervalMs = (call.argument<Int>("intervalMs") ?: 25).toLong()
                            maxSamples = call.argument<Int>("maxSamples") ?: 20000
                            startSampling()
                            result.success(null)
                        }
                        "stopSampling" -> result.success(stopSampling())
                        "setPhase" -> {
                            currentPhase = call.argument<String>("phase") ?: "unknown"
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Throwable) {
                    result.error("MEMORY_PROBE_FAILED", e.toString(), null)
                }
            }
    }

    // ---- memory ----------------------------------------------------------

    /// Parses VmRSS / RssAnon / VmSwap out of /proc/self/status.
    ///
    /// Read from inside the process on purpose: /proc/<pid>/smaps_rollup and
    /// friends are not readable for another app's pid from an adb shell under
    /// SELinux, but a process can always read its own.
    ///
    /// rssAnon is reported separately from rss because it matters here: model
    /// weights are anonymous allocations, whereas the APK mapping the assets
    /// are read from is file-backed. Plain RSS conflates the two.
    private fun procStatusKb(): Triple<Long, Long, Long> {
        var rss = -1L
        var anon = -1L
        var swap = -1L
        try {
            File("/proc/self/status").forEachLine { line ->
                when {
                    line.startsWith("VmRSS:") -> rss = firstLongIn(line)
                    line.startsWith("RssAnon:") -> anon = firstLongIn(line)
                    line.startsWith("VmSwap:") -> swap = firstLongIn(line)
                }
            }
        } catch (_: Exception) {
            // Leave as -1; the Dart side treats negatives as unavailable
            // rather than as a real reading.
        }
        return Triple(rss, anon, swap)
    }

    private fun firstLongIn(line: String): Long =
        line.filter { it.isDigit() }.toLongOrNull() ?: -1L

    private fun cheapSample(): Map<String, Any> {
        val (rss, anon, swap) = procStatusKb()
        return mapOf(
            // Bytes actually requested through malloc. ONNX Runtime's weights
            // and arenas land here, so this is the cleanest per-model signal
            // available -- undiluted by shared .so pages, the Dart heap,
            // graphics buffers, or the APK mapping, all of which move RSS
            // around for reasons unrelated to which model is loaded.
            "nativeHeapAllocKb" to Debug.getNativeHeapAllocatedSize() / 1024,
            "nativeHeapSizeKb" to Debug.getNativeHeapSize() / 1024,
            "nativeHeapFreeKb" to Debug.getNativeHeapFreeSize() / 1024,
            "rssKb" to rss,
            "rssAnonKb" to anon,
            "swapKb" to swap,
            "phase" to currentPhase,
            "tMs" to (System.nanoTime() - samplerStartNs) / 1_000_000,
        )
    }

    /// Cheap metrics first, PSS second and independently fallible.
    ///
    /// Debug.getMemoryInfo() walks /proc/self/smaps and has been progressively
    /// restricted across Android releases, so it must not be able to take the
    /// whole snapshot down with it -- native heap and RSS are the metrics the
    /// benchmark actually depends on, and they stay available even where PSS
    /// does not. A failure is reported as pssError rather than swallowed, so a
    /// restricted platform is distinguishable from a broken probe.
    private fun fullSnapshot(): Map<String, Any> {
        val base = cheapSample().toMutableMap()
        try {
            val mi = Debug.MemoryInfo()
            Debug.getMemoryInfo(mi)
            base["totalPssKb"] = mi.totalPss.toLong()
            base["nativePssKb"] = mi.nativePss.toLong()
            base["dalvikPssKb"] = mi.dalvikPss.toLong()
            base["totalPrivateDirtyKb"] = mi.totalPrivateDirty.toLong()
            base["graphicsKb"] = (mi.getMemoryStat("summary.graphics")?.toLongOrNull() ?: -1L)
            base["totalSwapPssKb"] = (mi.getMemoryStat("summary.total-swap")?.toLongOrNull() ?: -1L)
        } catch (e: Throwable) {
            base["pssError"] = e.toString()
            base["totalPssKb"] = -1L
            base["nativePssKb"] = -1L
            base["dalvikPssKb"] = -1L
            base["totalPrivateDirtyKb"] = -1L
            base["graphicsKb"] = -1L
            base["totalSwapPssKb"] = -1L
        }
        return base
    }

    private fun startSampling() {
        stopSampling()
        synchronized(samplesLock) { samples.clear() }
        // Reset the tag: otherwise the phase left set by the *previous*
        // sampling session (e.g. "overlay" at the end of the last pipeline
        // run) is still current when this one starts, so the opening samples
        // of this run get misattributed to that stale phase.
        currentPhase = "idle"
        samplerStartNs = System.nanoTime()
        val thread = HandlerThread("wheat-mem-sampler").also { it.start() }
        val handler = Handler(thread.looper)
        samplerThread = thread
        samplerHandler = handler
        sampling = true

        val tick = object : Runnable {
            override fun run() {
                if (!sampling) return
                val s = cheapSample()
                synchronized(samplesLock) {
                    // Bounded so a forgotten startSampling() can't grow without
                    // limit; drops newest rather than oldest so the run's
                    // beginning (which carries the baseline) always survives.
                    if (samples.size < maxSamples) samples.add(s)
                }
                handler.postDelayed(this, samplerIntervalMs)
            }
        }
        handler.post(tick)
    }

    private fun stopSampling(): List<Map<String, Any>> {
        sampling = false
        samplerHandler?.removeCallbacksAndMessages(null)
        samplerThread?.quitSafely()
        samplerThread = null
        samplerHandler = null
        return synchronized(samplesLock) { samples.toList() }
    }

    override fun onDestroy() {
        stopSampling()
        super.onDestroy()
    }

    // ---- battery ---------------------------------------------------------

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
