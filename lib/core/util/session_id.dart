// IDs the app gives its timer sessions (client_session_id). The web app keys
// the app's sessions in study_log by them (see /api/study_log/save), so
// uploading a session again updates it instead of creating it twice.

import 'dart:math';

final _random = Random.secure();

/// A random UUID (version 4), e.g. "3b241101-e2bb-4255-8caf-4136c566a962".
String newSessionId() {
  final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
  bytes[8] = (bytes[8] & 0x3f) | 0x80; // RFC 4122 variant
  final hex = [
    for (final b in bytes) b.toRadixString(16).padLeft(2, '0'),
  ].join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
