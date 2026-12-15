/// Which path a gift inside a call takes.
///
/// The dedicated call route (`chat/calls/gift`, scoped `call:<id>`) is staged on the server and not
/// verified live, so the app may only use it when the server says it has it. That answer is an
/// explicit capability, not an inference: the default is "no", and until it flips the call screen
/// keeps exactly the path it has today.
///
/// The rule that matters once a send has gone out on the dedicated route: there is no falling back.
/// An unknown answer from that route is unknown, and retrying it through the older feed gift path
/// would be a second charge for one tap with a different key. So [send] either answers or says it
/// does not know.
library;

import 'call_gift_send.dart';
import 'gift_pin.dart';

/// Which sheet the call's gift button opens.
///
/// The dedicated one is chosen only when the server said it has that route *and* the site gave this
/// call an id to scope it by. Anything else keeps the sheet the call screen already has, so a call
/// with no id and no capability is untouched.
enum CallGiftEntry { dedicated, existing }

CallGiftEntry callGiftEntryFor({
  required bool dedicated,
  required String callId,
}) =>
    dedicated && callId.isNotEmpty
        ? CallGiftEntry.dedicated
        : CallGiftEntry.existing;

/// Asks the server whether it has the dedicated call gift route. Replaceable in tests; false means
/// "use the path the app already has".
Future<bool> Function() callGiftCapability = () async => false;

class CallGiftRoute {
  /// True only when the server answered yes, within a short bound, without throwing.
  static Future<bool> dedicated() async {
    try {
      return await callGiftCapability()
          .timeout(const Duration(seconds: 3), onTimeout: () => false);
    } catch (_) {
      return false;
    }
  }

  /// One gift on the dedicated route. Never falls back to another route, and never makes a second
  /// request: an unknown outcome stays unknown so the caller can show it and keep the key.
  static Future<CallGiftResult> send({
    required String callId,
    required String giftId,
    required String eventId,
    String walletPin = '',
    CallGiftTransport? transport,
  }) async {
    final sender = CallGiftSender(
      callId: callId,
      giftId: giftId,
      idempotencyKey: eventId,
      walletPin: walletPin,
      transport: transport,
    );
    final result = await sender.send();
    if (result.outcome == CallGiftOutcome.unknown &&
        result.pinChallenge == null) {
      /* deliberately nothing here: no retry, no other route, no new key */
      return result;
    }
    return result;
  }

  /// What the PIN sheet needs when the route answers that this call still needs the wallet PIN.
  static GiftPinChallenge? pinAsked(CallGiftResult result) =>
      result.pinChallenge;
}
