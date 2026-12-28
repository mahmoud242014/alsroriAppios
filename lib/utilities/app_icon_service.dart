import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_icons.dart';
import 'functions.dart' show sendAPIRequest, getSharedPref, setSharedPref;

/// Which home-screen icon the member chose, and the logo the app draws for it.
///
/// Two stores, and the order between them matters: the phone keeps the last choice so the splash
/// and the sign-in screen can draw the right logo before anybody logs in, and the account keeps
/// the choice itself so it follows the member to a new phone. The server wins when it answers;
/// the local copy is what the app falls back on when it cannot be reached.
class AppIconService {
  static const _prefKey = 'app_icon_variant';
  static const _channel = MethodChannel('alsrori/app_icon');

  /// The app's key (`goldmetal`) is the server's key (`gold`) for that one icon.
  static String serverKey(String appKey) => appKey == 'goldmetal' ? 'gold' : appKey;

  static String fromServerKey(String serverKey) => serverKey == 'gold' ? 'goldmetal' : serverKey;

  /// The variant the app is drawing. Kept in step with [appLogoVariant] so the logo follows it.
  static String get current => appLogoVariant.value;

  /// Reads the phone's copy. Called before the first frame, so the splash already draws the
  /// member's own logo rather than the default one flashing first.
  static Future<void> loadLocal() async {
    try {
      final stored = await getSharedPref(_prefKey);
      final key = stored is String && stored.isNotEmpty ? stored : kBaseIconKey;
      appLogoVariant.value = kAppIcons.any((i) => i.key == key) ? key : kBaseIconKey;
    } catch (_) {/* no store yet: the default is the right answer */}
  }

  /// The account's choice, when the site answers. A failure leaves the local copy alone.
  static Future<List<String>?> loadRemote() async {
    try {
      final r = await sendAPIRequest('feed/settings/logo');
      final body = r['body'];
      final data = body is Map ? (body['data'] ?? body) : null;
      if (data is! Map) return null;
      final variant = '${data['variant'] ?? ''}'.trim();
      if (variant.isNotEmpty) {
        final key = fromServerKey(variant);
        if (kAppIcons.any((i) => i.key == key)) {
          appLogoVariant.value = key;
          await setSharedPref(_prefKey, key);
        }
      }
      final options = data['options'];
      return options is List ? options.map((e) => '$e').toList() : null;
    } catch (_) {
      return null;
    }
  }

  /// Saves the choice: on the phone first, so the logo changes at once, then on the account.
  /// Returns whether the account took it; the phone's copy is kept either way.
  static Future<bool> save(String key) async {
    final safe = kAppIcons.any((i) => i.key == key) ? key : kBaseIconKey;
    appLogoVariant.value = safe;
    await setSharedPref(_prefKey, safe);
    var stored = false;
    try {
      final r = await sendAPIRequest('feed/settings/logo',
          method: 'POST', body: {'variant': serverKey(safe)});
      stored = r['statusCode'] == 200;
    } catch (_) {
      stored = false;
    }
    return stored;
  }

  /// The launcher icon itself. The phone may restart the app on Android, which is why the screen
  /// warns before calling this.
  static Future<bool> applyPlatform(String key) async {
    final option = appIconByKey(key);
    try {
      final ok = await _channel.invokeMethod<bool>('setIcon', {
        'ios': option.iosName ?? '',
        'android': option.androidAlias ?? '',
      });
      return ok ?? false;
    } on MissingPluginException {
      /* a build without the native side: the choice is still saved and the logo still changes */
      return false;
    } catch (e) {
      debugPrint('app icon: the launcher refused the change: $e');
      return false;
    }
  }
}
