package com.sohaibalamodi.fypbenchapp

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/** The single activity; adds the `fyp_bench/device_metrics` channel (DESIGN.md D12). */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        DeviceMetricsChannel.register(flutterEngine.dartExecutor.binaryMessenger, this)
    }
}
