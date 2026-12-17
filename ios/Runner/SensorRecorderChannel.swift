import CoreMotion
import Flutter

/// Lets iOS record the accelerometer while the app is suspended or the
/// screen is locked (CMSensorRecorder) and hands the samples to Flutter
/// afterwards (lib/features/timer/services/sensor_recorder.dart).
enum SensorRecorderChannel {
  /// The recording runs at 50 Hz; every 10th sample is 200 ms apart, like
  /// the live stream in movement_sensor.dart, so the same threshold fits.
  private static let step = 10

  private static let gravity = 9.81

  private static let recorder = CMSensorRecorder()

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "paola/sensor_recorder",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any]
      switch call.method {
      case "start":
        let seconds = (args?["seconds"] as? NSNumber)?.doubleValue ?? 0
        if CMSensorRecorder.isAccelerometerRecordingAvailable() {
          recorder.recordAccelerometer(forDuration: seconds)
        }
        result(nil)

      case "fetch":
        guard let fromMs = (args?["fromMs"] as? NSNumber)?.doubleValue,
              let toMs = (args?["toMs"] as? NSNumber)?.doubleValue
        else {
          result(nil)
          return
        }

        DispatchQueue.global(qos: .userInitiated).async {
          let data = samples(
            from: Date(timeIntervalSince1970: fromMs / 1000),
            to: Date(timeIntervalSince1970: toMs / 1000)
          )
          DispatchQueue.main.async {
            result(FlutterStandardTypedData(float64: data))
          }
        }

      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func samples(from: Date, to: Date) -> Data {
    guard CMSensorRecorder.isAccelerometerRecordingAvailable(),
          let list = recorder.accelerometerData(from: from, to: to)
    else { return Data() }

    var values: [Double] = []
    var iterator = NSFastEnumerationIterator(list)
    var index = 0

    while let item = iterator.next() {
      defer { index += 1 }
      guard index % step == 0,
            let sample = item as? CMRecordedAccelerometerData
      else { continue }
      values += [
        sample.startDate.timeIntervalSince1970 * 1000,
        sample.acceleration.x * gravity,
        sample.acceleration.y * gravity,
        sample.acceleration.z * gravity,
      ]
    }
    return values.withUnsafeBufferPointer { Data(buffer: $0) }
  }
}
