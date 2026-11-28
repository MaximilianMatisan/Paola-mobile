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

/// A session of the web timer as /api/study_log/mine returns it: no client
/// session id, no interruptions, only whether it was a pomodoro.
StudyLog webLog(
  int id,
  DateTime start, {
  Duration duration = const Duration(minutes: 30),
}) => StudyLog.fromJson({
  'id': id,
  'client_session_id': null,
  'sheet_id': 3,
  'course_id': 2,
  'start': start.millisecondsSinceEpoch,
  'end': start
      .add(duration + const Duration(minutes: 5))
      .millisecondsSinceEpoch,
  'duration': duration.inSeconds,
  'timer_mode': null,
  'is_pomodoro': true,
  'had_aha_moment': false,
  'interruptions': [],
  'reflection': [],
});

/// study_log of the web app in memory, keyed by client session id like the
/// unique key there: saving the same session again updates it.
class FakeRemote implements StudyLogRemote {
  final saved = <String, ({int id, StudyLog log})>{};
  var saves = 0;

  /// Sessions of the web timer.
  final web = <StudyLog>[];

  /// Client session ids the web app turns down with this status.
  final refuse = <String, int>{};

  /// Thrown on every save, e.g. to simulate no connection.
  Object? failure;

  static const _courseOfSheet = {3: 2, 7: 5, 9: 2};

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

  /// The saved sessions come back like from the web app: start and end in
  /// whole seconds (study_log stores no fractions), with id and course.
  @override
  Future<List<StudyLog>> studyLogs() async => [
    ...web,
    for (final s in saved.values)
      StudyLog.fromJson({
        ...s.log.toSaveJson(),
        'id': s.id,
        'course_id': _courseOfSheet[s.log.sheetId],
        'start': s.log.start.millisecondsSinceEpoch ~/ 1000 * 1000,
        'end': s.log.end.millisecondsSinceEpoch ~/ 1000 * 1000,
      }),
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

  group('download', () {
    test('adds the web timer\'s sessions once, with their course', () async {
      final remote = FakeRemote()..web.add(webLog(50, inWeek));

      expect(await SessionSync.download(remote, db), 1);
      final s = (await db.sessions()).single;
      expect(s.start, inWeek);
      expect(s.duration, const Duration(minutes: 30));
      expect(s.mode, TimerMode.pomodoro);
      expect(s.courseId, 2);
      expect(s.clientSessionId, isNull);
      expect(await db.unsyncedSessions(), isEmpty);

      expect(await SessionSync.download(remote, db), 0);
      expect(await db.sessions(), hasLength(1));
    });

    test('adds a session of another device with its periods', () async {
      final remote = FakeRemote();
      DateTime at(int minute) => inWeek.add(Duration(minutes: minute));
      final other = FocusSession(
        start: at(0),
        mode: TimerMode.flowtime,
        clientSessionId: 'other-device',
        periods: [
          FocusPeriod(start: at(0), end: at(20), pickedUp: false),
          FocusPeriod(start: at(20), end: at(22), pickedUp: true),
          // pause from 22 to 30
          FocusPeriod(start: at(30), end: at(40), pickedUp: false),
        ],
      );
      await remote.saveStudyLog(StudyLog.fromSession(other, sheetId: 3));

      expect(await SessionSync.download(remote, db), 1);
      final s = (await db.sessions()).single;
      expect(s.clientSessionId, 'other-device');
      expect(s.mode, TimerMode.flowtime);
      expect(s.courseId, 2);
      expect(
        [for (final p in s.periods) (p.start, p.end, p.pickedUp)],
        [
          (at(0), at(20), false),
          (at(20), at(22), true),
          (at(30), at(40), false),
        ],
      );

      // The web app has it already: not uploaded back.
      expect(await SessionSync.upload(remote, db), (
        uploaded: 0,
        withoutSheet: 0,
        refused: 0,
      ));
      expect(remote.saves, 1);
    });

    test('an uploaded session isn\'t added a second time', () async {
      final remote = FakeRemote();
      await db.saveSession(session(inWeek, courseId: 2));
      await SessionSync.upload(remote, db);

      expect(await SessionSync.download(remote, db), 0);
      expect(await db.sessions(), hasLength(1));
    });

    test('links a session whose upload went through without the id', () async {
      final remote = FakeRemote();
      // Not on a whole second: the web app's copy starts earlier.
      await db.saveSession(
        session(inWeek.add(const Duration(milliseconds: 623)), courseId: 2),
      );
      final local = (await db.unsyncedSessions()).single;
      await remote.saveStudyLog(StudyLog.fromSession(local, sheetId: 3));

      expect(await SessionSync.download(remote, db), 0);
      expect(await db.sessions(), hasLength(1));
      expect(await db.unsyncedSessions(), isEmpty);
      expect((await SessionSync.upload(remote, db)).uploaded, 0);
      expect(remote.saves, 1);
    });

    test('a session deleted here doesn\'t come back', () async {
      final remote = FakeRemote();
      final s = session(inWeek, courseId: 2);
      await db.saveSession(s);
      await SessionSync.upload(remote, db);
      await db.deleteSession(s);

      expect(await SessionSync.download(remote, db), 0);
      expect(await db.sessions(), isEmpty);
    });

    test('a session starting in the same millisecond as one here is added '
        'a millisecond later', () async {
      final remote = FakeRemote()..web.add(webLog(50, inWeek));
      await db.saveSession(session(inWeek, courseId: 2));

      expect(await SessionSync.download(remote, db), 1);
      expect(
        [for (final s in await db.sessions()) s.start],
        [inWeek.add(const Duration(milliseconds: 1)), inWeek],
      );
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
