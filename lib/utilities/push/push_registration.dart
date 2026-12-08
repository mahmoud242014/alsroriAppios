import 'package:flutter/foundation.dart';

/// Whether the site holds this device's push id.
///
/// The write used to fail silently: the app posted the id once, and a refusal or a dropped
/// connection left the site with no id while the phone looked perfectly healthy, so nothing ever
/// arrived and nothing anywhere said why. The outcome is recorded here so the settings screen can
/// say it out loud instead of leaving it in a log nobody reads.
enum PushRegistrationState { unknown, sending, sent, failed }

final ValueNotifier<PushRegistrationState> pushRegistrationState =
    ValueNotifier<PushRegistrationState>(PushRegistrationState.unknown);

/// How many times a refused or dropped write is retried before the app reports it.
const int pushIdWriteAttempts = 3;
