import 'package:flutter/foundation.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';

import '../../common/config.dart' as config;

/// One push notification, as the app needs it: what to show and what to open.
class PushMessage {
  /// The notification id, so the same one is never handled twice.
  final String id;
  final String title;
  final String body;
  final String? launchUrl;
  final Map<String, dynamic> data;

  const PushMessage({
    this.id = '',
    this.title = '',
    this.body = '',
    this.launchUrl,
    this.data = const <String, dynamic>{},
  });

  bool get isEmpty => title.trim().isEmpty && body.trim().isEmpty;
}

typedef PushMessageHandler = void Function(PushMessage message);

/// The push transport, behind an interface, so no screen and no test talks to
/// the SDK directly.
///
/// The app ships with an empty app id until the OneSignal app exists. Everything
/// here is a no-op in that state: the SDK must never be called before
/// `initialize`, it throws.
abstract class PushService {
  /// Whether an app id is present. False means push is off for this build.
  bool get isConfigured;

  /// Whether [start] has already initialized the SDK.
  bool get isStarted;

  /// Initializes the SDK once. Does nothing when [isConfigured] is false.
  Future<void> start();

  /// Asks the OS for permission, returning the resulting state. Never prompts
  /// when the transport is off.
  Future<bool> requestPermission();

  /// The device's push id, or null when the transport is off or the device has
  /// not registered yet. Never prompts: permission is a separate, visible step.
  Future<String?> deviceId();

  /// Whether the OS currently allows this app to show notifications. Never prompts, so a
  /// settings row can say what the phone already decided.
  Future<bool> hasPermission() async => false;

  /// Detaches this device from the user who is signing out.
  Future<void> signOut();

  /// A tap on a delivered notification.
  void onTap(PushMessageHandler handler);

  /// A notification that arrives while the app is open.
  void onForeground(PushMessageHandler handler);

  /// Fires whenever the device's push id changes (first registration, a
  /// reinstall, permission granted later), so the server can be told again.
  void onSubscriptionChange(void Function(String? id) handler);
}

class OneSignalPushService implements PushService {
  OneSignalPushService({String? appId})
      : appId = (appId ?? _configuredAppId).trim();

  /// CI can inject the id with --dart-define=ONESIGNAL_APP_ID=... so the value
  /// never has to be committed; config.dart stays the fallback.
  static const String _configuredAppId =
      String.fromEnvironment('ONESIGNAL_APP_ID', defaultValue: config.oneSignalAppId);

  final String appId;
  bool _started = false;

  @override
  bool get isConfigured =>
      !const bool.fromEnvironment('RTC_TEST_ARTIFACT') && appId.isNotEmpty;

  @override
  bool get isStarted => _started;

  @override
  Future<void> start() async {
    if (_started || !isConfigured) return;
    try {
      OneSignal.initialize(appId);
      _started = true;
    } catch (e) {
      debugPrint('push: initialize failed: $e');
    }
  }

  @override
  Future<bool> requestPermission() async {
    if (!_started) return false;
    try {
      if (!await OneSignal.Notifications.permission) {
        await OneSignal.Notifications.requestPermission(true);
      }
      return await OneSignal.Notifications.permission;
    } catch (e) {
      debugPrint('push: permission failed: $e');
      return false;
    }
  }

  @override
  Future<bool> hasPermission() async {
    if (!_started) return false;
    try {
      return await OneSignal.Notifications.permission;
    } catch (e) {
      debugPrint('push: permission read failed: $e');
      return false;
    }
  }

  @override
  Future<String?> deviceId() async {
    if (!_started) return null;
    try {
      final id = OneSignal.User.pushSubscription.id;
      return (id == null || id.isEmpty) ? null : id;
    } catch (e) {
      debugPrint('push: device id unavailable: $e');
      return null;
    }
  }

  @override
  Future<void> signOut() async {
    if (!_started) return;
    try {
      await OneSignal.logout();
    } catch (e) {
      debugPrint('push: sign-out failed: $e');
    }
  }

  @override
  void onTap(PushMessageHandler handler) {
    if (!_started) return;
    OneSignal.Notifications.addClickListener((event) {
      handler(_message(event.notification));
    });
  }

  @override
  void onForeground(PushMessageHandler handler) {
    if (!_started) return;
    OneSignal.Notifications.addForegroundWillDisplayListener((event) {
      /* The app draws the banner itself, in the app's own language and style, so
         the OS copy would be a second and worse notification on top of it. */
      event.preventDefault();
      handler(_message(event.notification));
    });
  }

  @override
  void onSubscriptionChange(void Function(String? id) handler) {
    if (!_started) return;
    OneSignal.User.pushSubscription.addObserver((state) {
      final id = state.current.id;
      handler(id == null || id.isEmpty ? null : id);
    });
  }

  PushMessage _message(OSNotification n) => PushMessage(
        id: n.notificationId ?? '',
        title: n.title ?? '',
        body: n.body ?? '',
        launchUrl: n.launchUrl,
        data: Map<String, dynamic>.from(n.additionalData ?? const {}),
      );
}

/// The transport the app uses. Tests replace it with a fake; nothing else in the
/// app talks to the SDK.
PushService pushService = OneSignalPushService();
