import 'package:flutter_dotenv/flutter_dotenv.dart';

const appGroupId = 'group.maxi.test.interactivenotification.a';

const double defaultIconPixelSize = 25.0;

/// Contact and password reset requests go to CONTACT_EMAIL in .env.
/// Both buttons are hidden when the address is missing.
String? get contactEmail {
  final email = dotenv.maybeGet('CONTACT_EMAIL')?.trim();
  return email == null || email.isEmpty ? null : email;
}

/// The web app's fixed demo course (DEMO_COURSE_ID in utils/constants.ts):
/// users who registered without a code see a read-only preview in it.
const demoCourseId = 900;
