import 'package:flutter/services.dart';

/// Runs completed on the lock screen and the state to resume in Flutter.
class TimerUpdate {
  final List<({DateTime start, DateTime end})> runs;
  final DateTime? runStart;
  final DateTime? finishedAt;
  final String? mood;
  final bool breakDiscarded;

  const TimerUpdate({
    required this.runs,
    required this.runStart,
    required this.finishedAt,
    required this.mood,
    required this.breakDiscarded,
  });
}

class TimerBridge {
  static const _methodChannel = MethodChannel('interactivenotification/state');

  /// Pair each pause with the preceding start, which may have been in Flutter.
  static Future<TimerUpdate?> consume({DateTime? runStart}) async {
    final data = await _methodChannel.invokeMapMethod<String, dynamic>(
      'consumeTimerUpdate',
    );
    if (data == null || data.isEmpty) return null;

    final runs = <({DateTime start, DateTime end})>[];
    for (final change in data['pendingTimerChanges'] as List? ?? const []) {
      final at = DateTime.fromMillisecondsSinceEpoch(change['atMs'] as int);
      if (change['paused'] as bool) {
        if (runStart != null && at.isAfter(runStart)) {
          runs.add((start: runStart, end: at));
        }
        runStart = null;
      } else {
        runStart ??= at;
      }
    }

    final end = data['pendingFinishedAtMs'] as int?;
    return TimerUpdate(
      runs: runs,
      runStart: runStart,
      finishedAt: end == null ? null : DateTime.fromMillisecondsSinceEpoch(end),
      mood: data['pendingSelfAssessmentMood'] as String?,
      breakDiscarded: data['pendingBreakDiscarded'] == true,
    );
  }
}
