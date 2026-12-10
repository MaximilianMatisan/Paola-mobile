// Syncs the timer sessions with the web app (study_history/data/
// session_sync.dart) and reports the result in a snackbar: from the sync
// button and from pulling down the history. The button shows a spinner while
// any sync runs, also one started in the background after the timer.

import 'package:flutter/material.dart';
import 'package:paola_mobile/core/l10n/app_language.dart';
import 'package:paola_mobile/core/network/api_exception.dart';
import 'package:paola_mobile/core/network/paola_api.dart';
import 'package:paola_mobile/core/style/paola_theme.dart';
import 'package:paola_mobile/features/study_history/data/session_sync.dart';

/// Syncs the sessions and shows what was downloaded, uploaded, deleted or
/// turned down, or why the sync failed. Joins a sync that is already running.
Future<void> syncSessions(BuildContext context) async {
  void showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  if (!PaolaApi.instance.loggedIn) {
    showMessage(context.t.syncNotConnected);
    return;
  }
  try {
    final r = await SessionSync.instance.sync();
    if (!context.mounted) return;
    final t = context.t;
    showMessage(
      [
        t.syncDone(r.downloaded, r.uploaded),
        if (r.deleted > 0) t.syncDeleted(r.deleted),
        if (r.refused > 0) t.syncRefused(r.refused),
      ].join('\n'),
    );
  } catch (e) {
    if (!context.mounted) return;
    final t = context.t;
    showMessage(t.syncFailed(e is ApiException ? e.message : t.noConnection));
  }
}

class SyncDataButton extends StatelessWidget {
  const SyncDataButton({super.key});

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(PaolaRadius.control),
      side: BorderSide(color: context.colors.line),
    );
    return ValueListenableBuilder(
      valueListenable: SessionSync.instance.syncing,
      builder: (context, syncing, _) => Tooltip(
        message: context.t.syncData,
        child: Material(
          color: context.colors.surface,
          shape: shape,
          child: InkWell(
            customBorder: shape,
            onTap: syncing ? null : () => syncSessions(context),
            child: SizedBox.square(
              dimension: 32,
              child: Center(
                child: syncing
                    ? SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: context.colors.textSecondary,
                        ),
                      )
                    : Icon(
                        Icons.sync,
                        size: 18,
                        color: context.colors.textSecondary,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
