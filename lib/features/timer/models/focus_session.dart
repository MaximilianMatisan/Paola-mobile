// A recorded timer session. Stored locally (core/data/local_database.dart).

import 'package:paola_mobile/features/timer/models/study_activity.dart';
import 'package:paola_mobile/features/timer/models/timer_mode.dart';

/// Part of a timer session in which the phone layed still or was picked up
class FocusPeriod {
  final DateTime start;
  final DateTime end;
  final bool pickedUp;

  FocusPeriod({required this.start, required this.end, required this.pickedUp});

  Duration get duration => end.difference(start);

  factory FocusPeriod.fromJson(Map<String, dynamic> json) => FocusPeriod(
    start: DateTime.fromMillisecondsSinceEpoch((json['start'] as num).toInt()),
    end: DateTime.fromMillisecondsSinceEpoch((json['end'] as num).toInt()),
    pickedUp: json['picked_up'] == true,
  );

  Map<String, dynamic> toJson() => {
    'start': start.millisecondsSinceEpoch,
    'end': end.millisecondsSinceEpoch,
    'picked_up': pickedUp,
  };
}

/// A recorded timer session. Gaps between the periods are pauses.
class FocusSession {
  final DateTime start;
  final TimerMode mode;
  final List<FocusPeriod> periods;

  /// ID the app gave the session when it was first saved (a UUID); the web
  /// app recognises the session by it. Null before the first save and for
  /// sessions that come from the web app.
  final String? clientSessionId;

  /// What was done in the session; null if the user gave no reflection.
  final List<ActivityReflection>? reflection;

  final bool hadAhaMoment;

  /// Optional description of the aha moment.
  final String? ahaMomentDescription;

  /// The course selected when the session was recorded; null if none was
  /// (offline-only use, or recorded before courses existed in the app).
  final int? courseId;

  FocusSession({
    required this.start,
    required this.mode,
    required this.periods,
    this.clientSessionId,
    this.reflection,
    this.hadAhaMoment = false,
    this.ahaMomentDescription,
    this.courseId,
  });

  /// The session with [reflection], optionally carrying a new aha moment.
  /// The description follows the answer:
  ///
  /// - [hadAhaMoment] omitted: the stored answer and description stay.
  /// - `true`: [ahaMomentDescription] replaces the stored one; null clears
  ///   it instead of keeping stale text.
  /// - `false`: a stored description is cleared, not kept stale.
  FocusSession withReflection(
    List<ActivityReflection>? reflection, {
    bool? hadAhaMoment,
    String? ahaMomentDescription,
  }) {
    final had = hadAhaMoment ?? this.hadAhaMoment;
    return FocusSession(
      start: start,
      mode: mode,
      periods: periods,
      clientSessionId: clientSessionId,
      reflection: reflection,
      hadAhaMoment: had,
      ahaMomentDescription: hadAhaMoment == null
          ? this.ahaMomentDescription
          : (had ? ahaMomentDescription : null),
      courseId: courseId,
    );
  }

  FocusSession withPeriods(List<FocusPeriod> periods) => FocusSession(
    start: start,
    mode: mode,
    periods: periods,
    clientSessionId: clientSessionId,
    reflection: reflection,
    hadAhaMoment: hadAhaMoment,
    ahaMomentDescription: ahaMomentDescription,
    courseId: courseId,
  );

  FocusSession inCourse(int? courseId) => FocusSession(
    start: start,
    mode: mode,
    periods: periods,
    clientSessionId: clientSessionId,
    reflection: reflection,
    hadAhaMoment: hadAhaMoment,
    ahaMomentDescription: ahaMomentDescription,
    courseId: courseId,
  );

  bool get pomodoro => mode == TimerMode.pomodoro;

  Duration get duration =>
      periods.fold(Duration.zero, (sum, p) => sum + p.duration);

  /// A session from the columns of the local database
  /// (core/data/local_database.dart), periods and reflection decoded.
  factory FocusSession.fromJson(Map<String, dynamic> json) => FocusSession(
    start: DateTime.fromMillisecondsSinceEpoch(
      (json['session_start'] as num).toInt(),
    ),
    mode:
        TimerMode.values.asNameMap()[json['timer_mode']] ?? TimerMode.stopwatch,
    clientSessionId: json['client_session_id'] as String?,
    periods: [
      for (final p in json['periods'] as List)
        FocusPeriod.fromJson(p as Map<String, dynamic>),
    ],
    reflection: switch (json['reflection']) {
      final List list => [
        for (final r in list)
          ?ActivityReflection.fromJson(r as Map<String, dynamic>),
      ],
      _ => null,
    },
    hadAhaMoment: json['had_aha_moment'] == true,
    ahaMomentDescription: json['aha_moment_description'] as String?,
  );
}
