// iOS records the accelerometer itself while the app is suspended or the
// screen is locked (CMSensorRecorder, ios/Runner/SensorRecorderChannel.swift).
// When a session is saved, the pick-ups in that recording are added to the
// session's timeline, so time outside the app counts too. Android: no-op.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:paola_mobile/features/timer/models/focus_session.dart';
import 'package:paola_mobile/features/timer/services/pick_up_detection.dart';

class SensorRecorder {
  static const _channel = MethodChannel('paola/sensor_recorder');

  /// Longest recording iOS allows in one go.
  static const _maxDuration = Duration(hours: 12);

  static bool get supported => Platform.isIOS;

  /// Starts (or extends) the system recording; called whenever the timer
  /// starts running. The first call asks for the motion permission.
  static Future<void> start() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('start', {
        'seconds': _maxDuration.inSeconds,
      });
    } on PlatformException {
      // No recording: the session keeps what the live detection found.
    } on MissingPluginException {
      // Same, e.g. in widget tests.
    }
  }

  /// [session] with the pick-ups from the system recording added. Unchanged
  /// without a recording (not supported, permission denied, error).
  static Future<FocusSession> refine(FocusSession session) async {

    if (!supported || session.periods.isEmpty) return session;

    try {
      final samples = await _fetch(
        session.periods.first.start,
        session.periods.last.end,
      );

      if (samples.length < 2) return session;

      return session.withPeriods(
        applyPickUps(session.periods, detectPickUps(samples)),
      );
    } catch (_) {
      return session;
    }
  }

  static Future<List<MotionSample>> _fetch(DateTime from, DateTime to) async {
    final data = await _channel.invokeMethod<Float64List>('fetch', {
      'fromMs': from.millisecondsSinceEpoch,
      'toMs': to.millisecondsSinceEpoch,
    });

    if (data == null) return const [];

    return [
      for (var i = 0; i + 3 < data.length; i += 4)
        MotionSample(
          DateTime.fromMillisecondsSinceEpoch(data[i].round()),
          data[i + 1],
          data[i + 2],
          data[i + 3],
        ),
    ];
  }
}
