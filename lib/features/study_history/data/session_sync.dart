// Sync of the timer sessions with the web app, started by the sync button in
// the history. A sync first fetches the courses and sheets, then downloads,
// then uploads:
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
// to /api/study_log/save, under the sheet whose week contains it: a sheet of
// the session's course, or for a session without a course one of the
// selected course (else of any course). The web app answers with the id of
// its study_log row, which marks the session as uploaded. Its
// client_session_id makes uploading it again harmless: the web app then
// updates the session it already has instead of creating it twice.
//
// Not uploaded:
//  * sessions that no sheet's week contains: study_log needs a sheet, so they
//    stay on the device (counted in UploadResult.withoutSheet);
//  * sessions shorter than a second: the web app refuses a duration of 0;
//  * deleted sessions.

import 'package:flutter/foundation.dart';
import 'package:paola_mobile/core/data/local_database.dart';
import 'package:paola_mobile/core/l10n/app_language.dart';
import 'package:paola_mobile/core/network/api_exception.dart';
import 'package:paola_mobile/core/network/paola_api.dart';
import 'package:paola_mobile/features/courses/data/course_repository.dart';
import 'package:paola_mobile/features/study_history/models/exercise_sheet.dart';
import 'package:paola_mobile/features/study_history/models/study_log.dart';
import 'package:paola_mobile/features/timer/models/focus_session.dart';

/// [withoutSheet]: sessions that stay on the device because no sheet's week
/// contains them. [refused]: sessions the web app turned down.
typedef UploadResult = ({int uploaded, int withoutSheet, int refused});

/// [downloaded]: sessions of the web app added on this device; the others as
/// in [UploadResult].
typedef SyncResult = ({
  int downloaded,
  int uploaded,
  int withoutSheet,
  int refused,
});

class SessionSync {
  SessionSync._();
  static final SessionSync instance = SessionSync._();

  Future<SyncResult>? _running;

  /// Fetches the courses and sheets, then downloads and uploads the
  /// sessions. Throws an [ApiException] without a web app connection, and
  /// whatever the requests throw if the web app can't be reached. Calls
  /// while a sync runs share it.
  Future<SyncResult> sync() =>
      _running ??= _sync().whenComplete(() => _running = null);

  Future<SyncResult> _sync() async {
    final api = PaolaApi.instance;
    final courses = CourseRepository.instance;
    if (!api.loggedIn) {
      throw ApiException(message: AppLanguage.t.syncNotConnected);
    }
    // Fresh sheets for the assignment. This also sends pending course joins
    // and logs out a session whose user no longer exists.
    await courses.refresh();
    if (!api.loggedIn) {
      throw ApiException(message: AppLanguage.t.webAppSessionExpired);
    }
    final db = LocalDatabase.instance;
    // Download first: it links sessions whose upload went through without
    // the id arriving, so they aren't uploaded again.
    final downloaded = await download(api, db);
    final up = await upload(
      api,
      db,
      preferredCourseId: courses.selectedCourseId.value,
    );
    return (
      downloaded: downloaded,
      uploaded: up.uploaded,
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

  /// The upload itself, without fetching the courses first.
  @visibleForTesting
  static Future<UploadResult> upload(
    StudyLogRemote remote,
    LocalDatabase db, {
    int? preferredCourseId,
  }) async {
    final sheets = await db.serverSheets();
    var uploaded = 0;
    var withoutSheet = 0;
    var refused = 0;
    for (final session in await db.unsyncedSessions()) {
      if (session.duration.inSeconds < 1) continue;
      final sheet = sheetFor(
        session,
        sheets,
        preferredCourseId: preferredCourseId,
      );
      if (sheet == null) {
        withoutSheet++;
        continue;
      }
      try {
        final id = await remote.saveStudyLog(
          StudyLog.fromSession(session, sheetId: sheet.id),
        );
        await db.markSaved(session.clientSessionId!, id);
        uploaded++;
      } on ApiException catch (e) {
        // The web app turned down this session (invalid, or no access to the
        // sheet any more); the others still go. Any other failure, like no
        // connection, would hit them all, so it ends the sync.
        if (e.statusCode != 400 && e.statusCode != 403) rethrow;
        refused++;
      }
    }
    return (uploaded: uploaded, withoutSheet: withoutSheet, refused: refused);
  }

  /// The sheet whose week contains [session]: one of the session's course,
  /// or for a session without a course preferably one of
  /// [preferredCourseId].
  @visibleForTesting
  static ExerciseSheet? sheetFor(
    FocusSession session,
    List<ExerciseSheet> sheets, {
    int? preferredCourseId,
  }) {
    final matching = sheets.where((s) => s.contains(session));
    if (session.courseId case final id?) {
      return matching.where((s) => s.courseId == id).firstOrNull;
    }
    return matching.where((s) => s.courseId == preferredCourseId).firstOrNull ??
        matching.firstOrNull;
  }
}
