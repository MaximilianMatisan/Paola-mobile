import 'package:flutter_test/flutter_test.dart';
import 'package:paola_mobile/features/study_history/models/study_log.dart';
import 'package:paola_mobile/features/timer/models/focus_session.dart';
import 'package:paola_mobile/features/timer/models/mood.dart';
import 'package:paola_mobile/features/timer/models/study_activity.dart';
import 'package:paola_mobile/features/timer/models/timer_mode.dart';

DateTime at(int hour, int minute, [int second = 0, int ms = 0]) =>
    DateTime(2026, 11, 25, hour, minute, second, ms);

int ms(DateTime t) => t.millisecondsSinceEpoch;

FocusPeriod still(DateTime start, DateTime end) =>
    FocusPeriod(start: start, end: end, pickedUp: false);

FocusPeriod pickedUp(DateTime start, DateTime end) =>
    FocusPeriod(start: start, end: end, pickedUp: true);

/// Periods as comparable records.
List<(DateTime, DateTime, bool)> spans(List<FocusPeriod> periods) => [
  for (final p in periods) (p.start, p.end, p.pickedUp),
];

/// A session as /api/study_log/mine returns it after the app saved it
/// (copied from a test against the dev server).
const mineFromApp = {
  'id': 112,
  'client_session_id': 'e2e-23',
  'source': 'mobile',
  'sheet_id': 1,
  'course_id': 2,
  'exercise_id': null,
  'start': 1795593600000,
  'end': 1795596000000,
  'duration': 1800,
  'timer_mode': 'flowtime',
  'is_pomodoro': false,
  'had_aha_moment': true,
  'interruptions': [
    {'kind': 'picked_up', 'start': 1795593900623, 'end': 1795593990956},
    {'kind': 'pause', 'start': 1795594500500, 'end': 1795595100500},
  ],
  'reflection': [
    {'activity': 'exercises', 'rating': 'good', 'seconds': 1200},
    {'activity': 'organize', 'rating': null, 'seconds': 600},
  ],
};

/// A session of the web timer: no client id, no mode, no lists, and an end
/// that includes 5 minutes of pause it didn't record.
const mineFromWeb = {
  'id': 113,
  'client_session_id': null,
  'source': 'web',
  'sheet_id': 1,
  'course_id': 2,
  'exercise_id': 2,
  'start': 1795593600000,
  'end': 1795594500000,
  'duration': 600,
  'timer_mode': null,
  'is_pomodoro': true,
  'had_aha_moment': false,
  'interruptions': [],
  'reflection': [],
};

void main() {
  group('fromSession and toSaveJson', () {
    // Still 10:00-10:10, picked up until 10:12, still until 10:20, paused
    // until 10:25, still until 10:40: 35 minutes studied.
    final session = FocusSession(
      start: at(10, 0),
      mode: TimerMode.pomodoro,
      clientSessionId: 'abc',
      courseId: 2,
      hadAhaMoment: true,
      periods: [
        still(at(10, 0), at(10, 10)),
        pickedUp(at(10, 10), at(10, 12)),
        still(at(10, 12), at(10, 20)),
        still(at(10, 25), at(10, 40)),
      ],
      reflection: const [
        ActivityReflection(
          activity: StudyActivity.exercises,
          rating: Mood.good,
          seconds: 1500,
        ),
        ActivityReflection(
          activity: StudyActivity.organize,
          rating: null,
          seconds: 600,
        ),
      ],
    );

    test('turns picked-up periods and gaps into interruptions', () {
      expect(StudyLog.fromSession(session).toSaveJson(), {
        'client_session_id': 'abc',
        'course_id': 2,
        'local_date': '2026-11-25',
        'start': ms(at(10, 0)),
        'end': ms(at(10, 40)),
        'duration': 2100,
        'timer_mode': 'pomodoro',
        'had_aha_moment': true,
        'interruptions': [
          {'kind': 'picked_up', 'start': ms(at(10, 10)), 'end': ms(at(10, 12))},
          {'kind': 'pause', 'start': ms(at(10, 20)), 'end': ms(at(10, 25))},
        ],
        'reflection': [
          {'activity': 'exercises', 'rating': 'good', 'seconds': 1500},
          {'activity': 'organize', 'rating': null, 'seconds': 600},
        ],
      });
    });

    test('sends an empty reflection for a session without one', () {
      final json = StudyLog.fromSession(
        session.withReflection(null),
      ).toSaveJson();
      expect(json['reflection'], isEmpty);
    });

    test('sends a session without a course with course_id null', () {
      final json = StudyLog.fromSession(session.inCourse(null)).toSaveJson();
      expect(json.containsKey('course_id'), isTrue);
      expect(json['course_id'], isNull);
    });

    test('starts at the first period if it begins before the session', () {
      final early = FocusSession(
        start: at(10, 1),
        mode: TimerMode.stopwatch,
        periods: [still(at(10, 0), at(10, 30))],
      );
      final log = StudyLog.fromSession(early);
      expect(log.start, at(10, 0));
      expect(log.end, at(10, 30));
    });

    test('local_date is the day the session started here', () {
      // Shortly after midnight: in UTC it may still be the day before.
      final night = DateTime(2026, 11, 30, 0, 30);
      final log = StudyLog.fromSession(
        FocusSession(
          start: night,
          mode: TimerMode.stopwatch,
          periods: [still(night, night.add(const Duration(minutes: 20)))],
        ),
      );
      expect(log.toSaveJson()['local_date'], '2026-11-30');
    });
  });

  group('fromJson and toSession', () {
    test('rebuilds the periods of a session saved by the app', () {
      final log = StudyLog.fromJson(mineFromApp);
      expect(log.id, 112);
      expect(log.clientSessionId, 'e2e-23');
      expect(log.sheetId, 1);
      expect(log.courseId, 2);
      expect(log.mode, TimerMode.flowtime);
      expect(log.interruptions.map((i) => i.kind), [
        InterruptionKind.pickedUp,
        InterruptionKind.pause,
      ]);

      final s = log.toSession();
      final t = DateTime.fromMillisecondsSinceEpoch;
      expect(spans(s.periods), [
        (t(1795593600000), t(1795593900623), false),
        (t(1795593900623), t(1795593990956), true),
        (t(1795593990956), t(1795594500500), false),
        (t(1795595100500), t(1795596000000), false),
      ]);
      expect(s.duration, const Duration(seconds: 1800));
      expect(s.clientSessionId, 'e2e-23');
      expect(s.courseId, 2);
      expect(s.hadAhaMoment, isTrue);
      expect(s.reflection!.map((r) => (r.activity, r.rating, r.seconds)), [
        (StudyActivity.exercises, Mood.good, 1200),
        (StudyActivity.organize, null, 600),
      ]);
    });

    test('gives a web timer session one period over its duration', () {
      final s = StudyLog.fromJson(mineFromWeb).toSession();
      final start = DateTime.fromMillisecondsSinceEpoch(1795593600000);
      expect(spans(s.periods), [
        (start, start.add(const Duration(minutes: 10)), false),
      ]);
      expect(s.mode, TimerMode.pomodoro);
      expect(s.clientSessionId, isNull);
      expect(s.reflection, isNull);
      expect(s.courseId, 2);
    });

    test('reads a session without a course and sheet', () {
      final log = StudyLog.fromJson({
        ...mineFromApp,
        'sheet_id': null,
        'course_id': null,
      });
      expect(log.sheetId, isNull);
      expect(log.courseId, isNull);
      expect(log.toSession().courseId, isNull);
    });

    test('leaves out what this app version doesn\'t know', () {
      final log = StudyLog.fromJson({
        ...mineFromApp,
        'timer_mode': 'egg',
        'interruptions': [
          {'kind': 'nap', 'start': 1795593900000, 'end': 1795594000000},
        ],
        'reflection': [
          {'activity': 'dancing', 'rating': 'good', 'seconds': 60},
        ],
      });
      expect(log.mode, TimerMode.stopwatch);
      expect(log.interruptions, isEmpty);
      expect(log.toSession().reflection, isNull);
    });
  });

  test('a session survives the way to the web app and back', () {
    final session = FocusSession(
      start: at(9, 0),
      mode: TimerMode.flowtime,
      clientSessionId: 'round-trip',
      courseId: 2,
      periods: [
        still(at(9, 0), at(9, 5, 0, 123)),
        pickedUp(at(9, 5, 0, 123), at(9, 6, 30, 456)),
        still(at(9, 6, 30, 456), at(9, 20)),
        still(at(9, 30), at(9, 45)),
      ],
      reflection: const [
        ActivityReflection(
          activity: StudyActivity.quizzes,
          rating: Mood.normal,
          seconds: 1800,
        ),
      ],
    );

    // What the web app stores and returns: the body of save plus id, sheet
    // and is_pomodoro.
    final saved = StudyLog.fromSession(session).toSaveJson();
    final back = StudyLog.fromJson({
      ...saved,
      'id': 7,
      'sheet_id': 1,
      'is_pomodoro': false,
    }).toSession();

    expect(spans(back.periods), spans(session.periods));
    expect(back.duration, session.duration);
    expect(back.mode, TimerMode.flowtime);
    expect(back.clientSessionId, 'round-trip');
    expect(back.courseId, 2);
    expect(back.reflection!.single.activity, StudyActivity.quizzes);
  });
}
