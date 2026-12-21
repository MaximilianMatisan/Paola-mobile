// Movement detection via the accelerometer while the timer runs (adapted from
// focus_sensor.dart of testing_mobile_paola).
//
// The phone counts as moving while any of these holds:
//  - the acceleration vector changes between two samples (|a_now - a_before|),
//  - it is rotating (gyroscope), which catches small turns in the hand,
//  - it is not lying flat (face up or face down): the gravity direction is
//    tilted more than [_maxTiltDegrees] from vertical. Holding the phone still
//    in the hand to use it therefore still counts as picked up.
// Sustained motion starts a 10 s countdown; if the phone settles again the countdown is
// cancelled, otherwise [onTimeout] fires (the timer then pauses). After the
// visible countdown reaches 0 there are [hiddenGraceSeconds] more seconds
// (not shown, the display stays at 0) in which putting the phone down still
// cancels the pause.
//
// While monitoring, the running time is recorded as gapless periods
// (still / picked up), which are saved as the session's timeline. On iOS the
// stream stops while the app is in the background; the time there is filled
// in afterwards from the system's recording (sensor_recorder.dart), which
// uses the same rules ([isMotion], [pickUpTime], [motionGap], [settleTime]).

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'package:paola_mobile/features/timer/models/focus_session.dart';

class MovementSensor extends ChangeNotifier {
  MovementSensor({required this.onTimeout});

  /// Called when the countdown reached zero without the phone settling.
  final VoidCallback onTimeout;

  static const countdownSeconds = 10;

  /// Extra seconds after the visible countdown reached 0 before the timer
  /// actually pauses. Not shown to the user.
  static const hiddenGraceSeconds = 5;

  /// Max change of the acceleration vector (m/s²) between two samples that
  /// still counts as "lying still"; small bumps on the table stay below it.
  static const double _threshold = 0.7;

  /// Max tilt from lying flat (face up or down) in degrees; a slightly
  /// slanted table or a camera bump stays below it.
  static const double _maxTiltDegrees = 20;

  /// Max rotation rate (rad/s) that still counts as lying still. A phone held
  /// in the hand trembles above it, one on a table stays far below.
  static const double _maxRotation = 0.15;

  /// Motion must last this long before it counts as picking the phone up.
  static const pickUpTime = Duration(seconds: 1);

  /// Gaps in the motion shorter than this don't interrupt it.
  static const motionGap = Duration(milliseconds: 600);

  /// The phone counts as put down again after this long without motion.
  static const settleTime = Duration(seconds: 2);

  StreamSubscription<AccelerometerEvent>? _sub;
  StreamSubscription<GyroscopeEvent>? _gyroSub;

  /// Strongest rotation rate since the last accelerometer sample.
  double _rotation = 0;
  Timer? _countdownTimer;
  double? _prevX, _prevY, _prevZ;
  DateTime? _movingSince;
  DateTime? _lastMotion;

  final List<FocusPeriod> _periods = [];
  DateTime? _periodStart;

  bool get monitoring => _periodStart != null;

  /// False if the device has no (working) accelerometer.
  bool available = true;

  /// Seconds left including the hidden grace period; null while the phone
  /// lies still.
  int? _remaining;

  /// Seconds shown before the timer pauses (stays at 0 during the hidden
  /// grace period); null while the phone lies still.
  int? get countdown => _remaining == null
      ? null
      : (_remaining! - hiddenGraceSeconds).clamp(0, countdownSeconds);

  bool get pickedUp => _remaining != null;

  /// [since] may be earlier if the timer resumed on the lock screen.
  void start({DateTime? since}) {
    if (monitoring) return;
    _periodStart = since ?? DateTime.now();
    // No accelerometer plugin on desktop (e.g. when testing on Linux).
    if (!Platform.isAndroid && !Platform.isIOS) {
      available = false;
      notifyListeners();
      return;
    }
    _sub =
        accelerometerEventStream(
          samplingPeriod: const Duration(milliseconds: 200),
        ).listen(
          _onEvent,
          onError: (Object _) {
            available = false;
            _sub?.cancel();
            notifyListeners();
          },
        );
    // Optional: without a gyroscope only acceleration and tilt are checked.
    _gyroSub =
        gyroscopeEventStream(
          samplingPeriod: const Duration(milliseconds: 100),
        ).listen(
          (g) {
            final rate = math.sqrt(g.x * g.x + g.y * g.y + g.z * g.z);
            if (rate > _rotation) _rotation = rate;
          },
          onError: (Object _) {
            _gyroSub?.cancel();
            _gyroSub = null;
          },
        );
    notifyListeners();
  }

  /// Closes a run paused on the lock screen.
  void recordRun(DateTime start, DateTime end) {
    if (monitoring) {
      stop(at: end);
    } else if (end.isAfter(start)) {
      _periods.add(FocusPeriod(start: start, end: end, pickedUp: false));
    }
  }

  /// Stops monitoring and closes the current period. [at] is an earlier
  /// moment the timer really stopped (pressed in the Live Activity while the
  /// app was in the background); the timeline is cut off there.
  void stop({DateTime? at}) {
    if (!monitoring) return;
    _sub?.cancel();
    _sub = null;
    _gyroSub?.cancel();
    _gyroSub = null;
    _rotation = 0;
    _countdownTimer?.cancel();
    _closePeriod(DateTime.now(), pickedUp: pickedUp);
    if (at != null) _cutOff(at);
    _periodStart = null;
    _remaining = null;
    _prevX = _prevY = _prevZ = null;
    _movingSince = _lastMotion = null;
    notifyListeners();
  }

  /// Returns the periods recorded so far and forgets them.
  List<FocusPeriod> takePeriods() {
    final periods = List.of(_periods);
    _periods.clear();
    return periods;
  }

  void _closePeriod(DateTime end, {required bool pickedUp}) {
    final start = _periodStart!;
    if (end.isAfter(start)) {
      _periods.add(FocusPeriod(start: start, end: end, pickedUp: pickedUp));
    }
    _periodStart = end;
  }

  /// Drops what was recorded after [end].
  void _cutOff(DateTime end) {
    _periods.removeWhere((p) => !p.start.isBefore(end));
    if (_periods.isEmpty || !_periods.last.end.isAfter(end)) return;
    final last = _periods.removeLast();
    _periods.add(
      FocusPeriod(start: last.start, end: end, pickedUp: last.pickedUp),
    );
  }

  void _onEvent(AccelerometerEvent e) {
    final px = _prevX, py = _prevY, pz = _prevZ;
    _prevX = e.x;
    _prevY = e.y;
    _prevZ = e.z;
    if (px == null || py == null || pz == null) return;
    final dx = e.x - px, dy = e.y - py, dz = e.z - pz;
    final motion = math.sqrt(dx * dx + dy * dy + dz * dz);

    final rotation = _rotation;
    _rotation = 0;

    final now = DateTime.now();
    if (isMotion(change: motion, rotation: rotation, x: e.x, y: e.y, z: e.z)) {
      if (_lastMotion == null || now.difference(_lastMotion!) > motionGap) {
        _movingSince = now;
      }
      _lastMotion = now;
      if (!pickedUp && now.difference(_movingSince!) >= pickUpTime) {
        _startCountdown(_movingSince!);
      }
    }
  }

  static bool isMotion({
    required double change,
    double rotation = 0,
    required double x,
    required double y,
    required double z,
  }) => change >= _threshold || rotation >= _maxRotation || !_isFlat(x, y, z);

  /// Whether gravity points (almost) straight through the screen, i.e. the
  /// phone lies flat on its back or face down.
  static bool _isFlat(double x, double y, double z) {
    final g = math.sqrt(x * x + y * y + z * z);
    if (g < 1) return false; // free fall / no reading
    final tilt = math.acos((z.abs() / g).clamp(0.0, 1.0)) * 180 / math.pi;
    return tilt <= _maxTiltDegrees;
  }

  void _startCountdown(DateTime since) {
    _closePeriod(since, pickedUp: false);
    _remaining = countdownSeconds + hiddenGraceSeconds;
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final lastMotion = _lastMotion!;
      if (DateTime.now().difference(lastMotion) >= settleTime) {
        // Put down again in time: the pick-up ends with the last motion.
        _countdownTimer?.cancel();
        _closePeriod(lastMotion, pickedUp: true);
        _remaining = null;
      } else {
        _remaining = _remaining! - 1;
        if (_remaining! <= 0) {
          onTimeout();
          return;
        }
      }
      notifyListeners();
    });
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _gyroSub?.cancel();
    _countdownTimer?.cancel();
    super.dispose();
  }
}
