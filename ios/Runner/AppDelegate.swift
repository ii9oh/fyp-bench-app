import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// Kept alive for the life of the app; owns the `fyp_bench/device_metrics` channel.
  private var deviceMetrics: DeviceMetricsChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Flutter 3.44 UIScene template: the implicit engine is created by the scene, so plugins and
  /// app-level channels are registered here rather than in didFinishLaunching.
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    deviceMetrics = DeviceMetricsChannel(messenger: engineBridge.applicationRegistrar.messenger())
  }
}
