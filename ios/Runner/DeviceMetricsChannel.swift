import Darwin
import Flutter
import UIKit
import os

/// The one platform channel of FYP Bench, `fyp_bench/device_metrics` (DESIGN.md D12, §7).
///
/// Native code sends raw values and Dart normalises them; anything the platform cannot supply is
/// sent as nil (never NaN, which Dart's `jsonEncode` rejects).
///
/// Methods:
/// - `deviceInfo` -> `platform, model, manufacturer, os_version, soc, total_ram_b, cpu_cores`
/// - `snapshot`   -> `t_ns, battery_level, battery_state, thermal_state, low_power_mode,
///                   phys_footprint_b, footprint_peak_b, available_memory_b`
/// - `resetPeakRss` -> false: `ledger_phys_footprint_peak` is a process-lifetime peak with no
///                   public reset, so Dart takes per-window peaks from sampled `phys_footprint_b`
///                   and keeps `footprint_peak_b` only as the lifetime peak.
/// - `setKeepAwake {enabled}` -> nil (`isIdleTimerDisabled`; no background modes)
///
/// Handlers run on the main thread, which `isIdleTimerDisabled` and `UIDevice` require.
final class DeviceMetricsChannel {
  static let name = "fyp_bench/device_metrics"

  private let channel: FlutterMethodChannel

  /// Creates the channel on `messenger` and starts battery monitoring
  /// (without it `UIDevice.batteryLevel` is -1 and `batteryState` is `.unknown`).
  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: DeviceMetricsChannel.name, binaryMessenger: messenger)
    UIDevice.current.isBatteryMonitoringEnabled = true
    channel.setMethodCallHandler { call, result in
      DeviceMetricsChannel.handle(call, result: result)
    }
  }

  private static func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "deviceInfo":
      result(deviceInfo())
    case "snapshot":
      result(snapshot())
    case "resetPeakRss":
      result(false)
    case "setKeepAwake":
      guard let enabled = (call.arguments as? [String: Any])?["enabled"] as? Bool else {
        result(FlutterError(code: "bad_args", message: "setKeepAwake needs {enabled: bool}", details: nil))
        return
      }
      UIApplication.shared.isIdleTimerDisabled = enabled
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func deviceInfo() -> [String: Any?] {
    return [
      "platform": "ios",
      // e.g. "iPhone17,1" (iPhone 16 Pro); Dart requires a non-null model
      "model": sysctlString("hw.machine") ?? UIDevice.current.model,
      "manufacturer": "Apple",
      "os_version": UIDevice.current.systemVersion,
      "soc": nil,  // no public API; the Mac maps `model` to the chip
      "total_ram_b": Int(clamping: ProcessInfo.processInfo.physicalMemory),
      "cpu_cores": ProcessInfo.processInfo.activeProcessorCount,
    ]
  }

  private static func snapshot() -> [String: Any?] {
    let device = UIDevice.current
    let vm = taskVmInfo()
    let level = device.batteryLevel  // 0...1, or -1 when unknown
    return [
      "t_ns": Int(clamping: clock_gettime_nsec_np(CLOCK_UPTIME_RAW)),
      "battery_level": level < 0 || level.isNaN ? nil : Double(level),
      // UIDevice.BatteryState raw: 0 unknown, 1 unplugged, 2 charging, 3 full
      "battery_state": device.batteryState.rawValue,
      // ProcessInfo.ThermalState raw: 0 nominal, 1 fair, 2 serious, 3 critical
      "thermal_state": ProcessInfo.processInfo.thermalState.rawValue,
      "low_power_mode": ProcessInfo.processInfo.isLowPowerModeEnabled,
      // phys_footprint is what Xcode's gauge and jetsam use; mmapped GGUF weights (clean,
      // file-backed) are not counted in it.
      "phys_footprint_b": vm.map { Int(clamping: $0.phys_footprint) },
      // process-lifetime ledger peak (never reset); not a per-item peak
      "footprint_peak_b": vm.map { Int(clamping: $0.ledger_phys_footprint_peak) },
      // headroom to the jetsam limit (raised by the increased-memory-limit entitlement)
      "available_memory_b": Int(clamping: os_proc_available_memory()),
    ]
  }

  private static func taskVmInfo() -> task_vm_info_data_t? {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(
      MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    return kr == KERN_SUCCESS ? info : nil
  }

  private static func sysctlString(_ key: String) -> String? {
    var size = 0
    guard sysctlbyname(key, nil, &size, nil, 0) == 0, size > 0 else { return nil }
    var buffer = [CChar](repeating: 0, count: size)
    guard sysctlbyname(key, &buffer, &size, nil, 0) == 0 else { return nil }
    return String(cString: buffer)
  }
}
