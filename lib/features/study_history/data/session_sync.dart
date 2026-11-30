// Sync of the timer sessions with the web app, started by the sync button in
// the history and in the background after the timer saved a session. A sync
// first fetches the courses, then downloads, deletes and uploads:
//
// Download: /api/study_log/mine returns all sessions the web app has. Those
// not on this device yet are added: sessions of the web timer, of other
// devices, or of this one before it was reinstalled. Their interruptions
// become periods again (StudyLog.toSession). A session recorded here is
// recognised by its client_session_id, one of the web timer by the id of its
// study_log row. Sessions already here stay as they are; changes and deletes
// made on the web app don't reach the device yet.
//
// Delete: a session deleted here that the web app has stays marked in the
// local database (LocalDatabase.deleteSession). The sync sends its id to
// /api/study_log/delete, which deletes it on the web app as well, also if it
// came from the web timer. Once the web app has answered, the session is
// removed here for good; ids the web app no longer has count as done.
//
// Upload: every session recorded here that the web app doesn't have yet goes
// to /api/study_log/save with its course, if it has one. The web app stores
// it without sheet and exercise and answers with the id of its study_log row,
// which marks the session as uploaded. Its client_session_id makes uploading
// it again harmless: the web app then updates the session it already has
// instead of creating it twice.
//
// Not uploaded: sessions the web app turns down (400, or 403 if the user
// isn't in the session's course on the web; UploadResult.refused) stay on
// the device and are tried again on the next sync. Sessions shorter than a
// second (the web app refuses a duration of 0) and deleted sessions are
// never uploaded.

import 'package:flutter/foundation.dart';
import 'package:paola_mobile/core/data/local_database.dart';
import 'package:paola_mobile/core/l10n/app_language.dart';
import 'package:paola_mobile/core/network/api_exception.dart';
import 'package:paola_mobile/core/network/paola_api.dart';
import 'package:paola_mobile/features/courses/data/course_repository.dart';
import 'package:paola_mobile/features/study_history/models/study_log.dart';

/// [refused]: sessions the web app turned down; they stay on the device.
typedef UploadResult = ({int uploaded, int refused});

/// [downloaded]: sessions of the web app added on this device; [deleted]:
/// sessions deleted here that the web app deleted too; the others as in
/// [UploadResult].
typedef SyncResult = ({int downloaded, int deleted, int uploaded, int refused});

class SessionSync {
  SessionSync._();
  static final SessionSync instance = SessionSync._();

  Future<SyncResult>? _running;

  /// Fetches the courses, then downloads and uploads the sessions. Throws an
  /// [ApiException] without a web app connection, and whatever the requests
  /// throw if the web app can't be reached. Calls while a sync runs share it.
  Future<SyncResult> sync() => _running ??= _start();

  final syncing = ValueNotifier(false);

  Future<SyncResult> _start() {
    syncing.value = true;
    return _sync().whenComplete(() {
      _running = null;
      syncing.value = false;
    });
  }

  Future<void> syncInBackground() async {
    if (!PaolaApi.instance.loggedIn) return;
    try {
      await _running;
      await sync();
    } catch (e) {
      debugPrint('Background sync failed: $e');
    }
  }

  Future<int> unsyncedChanges() async {
    final db = LocalDatabase.instance;
    final uploads = (await db.unsyncedSessions()).where(
      (s) => s.duration.inSeconds >= 1,
    );
    return uploads.length + (await db.deletedServerIds()).length;
  }

  Future<SyncResult> _sync() async {
    final api = PaolaApi.instance;
    final courses = CourseRepository.instance;
    if (!api.loggedIn) {
      throw ApiException(message: AppLanguage.t.syncNotConnected);
    }
    // Sends pending course joins first, so the web app accepts sessions in a
    // course joined here, and logs out a session whose user no longer
    // exists.
    await courses.refresh();
    if (!api.loggedIn) {
      throw ApiException(message: AppLanguage.t.webAppSessionExpired);
    }
    final db = LocalDatabase.instance;
    // Download first: it links sessions whose upload went through without
    // the id arriving, so they aren't uploaded again.
    final downloaded = await _download(api, db);
    final deleted = await _deleteOnServer(api, db);
    final up = await _upload(api, db);
    return (
      downloaded: downloaded,
      deleted: deleted,
      uploaded: up.uploaded,
      refused: up.refused,
    );
  }

  /// Returns how many sessions were added.
  static Future<int> _download(PaolaApi api, LocalDatabase db) async {
    final logs = await api.studyLogs();
    return db.addServerSessions([
      for (final log in logs) (serverId: log.id!, session: log.toSession()),
    ]);
  }

  /// Ids per delete request: the web app takes up to 1000,
  /// LocalDatabase.removeDeleted up to 999.
  static const _deleteBatch = 500;

  /// Returns how many sessions the web app deleted.
  static Future<int> _deleteOnServer(PaolaApi api, LocalDatabase db) async {
    final ids = await db.deletedServerIds();
    var deleted = 0;
    for (var i = 0; i < ids.length; i += _deleteBatch) {
      final batch = ids.skip(i).take(_deleteBatch).toList();
      deleted += await api.deleteStudyLogs(batch);
      await db.removeDeleted(batch);
    }
    return deleted;
  }

  static Future<UploadResult> _upload(PaolaApi api, LocalDatabase db) async {
    var uploaded = 0;
    var refused = 0;
    for (final session in await db.unsyncedSessions()) {
      if (session.duration.inSeconds < 1) continue;
      try {
        final id = await api.saveStudyLog(StudyLog.fromSession(session));
        await db.markSaved(session.clientSessionId!, id);
        uploaded++;
      } on ApiException catch (e) {
        // The web app can't take this session; the others still go. Any
        // other failure, like no connection, would hit them all, so it ends
        // the sync.
        if (e.statusCode != 400 && e.statusCode != 403) rethrow;
        refused++;
      }
    }
    return (uploaded: uploaded, refused: refused);
  }
}
