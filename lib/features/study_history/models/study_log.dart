// A study session as the web app's study_log stores it, with its
// interruptions and reflection: what /api/study_log/save takes and
// /api/study_log/mine returns. The session sync exchanges these.
//
// The app sends a session with its course, if it has one, and the day it
// started here; the web app puts it under the sheet of that course that is
// active on that day, or under no sheet if there is none.
//
// The app records a session as periods in which the phone lay still or was
// picked up; the gaps between them are pauses. The web app stores the
// interruptions instead: picked-up periods and pauses, the rest of the span
// is still time. fromSession and toSession convert between the two.

import 'package:paola_mobile/features/timer/models/focus_session.dart';
import 'package:paola_mobile/features/timer/models/study_activity.dart';
import 'package:paola_mobile/features/timer/models/timer_mode.dart';

/// Where the session sync reads and writes study_log: PaolaApi, or a fake in
/// tests.
abstract interface class StudyLogRemote {
  /// All study sessions of the user (GET /api/study_log/mine).
  Future<List<StudyLog>> studyLogs();

  /// Creates [log], or updates it if the web app already has its client
  /// session id (POST /api/study_log/save). Returns its study_log id.
  Future<int> saveStudyLog(StudyLog log);

  /// Deletes the user's sessions with the study_log ids [ids], skipping ids
  /// the web app doesn't have (POST /api/study_log/delete). Returns how many
  /// it deleted.
  Future<int> deleteStudyLogs(List<int> ids);
}

enum InterruptionKind {
  pickedUp('picked_up'),
  pause('pause');

  const InterruptionKind(this.key);

  /// Value of study_log_interruption.kind in the web app.
  final String key;
}

/// A picked-up period or a pause of a session.
class StudyLogInterruption {
  final InterruptionKind kind;
  final DateTime start;
  final DateTime end;

  const StudyLogInterruption({
    required this.kind,
    required this.start,
    required this.end,
  });

  /// Null for a kind this app version doesn't know.
  static StudyLogInterruption? fromJson(Map<String, dynamic> json) {
    final kind = InterruptionKind.values
        .where((k) => k.key == json['kind'])
        .firstOrNull;
    if (kind == null) return null;
    return StudyLogInterruption(
      kind: kind,
      start: _time(json['start']),
      end: _time(json['end']),
    );
  }

  Map<String, dynamic> toJson() => {
    'kind': kind.key,
    'start': start.millisecondsSinceEpoch,
    'end': end.millisecondsSinceEpoch,
  };
}

DateTime _time(Object? ms) =>
    DateTime.fromMillisecondsSinceEpoch((ms as num).toInt());

class StudyLog {
  /// Id of the study_log row; null before the web app has the session.
  final int? id;

  /// Null for sessions of the web timer.
  final String? clientSessionId;

  /// Sheet the web app put the session under; null before it has it, and if
  /// the session lies on no sheet.
  final int? sheetId;

  /// Null if the session has no course.
  final int? courseId;

  /// Start and end of the session; the span includes pauses.
  final DateTime start;
  final DateTime end;

  /// Time studied without pauses; picked-up time counts.
  final Duration duration;

  final TimerMode mode;
  final bool hadAhaMoment;
  final List<StudyLogInterruption> interruptions;
  final List<ActivityReflection> reflection;

  const StudyLog({
    this.id,
    required this.clientSessionId,
    this.sheetId,
    required this.courseId,
    required this.start,
    required this.end,
    required this.duration,
    required this.mode,
    this.hadAhaMoment = false,
    this.interruptions = const [],
    this.reflection = const [],
  });

  /// [session] of this app: picked-up periods become picked_up
  /// interruptions, gaps between periods pauses.
  factory StudyLog.fromSession(FocusSession session) {
    final periods = [...session.periods]
      ..sort((a, b) => a.start.compareTo(b.start));
    final interruptions = <StudyLogInterruption>[];
    DateTime? end;
    for (final p in periods) {
      if (end != null && p.start.isAfter(end)) {
        interruptions.add(
          StudyLogInterruption(
            kind: InterruptionKind.pause,
            start: end,
            end: p.start,
          ),
        );
      }
      if (p.pickedUp) {
        interruptions.add(
          StudyLogInterruption(
            kind: InterruptionKind.pickedUp,
            start: p.start,
            end: p.end,
          ),
        );
      }
      if (end == null || p.end.isAfter(end)) end = p.end;
    }
    // The web app wants every interruption within start to end.
    final first = periods.firstOrNull?.start;
    final start = first != null && first.isBefore(session.start)
        ? first
        : session.start;
    return StudyLog(
      clientSessionId: session.clientSessionId,
      courseId: session.courseId,
      start: start,
      end: end ?? start,
      duration: session.duration,
      mode: session.mode,
      hadAhaMoment: session.hadAhaMoment,
      interruptions: interruptions,
      reflection: session.reflection ?? const [],
    );
  }

  /// A session of /api/study_log/mine. Interruptions and activities this app
  /// version doesn't know are left out.
  factory StudyLog.fromJson(Map<String, dynamic> json) {
    final pomodoro = json['is_pomodoro'] == true;
    return StudyLog(
      id: (json['id'] as num).toInt(),
      clientSessionId: json['client_session_id'] as String?,
      sheetId: (json['sheet_id'] as num?)?.toInt(),
      courseId: (json['course_id'] as num?)?.toInt(),
      start: _time(json['start']),
      end: _time(json['end']),
      duration: Duration(seconds: (json['duration'] as num).toInt()),
      // The web timer stores no mode, only whether it was a pomodoro.
      mode:
          TimerMode.values.asNameMap()[json['timer_mode']] ??
          (pomodoro ? TimerMode.pomodoro : TimerMode.stopwatch),
      hadAhaMoment: json['had_aha_moment'] == true,
      interruptions: [
        for (final i in (json['interruptions'] as List?) ?? const [])
          ?StudyLogInterruption.fromJson(Map<String, dynamic>.from(i as Map)),
      ],
      reflection: [
        for (final r in (json['reflection'] as List?) ?? const [])
          ?ActivityReflection.fromJson(Map<String, dynamic>.from(r as Map)),
      ],
    );
  }

  /// The day [start] falls on here, "YYYY-MM-DD": the web app picks the sheet
  /// by it, as a sheet's dates are days in the course's time zone.
  String get localDate {
    final day = start.toLocal();
    String two(int n) => '$n'.padLeft(2, '0');
    return '${day.year}-${two(day.month)}-${two(day.day)}';
  }

  /// Body of /api/study_log/save.
  Map<String, dynamic> toSaveJson() => {
    'client_session_id': clientSessionId,
    'course_id': courseId,
    'local_date': localDate,
    'start': start.millisecondsSinceEpoch,
    'end': end.millisecondsSinceEpoch,
    'duration': duration.inSeconds,
    'timer_mode': mode.name,
    'had_aha_moment': hadAhaMoment,
    'interruptions': [for (final i in interruptions) i.toJson()],
    'reflection': [for (final r in reflection) r.toJson()],
  };

  /// The session as this app stores it: still periods between the
  /// interruptions, picked-up ones for them, pauses as gaps.
  FocusSession toSession() {
    final periods = <FocusPeriod>[];
    if (interruptions.isEmpty) {
      // The web timer records no interruptions, and its end can include
      // pauses it didn't record: one period over the duration.
      periods.add(
        FocusPeriod(start: start, end: start.add(duration), pickedUp: false),
      );
    } else {
      final sorted = [...interruptions]
        ..sort((a, b) => a.start.compareTo(b.start));
      var at = start;
      for (final i in sorted) {
        if (i.start.isAfter(at)) {
          periods.add(FocusPeriod(start: at, end: i.start, pickedUp: false));
        }
        if (i.kind == InterruptionKind.pickedUp) {
          periods.add(FocusPeriod(start: i.start, end: i.end, pickedUp: true));
        }
        if (i.end.isAfter(at)) at = i.end;
      }
      if (end.isAfter(at)) {
        periods.add(FocusPeriod(start: at, end: end, pickedUp: false));
      }
    }
    return FocusSession(
      start: start,
      mode: mode,
      periods: periods,
      clientSessionId: clientSessionId,
      reflection: reflection.isEmpty ? null : reflection,
      hadAhaMoment: hadAhaMoment,
      courseId: courseId,
    );
  }
}
