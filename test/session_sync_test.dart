import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:paola_mobile/core/data/local_database.dart';
import 'package:paola_mobile/core/network/api_exception.dart';
import 'package:paola_mobile/features/study_history/data/session_sync.dart';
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

/// study_log of the web app in memory. Like save.ts it stores a session
/// under the sheet of its course that is active on its local_date, or under
/// no sheet, keyed by client session id: saving the same session again
/// updates it.
class FakeRemote implements StudyLogRemote {
  /// Dated sheets per course as (id, valid_from, valid_until): course 2 has
  /// sheet 3 and course 5 sheet 7, both for the week of 23-29 November.
  final sheets = <int, List<(int, String, String)>>{
    2: [(3, '2026-11-23', '2026-11-29')],
    5: [(7, '2026-11-23', '2026-11-29')],
  };

  /// Courses the user is in on the web.
  final memberOf = {2, 5};

  /// Bodies of the saved sessions with their id and sheet.
  final saved = <String, Map<String, dynamic>>{};
  var saves = 0;

  /// Sessions of the web timer.
  final web = <StudyLog>[];

  /// Client session ids the web app turns down with this status.
  final refuse = <String, int>{};

  /// Thrown on every save and delete, e.g. to simulate no connection.
  Object? failure;

  /// The ids of each delete request.
  final deleteRequests = <List<int>>[];

  @override
  Future<int> saveStudyLog(StudyLog log) async {
    if (failure case final f?) throw f;
    final body = log.toSaveJson();
    if (refuse[log.clientSessionId] case final status?) {
      throw ApiException(message: 'refused', statusCode: status);
    }
    final courseId = body['course_id'] as int?;
    int? sheetId;
    if (courseId != null) {
      if (!memberOf.contains(courseId)) {
        throw const ApiException(message: 'not a member', statusCode: 403);
      }
      final day = body['local_date'] as String;
      sheetId = sheets[courseId]
          ?.where((s) => s.$2.compareTo(day) <= 0 && s.$3.compareTo(day) >= 0)
          .lastOrNull
          ?.$1;
    }
    saves++;
    final id = saved[log.clientSessionId]?['id'] as int? ?? 100 + saved.length;
    saved[log.clientSessionId!] = {...body, 'id': id, 'sheet_id': sheetId};
    return id;
  }

  /// Like delete.ts: deletes the sessions it has and skips the other ids.
  @override
  Future<int> deleteStudyLogs(List<int> ids) async {
    if (failure case final f?) throw f;
    deleteRequests.add(ids);
    final before = saved.length + web.length;
    saved.removeWhere((_, s) => ids.contains(s['id']));
    web.removeWhere((log) => ids.contains(log.id));
    return before - saved.length - web.length;
  }

  /// The saved sessions come back like from the web app: start and end in
  /// whole seconds (study_log stores no fractions).
  @override
  Future<List<StudyLog>> studyLogs() async => [
    ...web,
    for (final s in saved.values)
      StudyLog.fromJson({
        ...s,
        'start': (s['start'] as int) ~/ 1000 * 1000,
        'end': (s['end'] as int) ~/ 1000 * 1000,
      }),
  ];
}

UploadResult counts({int uploaded = 0, int refused = 0}) =>
    (uploaded: uploaded, refused: refused);

void main() {
  final db = LocalDatabase.instance;
  final inWeek = DateTime(2026, 11, 25, 10);
  final afterWeek = DateTime(2026, 12, 2, 10);

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() => db.init(path: inMemoryDatabasePath));
  tearDown(() => db.close());

  group('upload', () {
    test('uploads a session with its course and day, only once', () async {
      final remote = FakeRemote();
      await db.saveSession(session(inWeek, courseId: 2));

      expect(await SessionSync.upload(remote, db), counts(uploaded: 1));
      final body = remote.saved.values.single;
      expect(body['course_id'], 2);
      expect(body['local_date'], '2026-11-25');
      expect(body['sheet_id'], 3);
      expect(await db.unsyncedSessions(), isEmpty);

      expect(await SessionSync.upload(remote, db), counts());
      expect(remote.saves, 1);
    });

    test('a session on a day without an active sheet goes up without a '
        'sheet', () async {
      final remote = FakeRemote();
      await db.saveSession(session(afterWeek, courseId: 2));

      expect(await SessionSync.upload(remote, db), counts(uploaded: 1));
      final body = remote.saved.values.single;
      expect(body['course_id'], 2);
      expect(body['local_date'], '2026-12-02');
      expect(body['sheet_id'], isNull);
      expect(await db.unsyncedSessions(), isEmpty);
    });

    test('a session without a course goes up without course and sheet, and '
        'keeps having none here', () async {
      final remote = FakeRemote();
      await db.saveSession(session(inWeek));

      expect(await SessionSync.upload(remote, db), counts(uploaded: 1));
      final body = remote.saved.values.single;
      expect(body['course_id'], isNull);
      expect(body['sheet_id'], isNull);
      expect(await db.unsyncedSessions(), isEmpty);
      expect((await db.sessions()).single.courseId, isNull);
    });

    test('skips sessions shorter than a second and deleted ones', () async {
      final remote = FakeRemote();
      await db.saveSession(
        session(inWeek, courseId: 2, length: const Duration(milliseconds: 900)),
      );
      final deleted = session(
        inWeek.add(const Duration(hours: 1)),
        courseId: 2,
      );
      await db.saveSession(deleted);
      await db.deleteSession(deleted);

      expect(await SessionSync.upload(remote, db), counts());
      expect(remote.saved, isEmpty);
    });

    test('turned-down sessions don\'t stop the others', () async {
      final remote = FakeRemote();
      await db.saveSession(session(inWeek, courseId: 2));
      // Course 9 isn't one of the user's on the web: 403.
      await db.saveSession(
        session(inWeek.add(const Duration(hours: 1)), courseId: 9),
      );
      await db.saveSession(
        session(inWeek.add(const Duration(hours: 2)), courseId: 2),
      );
      final invalid = (await db.unsyncedSessions()).first.clientSessionId!;
      remote.refuse[invalid] = 400;

      expect(
        await SessionSync.upload(remote, db),
        counts(uploaded: 1, refused: 2),
      );
      expect(await db.unsyncedSessions(), hasLength(2));
    });

    test('another error of the web app ends the sync', () async {
      final remote = FakeRemote();
      await db.saveSession(session(inWeek, courseId: 2));
      final id = (await db.unsyncedSessions()).single.clientSessionId!;
      remote.refuse[id] = 500;

      await expectLater(
        SessionSync.upload(remote, db),
        throwsA(isA<ApiException>()),
      );
      expect(await db.unsyncedSessions(), hasLength(1));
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

  group('delete', () {
    /// Saves a session in course 2 at [start] and uploads it.
    Future<FocusSession> uploaded(FakeRemote remote, DateTime start) async {
      await db.saveSession(session(start, courseId: 2));
      await SessionSync.upload(remote, db);
      return (await db.sessions()).firstWhere((s) => s.start == start);
    }

    test('a session deleted here is deleted on the web app, then removed '
        'here', () async {
      final remote = FakeRemote();
      final s = await uploaded(remote, inWeek);
      final serverId = remote.saved.values.single['id'] as int;
      await db.deleteSession(s);
      expect(await db.deletedServerIds(), [serverId]);

      expect(await SessionSync.deleteOnServer(remote, db), 1);
      expect(remote.deleteRequests, [
        [serverId],
      ]);
      expect(remote.saved, isEmpty);
      expect(await db.deletedServerIds(), isEmpty);

      // Nothing left to delete, and nothing comes back.
      expect(await SessionSync.deleteOnServer(remote, db), 0);
      expect(remote.deleteRequests, hasLength(1));
      expect(await SessionSync.download(remote, db), 0);
      expect(await db.sessions(), isEmpty);
    });

    test(
      'a session of the web timer deleted here is deleted there too',
      () async {
        final remote = FakeRemote()..web.add(webLog(50, inWeek));
        await SessionSync.download(remote, db);
        await db.deleteSession((await db.sessions()).single);

        expect(await SessionSync.deleteOnServer(remote, db), 1);
        expect(remote.web, isEmpty);
        expect(await db.deletedServerIds(), isEmpty);
      },
    );

    test('a session the web app never had sends nothing', () async {
      final remote = FakeRemote();
      final s = session(inWeek, courseId: 2);
      await db.saveSession(s);
      await db.deleteSession(s);

      expect(await SessionSync.deleteOnServer(remote, db), 0);
      expect(remote.deleteRequests, isEmpty);
    });

    test('only deleted sessions are deleted', () async {
      final remote = FakeRemote();
      final gone = await uploaded(remote, inWeek);
      await uploaded(remote, inWeek.add(const Duration(hours: 1)));
      await db.deleteSession(gone);

      expect(await SessionSync.deleteOnServer(remote, db), 1);
      expect(remote.saved, hasLength(1));
      expect(await db.sessions(), hasLength(1));
    });

    test(
      'one the web app no longer has is removed here all the same',
      () async {
        final remote = FakeRemote();
        final s = await uploaded(remote, inWeek);
        remote.saved.clear();
        await db.deleteSession(s);

        expect(await SessionSync.deleteOnServer(remote, db), 0);
        expect(await db.deletedServerIds(), isEmpty);
      },
    );

    test(
      'without a connection deleted sessions stay marked and hidden',
      () async {
        final remote = FakeRemote();
        final s = await uploaded(remote, inWeek);
        await db.deleteSession(s);
        remote.failure = const SocketException('no route to host');

        await expectLater(
          SessionSync.deleteOnServer(remote, db),
          throwsA(isA<SocketException>()),
        );
        expect(await db.deletedServerIds(), hasLength(1));
        // The download still knows it and doesn't bring it back.
        expect(await SessionSync.download(remote, db), 0);
        expect(await db.sessions(), isEmpty);

        remote.failure = null;
        expect(await SessionSync.deleteOnServer(remote, db), 1);
        expect(await db.deletedServerIds(), isEmpty);
      },
    );

    test('many deleted sessions go in requests of 500', () async {
      final remote = FakeRemote();
      for (var i = 0; i < 1001; i++) {
        await db.saveSession(
          session(inWeek.add(Duration(minutes: i)), courseId: 2),
        );
      }
      await SessionSync.upload(remote, db);
      for (final s in await db.sessions()) {
        await db.deleteSession(s);
      }

      expect(await SessionSync.deleteOnServer(remote, db), 1001);
      expect([for (final r in remote.deleteRequests) r.length], [500, 500, 1]);
      expect(remote.saved, isEmpty);
      expect(await db.deletedServerIds(), isEmpty);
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
        courseId: 2,
        periods: [
          FocusPeriod(start: at(0), end: at(20), pickedUp: false),
          FocusPeriod(start: at(20), end: at(22), pickedUp: true),
          // pause from 22 to 30
          FocusPeriod(start: at(30), end: at(40), pickedUp: false),
        ],
      );
      await remote.saveStudyLog(StudyLog.fromSession(other));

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
      expect(await SessionSync.upload(remote, db), counts());
      expect(remote.saves, 1);
    });

    test('adds a session of another device without a course', () async {
      final remote = FakeRemote();
      await remote.saveStudyLog(
        StudyLog.fromSession(
          FocusSession(
            start: afterWeek,
            mode: TimerMode.stopwatch,
            clientSessionId: 'other-device',
            periods: [
              FocusPeriod(
                start: afterWeek,
                end: afterWeek.add(const Duration(minutes: 30)),
                pickedUp: false,
              ),
            ],
          ),
        ),
      );

      expect(await SessionSync.download(remote, db), 1);
      final s = (await db.sessions()).single;
      expect(s.clientSessionId, 'other-device');
      expect(s.courseId, isNull);
      expect(await db.unsyncedSessions(), isEmpty);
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
      await remote.saveStudyLog(StudyLog.fromSession(local));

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
}
