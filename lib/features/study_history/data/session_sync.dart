// Sync of the timer sessions with the web app, started by the sync button in
// the history. A sync first fetches the courses, then downloads, then
// uploads:
//
// Download: /api/study_log/mine returns all sessions the web app has. Those
// not on this device yet are added: sessions of the web timer, of other
// devices, or of this one before it was reinstalled. Their interruptions
// become periods again (StudyLog.toSession). A session recorded here is
// recognised by its client_session_id, one of the web timer by the id of its
// study_log row. Sessions already here stay as they are; changes and deletes
// made on the web app don't reach the device yet.
//
// Upload: every session recorded here that the web app doesn't have yet goes
// to /api/study_log/save with its course and the day it started here. The
// web app stores it under the sheet of that course that is active on that
// day and answers with the id of its study_log row, which marks the session
// as uploaded. Its client_session_id makes uploading it again harmless: the
// web app then updates the session it already has instead of creating it
// twice.
//
// A session without a course goes under the user's course if there is
// exactly one (the demo course doesn't count); it then keeps that course
// here too. Otherwise it can't be placed and stays on the device.
//
// Not uploaded (tried again on the next sync):
//  * sessions without a course while the user doesn't have exactly one
//    (UploadResult.withoutCourse);
//  * sessions on a day no sheet of their course is active (the web app
//    answers 422; UploadResult.withoutSheet): study_log needs a sheet;
//  * sessions the web app turns down (400, or 403 if the user isn't in the
//    course on the web; UploadResult.refused).
// Never uploaded: sessions shorter than a second (the web app refuses a
// duration of 0) and deleted sessions.

import 'package:flutter/foundation.dart';
import 'package:paola_mobile/core/data/local_database.dart';
import 'package:paola_mobile/core/l10n/app_language.dart';
import 'package:paola_mobile/core/network/api_exception.dart';
import 'package:paola_mobile/core/network/paola_api.dart';
import 'package:paola_mobile/features/courses/data/course_repository.dart';
import 'package:paola_mobile/features/study_history/models/study_log.dart';

/// Sessions that stay on the device: [withoutCourse] have no course to go
/// under, [withoutSheet] fall on a day no sheet of their course is active,
/// [refused] were turned down by the web app.
typedef UploadResult = ({
  int uploaded,
  int withoutCourse,
  int withoutSheet,
  int refused,
});

/// [downloaded]: sessions of the web app added on this device; the others as
/// in [UploadResult].
typedef SyncResult = ({
  int downloaded,
  int uploaded,
  int withoutCourse,
  int withoutSheet,
  int refused,
});

class SessionSync {
  SessionSync._();
  static final SessionSync instance = SessionSync._();

  Future<SyncResult>? _running;

  /// Fetches the courses, then downloads and uploads the sessions. Throws an
  /// [ApiException] without a web app connection, and whatever the requests
  /// throw if the web app can't be reached. Calls while a sync runs share it.
  Future<SyncResult> sync() =>
      _running ??= _sync().whenComplete(() => _running = null);

  Future<SyncResult> _sync() async {
    final api = PaolaApi.instance;
    final courses = CourseRepository.instance;
    if (!api.loggedIn) {
      throw ApiException(message: AppLanguage.t.syncNotConnected);
    }
    // The user's courses as the web app has them, for sessions without a
    // course. This also sends pending course joins, so sessions in a course
    // joined here are accepted, and logs out a session whose user no longer
    // exists.
    await courses.refresh();
    if (!api.loggedIn) {
      throw ApiException(message: AppLanguage.t.webAppSessionExpired);
    }
    final db = LocalDatabase.instance;
    // Download first: it links sessions whose upload went through without
    // the id arriving, so they aren't uploaded again.
    final downloaded = await download(api, db);
    final assignable = courses.assignable;
    final up = await upload(
      api,
      db,
      onlyCourseId: assignable.length == 1 ? assignable.single.id : null,
    );
    return (
      downloaded: downloaded,
      uploaded: up.uploaded,
      withoutCourse: up.withoutCourse,
      withoutSheet: up.withoutSheet,
      refused: up.refused,
    );
  }

  /// The download itself; returns how many sessions were added.
  @visibleForTesting
  static Future<int> download(StudyLogRemote remote, LocalDatabase db) async {
    final logs = await remote.studyLogs();
    return db.addServerSessions([
      for (final log in logs) (serverId: log.id!, session: log.toSession()),
    ]);
  }

  /// The upload itself, without fetching the courses first. [onlyCourseId]:
  /// the user's course if they have exactly one, for sessions without a
  /// course.
  @visibleForTesting
  static Future<UploadResult> upload(
    StudyLogRemote remote,
    LocalDatabase db, {
    int? onlyCourseId,
  }) async {
    var uploaded = 0;
    var withoutCourse = 0;
    var withoutSheet = 0;
    var refused = 0;
    for (final session in await db.unsyncedSessions()) {
      if (session.duration.inSeconds < 1) continue;
      final courseId = session.courseId ?? onlyCourseId;
      if (courseId == null) {
        withoutCourse++;
        continue;
      }
      try {
        final id = await remote.saveStudyLog(
          StudyLog.fromSession(session, courseId: courseId),
        );
        await db.markSaved(session.clientSessionId!, id, courseId: courseId);
        uploaded++;
      } on ApiException catch (e) {
        // The web app can't take this session; the others still go. Any
        // other failure, like no connection, would hit them all, so it ends
        // the sync.
        switch (e.statusCode) {
          case 422:
            withoutSheet++;
          case 400 || 403:
            refused++;
          default:
            rethrow;
        }
      }
    }
    return (
      uploaded: uploaded,
      withoutCourse: withoutCourse,
      withoutSheet: withoutSheet,
      refused: refused,
    );
  }
}
