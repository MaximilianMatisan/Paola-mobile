import 'package:flutter/material.dart';
import 'package:paola_mobile/core/style/paola_theme.dart';

import '../../../../core/l10n/app_language.dart';

class SyncDataButton extends StatelessWidget {
  const SyncDataButton({super.key});

  void _syncButtonPressed() {
    return;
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
          onTap: _syncButtonPressed,
          child: SizedBox.square(
            dimension: 32,
            child: Icon(Icons.sync, size: 18, color: context.colors.textSecondary),
          ),
        ),
      ),
    );
  }
}
