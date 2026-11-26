import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:paola_mobile/core/data/local_database.dart';
import 'package:paola_mobile/core/network/api_exception.dart';
import 'package:paola_mobile/features/study_history/data/session_sync.dart';
import 'package:paola_mobile/features/study_history/models/exercise_sheet.dart';
import 'package:paola_mobile/features/study_history/models/study_log.dart';
import 'package:paola_mobile/features/timer/models/focus_session.dart';
import 'package:paola_mobile/features/timer/models/timer_mode.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

FocusSession session(
  DateTime start, {
  int? courseId,
  Duration length = const Duration(minutes: 25),
}) => FocusSession(
  start: start,
  mode: TimerMode.stopwatch,
  courseId: courseId,
  periods: [FocusPeriod(start: start, end: start.add(length), pickedUp: false)],
);

/// study_log of the web app in memory, keyed by client session id like the
/// unique key there: saving the same session again updates it.
class FakeRemote implements StudyLogRemote {
  final saved = <String, ({int id, StudyLog log})>{};
  var saves = 0;

  /// Client session ids the web app turns down with this status.
  final refuse = <String, int>{};

  /// Thrown on every save, e.g. to simulate no connection.
  Object? failure;

  @override
  Future<int> saveStudyLog(StudyLog log) async {
    if (failure case final f?) throw f;
    final status = refuse[log.clientSessionId];
    if (status != null) {
      throw ApiException(message: 'refused', statusCode: status);
    }
    saves++;
    final id = saved[log.clientSessionId]?.id ?? 100 + saved.length;
    saved[log.clientSessionId!] = (id: id, log: log);
    return id;
  }

  @override
  Future<List<StudyLog>> studyLogs() async => [
    for (final s in saved.values) s.log,
  ];
}

void main() {
  final db = LocalDatabase.instance;
  // Course 2 with sheet 3 and course 5 with sheet 7, both for the week of
  // 23-29 November; sheet 9 of course 2 has no dates.
  final inWeek = DateTime(2026, 11, 25, 10);
  final afterWeek = DateTime(2026, 12, 2, 10);

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    await db.init(path: inMemoryDatabasePath);
    await db.replaceServerData(
      courses: [
        {'id': 2, 'title': 'EiP', 'role': 'student'},
        {'id': 5, 'title': 'Algo', 'role': 'student'},
      ],
      sheets: [
        {
          'id': 3,
          'title': 'Blatt 3',
          'course_id': 2,
          'valid_from': '2026-11-23',
          'valid_until': '2026-11-29',
        },
        {
          'id': 7,
          'title': 'Blatt 1',
          'course_id': 5,
          'valid_from': '2026-11-23',
          'valid_until': '2026-11-29',
        },
        {'id': 9, 'title': 'Ohne Datum', 'course_id': 2},
      ],
      exercises: [],
    );
  });
  tearDown(() => db.close());

  group('upload', () {
    test('uploads a session under its sheet and only once', () async {
      final remote = FakeRemote();
      await db.saveSession(session(inWeek, courseId: 2));

      final first = await SessionSync.upload(remote, db);
      expect(first, (uploaded: 1, withoutSheet: 0, refused: 0));
      expect(remote.saved.values.single.log.sheetId, 3);
      expect(await db.unsyncedSessions(), isEmpty);

      final second = await SessionSync.upload(remote, db);
      expect(second, (uploaded: 0, withoutSheet: 0, refused: 0));
      expect(remote.saves, 1);
    });

    test('keeps sessions outside every sheet week on the device', () async {
      final remote = FakeRemote();
      await db.saveSession(session(afterWeek, courseId: 2));

      final r = await SessionSync.upload(remote, db);
      expect(r, (uploaded: 0, withoutSheet: 1, refused: 0));
      expect(remote.saved, isEmpty);
      expect(await db.unsyncedSessions(), hasLength(1));
    });

    test('skips sessions shorter than a second and deleted ones', () async {
      final remote = FakeRemote();
      await db.saveSession(
        session(inWeek, courseId: 2, length: const Duration(milliseconds: 900)),
      );
      final deleted = session(inWeek.add(const Duration(hours: 1)));
      await db.saveSession(deleted);
      await db.deleteSession(deleted);

      final r = await SessionSync.upload(remote, db);
      expect(r, (uploaded: 0, withoutSheet: 0, refused: 0));
      expect(remote.saved, isEmpty);
    });

    test('a refused session doesn\'t stop the others', () async {
      final remote = FakeRemote();
      await db.saveSession(session(inWeek, courseId: 2));
      await db.saveSession(session(inWeek.add(const Duration(hours: 1))));
      final refusedId = (await db.unsyncedSessions()).first.clientSessionId!;
      remote.refuse[refusedId] = 400;

      final r = await SessionSync.upload(remote, db);
      expect(r, (uploaded: 1, withoutSheet: 0, refused: 1));
      expect((await db.unsyncedSessions()).single.clientSessionId, refusedId);
    });

    test('without a connection the sync ends and nothing is marked', () async {
      final remote = FakeRemote()
        ..failure = const SocketException('no route to host');
      await db.saveSession(session(inWeek, courseId: 2));

      await expectLater(
        SessionSync.upload(remote, db),
        throwsA(isA<SocketException>()),
      );
      expect(await db.unsyncedSessions(), hasLength(1));
    });

    test('an uploaded session that is saved again keeps its id', () async {
      final remote = FakeRemote();
      final s = session(inWeek, courseId: 2);
      await db.saveSession(s);
      await SessionSync.upload(remote, db);
      final id = (await db.sessions()).single.clientSessionId;

      // e.g. the reflection added later: still the same session.
      await db.saveSession(s.withReflection(null));
      expect((await db.sessions()).single.clientSessionId, id);
    });
  });

  group('sheetFor', () {
    final sheets = [
      ExerciseSheet(
        id: 3,
        title: 'Blatt 3',
        courseId: 2,
        validFrom: DateTime(2026, 11, 23),
        validUntil: DateTime(2026, 11, 29),
      ),
      ExerciseSheet(
        id: 7,
        title: 'Blatt 1',
        courseId: 5,
        validFrom: DateTime(2026, 11, 23),
        validUntil: DateTime(2026, 11, 29),
      ),
      const ExerciseSheet(id: 9, title: 'Ohne Datum', courseId: 2),
    ];

    test('takes a sheet of the session\'s course', () {
      final s = session(inWeek, courseId: 5);
      expect(SessionSync.sheetFor(s, sheets, preferredCourseId: 2)!.id, 7);
    });

    test('without a course prefers the selected course, else any', () {
      final s = session(inWeek);
      expect(SessionSync.sheetFor(s, sheets, preferredCourseId: 5)!.id, 7);
      expect(SessionSync.sheetFor(s, sheets, preferredCourseId: 99)!.id, 3);
    });

    test('none outside every week; undated sheets take none', () {
      expect(
        SessionSync.sheetFor(session(afterWeek, courseId: 2), sheets),
        isNull,
      );
    });

    test('none from another course for a session with a course', () {
      final onlyOtherCourse = [sheets[1]];
      final s = session(inWeek, courseId: 2);
      expect(SessionSync.sheetFor(s, onlyOtherCourse), isNull);
    });
  });
}
