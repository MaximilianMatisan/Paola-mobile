// Sync of the timer sessions with the web app, started by the sync button in
// the history. So far it only uploads:
//
// Every session recorded here that the web app doesn't have yet goes to
// /api/study_log/save, under the sheet whose week contains it: a sheet of the
// session's course, or for a session without a course one of the selected
// course (else of any course). The web app answers with the id of its
// study_log row, which marks the session as uploaded. Its client_session_id
// makes uploading it again harmless: the web app then updates the session it
// already has instead of creating it twice.
//
// Not uploaded:
//  * sessions that no sheet's week contains: study_log needs a sheet, so they
//    stay on the device (counted in SyncResult.withoutSheet);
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
typedef SyncResult = ({int uploaded, int withoutSheet, int refused});

class SessionSync {
  SessionSync._();
  static final SessionSync instance = SessionSync._();

  Future<SyncResult>? _running;

  /// Fetches the courses and sheets, then uploads the sessions. Throws an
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
    // Fresh sheets for the assignment. This also sends pending course joins
    // and logs out a session whose user no longer exists.
    await courses.refresh();
    if (!api.loggedIn) {
      throw ApiException(message: AppLanguage.t.webAppSessionExpired);
    }
    return upload(
      api,
      LocalDatabase.instance,
      preferredCourseId: courses.selectedCourseId.value,
    );
  }

  /// The upload itself, without fetching the courses first.
  @visibleForTesting
  static Future<SyncResult> upload(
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
