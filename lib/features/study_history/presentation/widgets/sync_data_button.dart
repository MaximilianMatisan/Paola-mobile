// Syncs the timer sessions with the web app (study_history/data/
// session_sync.dart) and reports the result in a snackbar. Shows a spinner
// while the sync runs.

import 'package:flutter/material.dart';
import 'package:paola_mobile/core/l10n/app_language.dart';
import 'package:paola_mobile/core/network/api_exception.dart';
import 'package:paola_mobile/core/network/paola_api.dart';
import 'package:paola_mobile/core/style/paola_theme.dart';
import 'package:paola_mobile/features/study_history/data/session_sync.dart';

class SyncDataButton extends StatefulWidget {
  const SyncDataButton({super.key});

  @override
  State<SyncDataButton> createState() => _SyncDataButtonState();
}

class _SyncDataButtonState extends State<SyncDataButton> {
  bool _syncing = false;

  Future<void> _syncButtonPressed() async {
    if (!PaolaApi.instance.loggedIn) {
      _showMessage(context.t.syncNotConnected);
      return;
    }
    setState(() => _syncing = true);
    try {
      final r = await SessionSync.instance.sync();
      if (!mounted) return;
      final t = context.t;
      _showMessage(
        [
          t.syncDone(r.downloaded, r.uploaded),
          if (r.withoutCourse > 0) t.syncWithoutCourse(r.withoutCourse),
          if (r.withoutSheet > 0) t.syncWithoutSheet(r.withoutSheet),
          if (r.refused > 0) t.syncRefused(r.refused),
        ].join('\n'),
      );
    } catch (e) {
      if (!mounted) return;
      final t = context.t;
      _showMessage(
        t.syncFailed(e is ApiException ? e.message : t.noConnection),
      );
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(PaolaRadius.control),
      side: BorderSide(color: context.colors.line),
    );
    return Tooltip(
      message: context.t.syncData,
      child: Material(
        color: context.colors.surface,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: _syncing ? null : _syncButtonPressed,
          child: SizedBox.square(
            dimension: 32,
            child: Center(
              child: _syncing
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
    );
  }
}
