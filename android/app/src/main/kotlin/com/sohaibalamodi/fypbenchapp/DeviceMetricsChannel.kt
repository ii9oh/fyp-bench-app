package com.sohaibalamodi.fypbenchapp

import android.app.Activity
import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import android.os.SystemClock
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * The one platform channel of FYP Bench, `fyp_bench/device_metrics` (DESIGN.md D12, §7).
 *
 * Native code sends raw values and Dart normalises them; every value the platform cannot supply
 * (NaN, `Int.MIN_VALUE`/`Long.MIN_VALUE` "unsupported" markers, missing extras) is sent as null,
 * because Dart's `jsonEncode` throws on NaN.
 *
 * Methods:
 * - `deviceInfo` -> `platform, model, manufacturer, os_version, soc, total_ram_b, cpu_cores`
 * - `snapshot`   -> `t_ns, current_now_raw, charge_counter_uah, capacity_pct, voltage_mv, temp_dc,
 *                   plugged, power_save, thermal_status, thermal_headroom, vm_rss_kb, vm_hwm_kb,
 *                   rss_anon_kb, rss_file_kb`
 * - `resetPeakRss` -> bool: writes "5" to /proc/self/clear_refs, which resets VmHWM to the current
 *                   VmRSS (Linux >= 4.0). VmHWM is otherwise a process-lifetime high-water mark that
 *                   carries over between jobs; false means the reset failed (old kernel, SELinux) and
 *                   Dart must take the per-window peak from sampled VmRSS instead.
 * - `setKeepAwake {enabled}` -> null (FLAG_KEEP_SCREEN_ON; no wakelock, no foreground service)
 *
 * Calls arrive on the platform main thread; a snapshot costs well under 1 ms, so the 500 ms Dart
 * sampler never stalls the UI.
 */
class DeviceMetricsChannel(private val activity: Activity) : MethodChannel.MethodCallHandler {

    companion object {
        const val NAME = "fyp_bench/device_metrics"

        /** Android docs: no benefit in calling getThermalHeadroom more than about once a second. */
        private const val HEADROOM_PERIOD_NS = 1_000_000_000L

        private val PROC_STATUS_KEYS = mapOf(
            "VmRSS" to "vm_rss_kb",
            "VmHWM" to "vm_hwm_kb",
            "RssAnon" to "rss_anon_kb",
            "RssFile" to "rss_file_kb",
        )

        /** Registers the handler on [messenger]; called from MainActivity.configureFlutterEngine. */
        fun register(messenger: BinaryMessenger, activity: Activity): MethodChannel =
            MethodChannel(messenger, NAME).also { it.setMethodCallHandler(DeviceMetricsChannel(activity)) }
    }

    private val context: Context = activity.applicationContext
    private val battery = context.getSystemService(BatteryManager::class.java)
    private val power = context.getSystemService(PowerManager::class.java)
    private val activityManager = context.getSystemService(ActivityManager::class.java)

    // getThermalHeadroom cache (API 30+): refreshed at most once per HEADROOM_PERIOD_NS.
    private var headroomAtNs = Long.MIN_VALUE
    private var headroom: Double? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "deviceInfo" -> result.success(deviceInfo())
                "snapshot" -> result.success(snapshot())
                "resetPeakRss" -> result.success(resetPeakRss())
                "setKeepAwake" -> {
                    val enabled = call.argument<Boolean>("enabled")
                    if (enabled == null) {
                        result.error("bad_args", "setKeepAwake needs {enabled: bool}", null)
                    } else {
                        setKeepAwake(enabled)
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("native_error", "${call.method}: ${e.javaClass.simpleName}: ${e.message}", null)
        }
    }

    private fun deviceInfo(): Map<String, Any?> {
        val memory = ActivityManager.MemoryInfo().also { activityManager.getMemoryInfo(it) }
        return mapOf(
            "platform" to "android",
            "model" to Build.MODEL,
            "manufacturer" to Build.MANUFACTURER,
            "os_version" to Build.VERSION.RELEASE,
            // SOC_MODEL is API 31+; the board name is the closest earlier equivalent
            "soc" to (if (Build.VERSION.SDK_INT >= 31) Build.SOC_MODEL else Build.HARDWARE)
                .takeUnless { it.isNullOrEmpty() || it == Build.UNKNOWN },
            "total_ram_b" to memory.totalMem,
            "cpu_cores" to Runtime.getRuntime().availableProcessors(),
        )
    }

    private fun snapshot(): Map<String, Any?> {
        val now = SystemClock.elapsedRealtimeNanos()
        val sticky = batteryChanged()
        val out = HashMap<String, Any?>(16)
        out["t_ns"] = now
        out["current_now_raw"] = battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW).orNull()
        out["charge_counter_uah"] =
            battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER).orNull()
        out["capacity_pct"] = battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY).orNull()
        // The sticky ACTION_BATTERY_CHANGED intent refreshes only when healthd broadcasts (~60 s or
        // on change), so voltage and temperature lag; Dart records that as a limitation.
        out["voltage_mv"] = sticky?.getIntExtra(BatteryManager.EXTRA_VOLTAGE, -1)?.takeIf { it > 0 }
        out["temp_dc"] = sticky?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE)?.orNull()
        // 0 = on battery, else BATTERY_PLUGGED_AC/USB/WIRELESS/DOCK bits
        out["plugged"] = sticky?.getIntExtra(BatteryManager.EXTRA_PLUGGED, -1)?.takeIf { it >= 0 }
        // Battery saver throttles CPU/GPU; Dart maps it to low_power_mode (iOS Low Power Mode).
        out["power_save"] = power.isPowerSaveMode
        out["thermal_status"] = if (Build.VERSION.SDK_INT >= 29) power.currentThermalStatus else null
        out["thermal_headroom"] = thermalHeadroom(now)
        val proc = procStatusKb()
        for (key in PROC_STATUS_KEYS.values) out[key] = proc[key]
        return out
    }

    /** "5" resets the peak RSS (VmHWM) to the current RSS; see proc(5), /proc/pid/clear_refs. */
    private fun resetPeakRss(): Boolean =
        try {
            File("/proc/self/clear_refs").writeText("5")
            true
        } catch (e: Exception) {
            false
        }

    private fun setKeepAwake(enabled: Boolean) {
        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        if (enabled) activity.window.addFlags(flag) else activity.window.clearFlags(flag)
    }

    /** The sticky battery intent; a null receiver only reads it, nothing stays registered. */
    private fun batteryChanged(): Intent? {
        val filter = IntentFilter(Intent.ACTION_BATTERY_CHANGED)
        return if (Build.VERSION.SDK_INT >= 33) {
            context.registerReceiver(null, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            context.registerReceiver(null, filter)
        }
    }

    /** API 30+, cached at 1 Hz; NaN (vendor HAL without a forecast) becomes null. */
    private fun thermalHeadroom(now: Long): Double? {
        if (Build.VERSION.SDK_INT < 30) return null
        if (headroomAtNs == Long.MIN_VALUE || now - headroomAtNs >= HEADROOM_PERIOD_NS) {
            headroomAtNs = now
            headroom = power.getThermalHeadroom(0).toDouble().takeUnless { it.isNaN() || it.isInfinite() }
        }
        return headroom
    }

    /** VmRSS, VmHWM, RssAnon, RssFile from /proc/self/status, in kB (the file's own unit). */
    private fun procStatusKb(): Map<String, Long> {
        val out = HashMap<String, Long>(PROC_STATUS_KEYS.size)
        File("/proc/self/status").forEachLine { line ->
            val colon = line.indexOf(':')
            if (colon <= 0) return@forEachLine
            val key = PROC_STATUS_KEYS[line.substring(0, colon)] ?: return@forEachLine
            // e.g. "VmRSS:\t  123456 kB"
            line.substring(colon + 1).trim().substringBefore(' ').toLongOrNull()?.let { out[key] = it }
        }
        return out
    }

    /** BatteryManager returns Int.MIN_VALUE for an unsupported property (targetSdk >= 28). */
    private fun Int.orNull(): Int? = takeIf { it != Int.MIN_VALUE }
}
