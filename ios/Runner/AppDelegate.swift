import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
      if #available(iOS 10.0, *) {
          UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
      }
      return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

      if let sensorRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "SensorRecorder") {
          SensorRecorderChannel.register(with: sensorRegistrar.messenger())
      }

      guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "TimerState")
      else { return }
      
      let channel = FlutterMethodChannel(
        name: "interactivenotification/state",
        binaryMessenger: registrar.messenger()
      )

      channel.setMethodCallHandler { call, result in
          guard call.method == "consumeTimerUpdate" else {
              result(FlutterMethodNotImplemented)
              return
          }
          result(SharedTimerState.consumeTimerUpdate())
      }
  }
}
