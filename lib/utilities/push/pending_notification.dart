import 'package:flutter/foundation.dart';

/// The notification a tapped push was about, waiting for the notifications
/// screen to open it.
///
/// A tap can arrive when nothing is on screen that can push a route: the app was
/// closed, or the router is in the middle of replacing itself. The payload is
/// parked here instead of being dropped, and the list opens it as soon as it is
/// on screen. One value only: a newer tap replaces an older one.
final ValueNotifier<Map<String, dynamic>?> pendingPushNotification =
    ValueNotifier(null);
