/* 
 *  Sngine - The Ultimate PHP Social Network Platform
 *  Apps Configuration - Alsrori Production
 */

/* =============================== */
/* 🔑 Sngine Configuration 🔑       */
/* =============================== */

// Sngine API Key & Secret
const String apiKey = "92b99c248631566533bbe9a6f0828c6f0fcae63ec8ed419e";
const String apiSecret = "1071e465828f00660db65213ca538582ce1fe740944207c81ab258d67c8a7937";

// Sngine API URL (Put your website URL like https://demo.sngine.com)
const String apiURL = "https://alsrori.com";

// Debugging Mode
const bool debugEnabled = false;

/* =============================== */
/* 🔔 OneSignal Configuration 🔔 */
/* =============================== */

// OneSignal App ID
// The site's own app id: the same value alsrori.com initializes its public pages
// with. It is a public identifier, not a secret. CI can override it with
// --dart-define=ONESIGNAL_APP_ID=... ; an empty value keeps push off entirely,
// and the app then never touches the SDK.
const String oneSignalAppId = "e67e683b-fba8-4f63-9935-c641b134a400";

/* =============================== */
/* 🛑 DON'T EDIT BELOW THIS LINE 🛑 */
/* =============================== */

// Sngine API Base URL
const String apiBase = "apis";
const String apiStack = "php";
const String apiBaseURL = "$apiURL/$apiBase/$apiStack";

// Audio/Video calls: the site issues the room and the token, the app joins it.
bool audioVideoCallEnabled = true;

/// A test build that prints the call's room and uids on the screen itself, so a call that carries
/// no media can be read off the phone instead of guessed at. Off in every normal build.
const bool callDiagnostics = bool.fromEnvironment('CALL_DIAG', defaultValue: false);

// Social Login (Not implemented yet)
bool socialLoginEnabled = false;
