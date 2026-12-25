/// The version this build carries, printed where a member can read it.
///
/// It is written here as well as in `pubspec.yaml`, and `test/app_version_test.dart` fails when the
/// two disagree, so the number on the screen can never quietly drift from the number that was built.
const String kAppVersion = '2.2.106';
const String kAppBuild = '3106';

String get kAppVersionLine => '$kAppVersion ($kAppBuild)';
