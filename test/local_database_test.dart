import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:paola_mobile/core/data/local_database.dart';
import 'package:paola_mobile/core/data/sql_seed.dart';
import 'package:paola_mobile/features/courses/models/course.dart';
import 'package:paola_mobile/features/timer/models/focus_session.dart';
import 'package:paola_mobile/features/timer/models/mood.dart';
import 'package:paola_mobile/features/timer/models/study_activity.dart';
import 'package:paola_mobile/features/timer/models/timer_mode.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

FocusSession session(
  DateTime start, {
  int minutes = 25,
  bool pickedUp = false,
}) => FocusSession(
  start: start,
  mode: TimerMode.pomodoro,
  periods: [
    FocusPeriod(
      start: start,
      end: start.add(Duration(minutes: minutes)),
      pickedUp: pickedUp,
    ),
  ],
);

void main() {
  final db = LocalDatabase.instance;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() => db.init(path: inMemoryDatabasePath));
  tearDown(() => db.close());

  test('stores and reads back sessions, newest first', () async {
    final older = DateTime(2026, 11, 1, 9);
    final newer = DateTime(2026, 11, 2, 14);
    await db.saveSession(session(older, pickedUp: true));
    await db.saveSession(
      session(newer).withReflection([
        const ActivityReflection(
          activity: StudyActivity.exercises,
          rating: Mood.good,
          seconds: 600,
        ),
      ]),
    );

    final sessions = await db.sessions();
    expect(sessions.map((s) => s.start), [newer, older]);
    expect(sessions.last.periods.single.pickedUp, isTrue);
    expect(sessions.first.reflection!.single.activity, StudyActivity.exercises);
    expect(sessions.first.reflection!.single.seconds, 600);
    expect(sessions.first.reflection!.single.rating, Mood.good);
    expect(sessions.last.reflection, isNull);
  });

  test('saving the same start again replaces the session', () async {
    final start = DateTime(2026, 11, 2, 10);
    await db.saveSession(session(start, minutes: 10));
    await db.saveSession(session(start, minutes: 30));

    final sessions = await db.sessions();
    expect(sessions, hasLength(1));
    expect(sessions.single.duration, const Duration(minutes: 30));
  });

  test('editing a synced reflection queues the same session again', () async {
    ActivityReflection rating(Mood mood) => ActivityReflection(
      activity: StudyActivity.exercises,
      rating: mood,
      seconds: 1500,
    );

    final s = session(DateTime(2026, 11, 2, 10));
    await db.saveSession(s.withReflection([rating(Mood.good)]));
    final original = (await db.unsyncedSessions()).single;
    final id = original.clientSessionId!;
    await db.markSaved(id, 42);
    expect(await db.unsyncedSessions(), isEmpty);

    await db.saveSession(original.withReflection([rating(Mood.bad)]));
    await db.addServerSessions([(serverId: 42, session: original)]);
    final edited = (await db.unsyncedSessions()).single;
    expect(edited.clientSessionId, id);
    expect(edited.reflection!.single.rating, Mood.bad);

    await db.markSaved(id, 42);
    expect(await db.unsyncedSessions(), isEmpty);
  });

  test(
    'aha moment is stored, edited, and removed with the reflection',
    () async {
      final start = DateTime(2026, 11, 2, 10);
      await db.saveSession(
        FocusSession(
          start: start,
          mode: TimerMode.pomodoro,
          periods: [
            FocusPeriod(
              start: start,
              end: start.add(const Duration(minutes: 25)),
              pickedUp: false,
            ),
          ],
          hadAhaMoment: true,
          ahaMomentDescription: 'Pie charts are deltas.',
        ),
      );

      // Editing keeps the answer and the description.
      await db.saveSession(
        (await db.sessions()).single.withReflection(
          null,
          hadAhaMoment: true,
          ahaMomentDescription: 'Deltas, not targets.',
        ),
      );
      var stored = (await db.sessions()).single;
      expect(stored.hadAhaMoment, isTrue);
      expect(stored.ahaMomentDescription, 'Deltas, not targets.');

      // Answering "no" removes the description, not just the answer.
      await db.saveSession(
        stored.withReflection(
          null,
          hadAhaMoment: false,
          ahaMomentDescription: null,
        ),
      );
      stored = (await db.sessions()).single;
      expect(stored.hadAhaMoment, isFalse);
      expect(stored.ahaMomentDescription, isNull);
    },
  );

  test('withReflection: an omitted answer keeps the stored description', () {
    final s = FocusSession(
      start: DateTime(2026, 11, 2, 10),
      mode: TimerMode.pomodoro,
      periods: [
        FocusPeriod(
          start: DateTime(2026, 11, 2, 10),
          end: DateTime(2026, 11, 2, 10, 25),
          pickedUp: false,
        ),
      ],
      hadAhaMoment: true,
      ahaMomentDescription: 'Deltas, not targets.',
    );

    // Only the reflection changes, so answer and description stay.
    final updated = s.withReflection(null);
    expect(updated.hadAhaMoment, isTrue);
    expect(updated.ahaMomentDescription, 'Deltas, not targets.');
  });

  test('withReflection: yes with no description clears a stored one', () {
    final s = FocusSession(
      start: DateTime(2026, 11, 2, 10),
      mode: TimerMode.pomodoro,
      periods: [
        FocusPeriod(
          start: DateTime(2026, 11, 2, 10),
          end: DateTime(2026, 11, 2, 10, 25),
          pickedUp: false,
        ),
      ],
      hadAhaMoment: true,
      ahaMomentDescription: 'Deltas, not targets.',
    );

    final updated = s.withReflection(null, hadAhaMoment: true);
    expect(updated.hadAhaMoment, isTrue);
    expect(updated.ahaMomentDescription, isNull);
  });

  test('deleted sessions disappear', () async {
    final s = session(DateTime(2026, 11, 2, 10));
    await db.saveSession(s);
    await db.deleteSession(s);
    expect(await db.sessions(), isEmpty);
  });

  test('studyTimeOn sums the sessions of that day only', () async {
    await db.saveSession(session(DateTime(2026, 11, 1, 23, 50), minutes: 20));
    await db.saveSession(session(DateTime(2026, 11, 2, 8), minutes: 25));
    await db.saveSession(session(DateTime(2026, 11, 2, 15), minutes: 40));

    expect(
      await db.studyTimeOn(DateTime(2026, 11, 2, 12)),
      const Duration(minutes: 65),
    );
    expect(
      await db.studyTimeOn(DateTime(2026, 11, 1)),
      const Duration(minutes: 20),
    );
  });

  test('notifies listeners when sessions change', () async {
    var changes = 0;
    void listener() => changes++;
    db.sessionsChanged.addListener(listener);
    final s = session(DateTime(2026, 11, 2, 10));
    await db.saveSession(s);
    await db.deleteSession(s);
    db.sessionsChanged.removeListener(listener);
    expect(changes, 2);
  });

  group('courses', () {
    final seedFile = File('assets/db/init-courses.sql').readAsStringSync();
    Future<void> seed([String? sql]) => db.applySeed(sql ?? seedFile);

    test('the seed file loads and its codes join courses', () async {
      await seed();
      expect(await db.courses(), isEmpty);

      final r = await db.joinWithCode('eip001');
      expect(r.outcome, JoinOutcome.joined);
      final courses = await db.courses();
      expect(courses.single.title, 'EiP');
      expect(courses.single.role, CourseRole.student);
      expect(await db.pendingJoins(), [(courseId: 2, code: 'eip001')]);

      expect((await db.joinWithCode('nope')).outcome, JoinOutcome.notFound);
    });

    test('a statement SQLite refuses names its number', () async {
      await expectLater(
        seed('''
          INSERT INTO `course` (`id`, `title`) VALUES (1, 'A');
          INSERT INTO `course` (`id`, `nope`) VALUES (2, 'B');
        '''),
        throwsA(isA<SeedException>().having((e) => e.number, 'number', 2)),
      );
      // MariaDB-only syntax fails the same way.
      await expectLater(
        seed('''
          INSERT INTO `course` (`id`, `title`) VALUES (1, 'A')
          ON DUPLICATE KEY UPDATE `title` = 'A';
        '''),
        throwsA(isA<SeedException>()),
      );
    });

    test('the seed only reaches the course tables', () async {
      final start = DateTime(2026, 11, 16, 9);
      await db.saveSession(session(start));
      await seed();
      await db.joinWithCode('eip001');
      await expectLater(
        seed('DELETE FROM focus_sessions; DELETE FROM course_membership;'),
        throwsA(isA<SeedException>()),
        reason: 'those tables are not in the throwaway database',
      );
      await seed('DELETE FROM course;');
      expect(await db.sessions(), hasLength(1));
      expect(await db.pendingJoins(), hasLength(1));
    });

    test('a code of another role changes the role', () async {
      await seed();
      await db.joinWithCode('kurs001');
      final r = await db.joinWithCode('tutor001');
      expect(r.outcome, JoinOutcome.roleUpdated);
      expect((await db.courses()).single.role, CourseRole.tutor);
      expect(
        (await db.joinWithCode('tutor001')).outcome,
        JoinOutcome.alreadyMember,
      );
    });

    test('demo course without courses, left when joining one', () async {
      await seed();
      await db.ensureDemoMembership();
      expect((await db.courses()).single.id, 900);

      await db.joinWithCode('eip001');
      expect((await db.courses()).map((c) => c.id), [2]);
      await db.ensureDemoMembership();
      expect((await db.courses()).map((c) => c.id), [2]);
    });

    test('inactive and expired codes', () async {
      await seed('''
        INSERT INTO `course` (`id`, `owner_id`, `title`, `description`) VALUES
        (7, 1, 'Alt', '');
        INSERT INTO `course_activation_code`
          (`id`, `course_id`, `code`, `role`, `is_active`, `expires_at`) VALUES
        (1, 7, 'aus', 'student', 0, NULL),
        (2, 7, 'alt', 'student', 1, '2026-01-01 00:00:00');
      ''');
      expect((await db.joinWithCode('aus')).outcome, JoinOutcome.inactive);
      expect(
        (await db.joinWithCode('alt', now: DateTime(2026, 11, 19))).outcome,
        JoinOutcome.expired,
      );
      expect(await db.courses(), isEmpty);
    });

    test('web app data replaces memberships and wins over the seed', () async {
      await seed();
      await db.joinWithCode('algo001');
      await db.replaceServerData(
        courses: [
          {
            'id': 2,
            'owner_id': 1,
            'title': 'EiP (Server)',
            'description': '',
            'allow_inline_replies': true,
            'role': 'student',
            'joined_at': '2026-10-01T08:00:00.000Z',
          },
        ],
      );

      final courses = await db.courses();
      expect(courses.single.title, 'EiP (Server)');
      expect(await db.pendingJoins(), isEmpty);

      // Gone from the web app: the seed's version is back for joining.
      await db.replaceServerData(courses: []);
      expect(await db.courses(), isEmpty);
      await db.joinWithCode('eip001');
      expect((await db.courses()).single.title, 'EiP');
    });

    test('sessions keep their optional course', () async {
      final a = DateTime(2026, 11, 16, 9);
      final none = DateTime(2026, 11, 16, 13);
      await db.saveSession(session(a).inCourse(1));
      await db.saveSession(session(none));

      expect((await db.sessions()).map((s) => s.courseId), [null, 1]);
    });

    test('saving without a course keeps the stored course', () async {
      final start = DateTime(2026, 11, 16, 9);
      await db.saveSession(session(start).inCourse(1));
      await db.saveSession(session(start, minutes: 40));

      final stored = (await db.sessions()).single;
      expect(stored.courseId, 1);
      expect(stored.duration, const Duration(minutes: 40));
    });
  });
}
