// The pick-up rules of movement_sensor.dart as pure functions over recorded
// accelerometer samples, used to fill in the time the app spent in the
// background from the system's recording (sensor_recorder.dart). The
// recording has no gyroscope, so only acceleration change and tilt count.

import 'dart:math' as math;

import 'package:paola_mobile/features/timer/models/focus_session.dart';
import 'package:paola_mobile/features/timer/services/movement_sensor.dart';

/// One accelerometer reading in m/(s^2).
class MotionSample {
  final DateTime time;
  final double x, y, z;

  const MotionSample(this.time, this.x, this.y, this.z);
}

typedef TimeRange = ({DateTime start, DateTime end});

List<TimeRange> detectPickUps(List<MotionSample> samples) {
  final pickUps = <TimeRange>[];
  DateTime? movingSince, lastMotion;
  var pickedUp = false;

  for (var i = 1; i < samples.length; i++) {
    final before = samples[i - 1], s = samples[i];

    if (pickedUp &&
        s.time.difference(lastMotion!) >= MovementSensor.settleTime) {
      pickUps.add((start: movingSince!, end: lastMotion));
      pickedUp = false;
    }

    final dx = s.x - before.x, dy = s.y - before.y, dz = s.z - before.z;
    final change = math.sqrt(dx * dx + dy * dy + dz * dz);

    if (!MovementSensor.isMotion(change: change, x: s.x, y: s.y, z: s.z)) {
      continue;
    }

    if (!pickedUp &&
        (lastMotion == null || s.time.difference(lastMotion) > MovementSensor.motionGap)) {
      movingSince = s.time;
    }

    lastMotion = s.time;

    if (!pickedUp && s.time.difference(movingSince!) >= MovementSensor.pickUpTime) {
      pickedUp = true;
    }
  }

  if (pickedUp) pickUps.add((start: movingSince!, end: samples.last.time));

  return pickUps;
}

List<FocusPeriod> applyPickUps(
  List<FocusPeriod> periods,
  List<TimeRange> pickUps,
) {
  if (pickUps.isEmpty) return periods;

  final result = <FocusPeriod>[];

  for (final p in periods) {
    final cuts = <DateTime>{p.start, p.end};
    for (final r in pickUps) {
      for (final t in [r.start, r.end]) {
        if (t.isAfter(p.start) && t.isBefore(p.end)) cuts.add(t);
      }
    }

    final sorted = cuts.toList()..sort();

    for (var i = 0; i + 1 < sorted.length; i++) {
      final start = sorted[i], end = sorted[i + 1];
      final picked = p.pickedUp ||
          pickUps.any((r) => !start.isBefore(r.start) && !end.isAfter(r.end));
      final last = result.lastOrNull;

      if (last != null && last.end == start && last.pickedUp == picked) {
        result[result.length - 1] = FocusPeriod(
          start: last.start,
          end: end,
          pickedUp: picked,
        );
      } else {
        result.add(FocusPeriod(start: start, end: end, pickedUp: picked));
      }
    }
  }
  return result;
}
