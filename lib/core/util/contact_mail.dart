import 'package:flutter/material.dart';
import 'package:paola_mobile/core/l10n/app_language.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens a draft in the device's mail app. The user decides when to send it.
Future<void> openContactMail(
  BuildContext context,
  String email, {
  String? subject,
  String? body,
}) async {
  // Mail apps expect spaces as %20, not the + used by Uri.queryParameters.
  final fields = [
    if (subject != null) 'subject=${Uri.encodeComponent(subject)}',
    if (body != null) 'body=${Uri.encodeComponent(body)}',
  ];
  final uri = Uri(
    scheme: 'mailto',
    path: email,
    query: fields.isEmpty ? null : fields.join('&'),
  );
  try {
    if (await launchUrl(uri)) return;
  } catch (_) {
    // Some platforms throw when no mail app is available.
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(context.t.contactNoMailApp(email))));
}
