/// The wallet PIN the site asks for before it charges the first gift in a live room or a call.
///
/// The site owns this decision. The app sends the gift and, when the site answers that this room or
/// call needs the PIN, asks for it once and sends the same attempt again with it. It never decides
/// on its own that a room is already authorised, never keeps a PIN after the answer, and never
/// treats "we asked once" as permission: the next gift is sent bare and the site answers again.
library;

/// Why the site sent the gift back to the PIN sheet.
enum GiftPinKind {
  /// No usable PIN was sent and this room or call is not granted yet: ask, then retry.
  required,

  /// An 8-digit PIN was sent and it does not match: ask again and say so.
  invalid,

  /// The account has no wallet PIN at all: send the member to wallet settings, do not offer a retry.
  noPin,
}

/// What the site said when it refused a gift because this session still needs the wallet PIN.
class GiftPinChallenge {
  const GiftPinChallenge(
      {this.kind = GiftPinKind.required,
      this.attemptsLeft = 0,
      this.message = ''});

  final GiftPinKind kind;

  /// How many tries the site has left, when it says. Zero means it did not say.
  final int attemptsLeft;

  /// The site's own sentence, Arabic, for the person holding the gift.
  final String message;
}

/// The refusal codes that mean "ask for the wallet PIN for this session".
///
/// This is the one place that knows the site's spelling of that answer. The shared backend contract
/// is being staged on the site side; until it lands, these are the names the app reads, and a
/// refusal with any other code is left as an ordinary refusal rather than turned into a PIN prompt.
const Set<String> giftPinCodes = {
  'gift_pin_required',
  'gift_pin_invalid',
  'wallet_pin_required',
  'pin_required',
  'no_pin',
};

/// Every refusal the site can send on a gift path, from the staged contract. Each one is raised
/// before the claim is taken or after a rollback, so a coded answer means nothing was debited and
/// the client's key is spent. Anything not on this list is not a denial the app may act on: an
/// uncoded answer, an unknown code or a dropped connection leaves the key exactly where it is.
const Set<String> giftDenialCodes = {
  'gift_pin_required',
  'gift_pin_invalid',
  'no_pin',
  'pin_locked',
  'gifts_off',
  'demo_not_allowed',
  'not_permitted',
  'banned',
  'room_missing',
  'room_ended',
  'call_missing',
  'call_not_answered',
  'call_ended',
  'not_a_party',
  'self_gift',
  'recipient_no_gifts',
  'gift_unavailable',
  'gift_no_price',
  'insufficient_balance',
  'invalid_request',
  'gift_not_recorded',
  'service_busy',
};

/// The code the site put on this answer, lowercased, or an empty string.
String giftAnswerCode(Map<String, dynamic> answer) {
  final body = answer['body'];
  if (body is! Map) return '';
  final map = Map<String, dynamic>.from(body);
  final data = map['data'] is Map
      ? Map<String, dynamic>.from(map['data'] as Map)
      : const <String, dynamic>{};
  return (map['code'] ?? data['code'] ?? '').toString().trim().toLowerCase();
}

/// True only when this answer is one of the site's typed pre-debit denials. A success, an uncoded
/// refusal, an unknown code and a dropped connection are all false.
bool isDefinitiveGiftDenial(Map<String, dynamic> answer) =>
    giftDenialCodes.contains(giftAnswerCode(answer));

/// True when the site says this same event is still being processed, in either spelling it uses:
/// a code field, or the `||GIFT_IN_FLIGHT` suffix on the sentence.
bool giftInFlightOf(Map<String, dynamic> answer) {
  final body = answer['body'];
  if (body is! Map) return false;
  final map = Map<String, dynamic>.from(body);
  final data = map['data'] is Map
      ? Map<String, dynamic>.from(map['data'] as Map)
      : const <String, dynamic>{};
  final code =
      (map['code'] ?? data['code'] ?? '').toString().trim().toLowerCase();
  if (code == 'gift_in_flight') return true;
  final said =
      (map['message'] ?? data['message'] ?? '').toString().toLowerCase();
  return said.contains('||gift_in_flight');
}

/// The site appends its machine code to a sentence as `||CODE`. The person must not read that.
String giftPinSentence(String raw) {
  final cut = raw.indexOf('||');
  return (cut >= 0 ? raw.substring(0, cut) : raw).trim();
}

bool _truthy(dynamic v) {
  if (v == true) return true;
  if (v is num) return v != 0;
  final s = v?.toString().trim().toLowerCase() ?? '';
  return s == '1' || s == '200' || s == 'true' || s == 'success' || s == 'ok';
}

int _asInt(dynamic v) => v is int ? v : int.tryParse('${v ?? ''}'.trim()) ?? 0;

/// Reads the site's answer for a PIN challenge, or null when it is anything else.
///
/// A success is never a challenge, and a body that is not a map is never one either: an unreadable
/// answer must not put a PIN box in front of somebody.
GiftPinChallenge? giftPinChallengeOf(Map<String, dynamic> answer) {
  final body = answer['body'];
  if (body is! Map) return null;
  final map = Map<String, dynamic>.from(body);
  if (map.containsKey('status') && _truthy(map['status'])) return null;
  if (answer['statusCode'] == 200 && !map.containsKey('status')) return null;
  final data = map['data'] is Map
      ? Map<String, dynamic>.from(map['data'] as Map)
      : const <String, dynamic>{};
  final code =
      (map['code'] ?? data['code'] ?? map['error'] ?? data['error'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
  final flagged = _truthy(map['wallet_pin_required']) ||
      _truthy(data['wallet_pin_required']);
  if (!flagged && !giftPinCodes.contains(code)) return null;
  final message =
      giftPinSentence((map['message'] ?? data['message'] ?? '').toString());
  final kind = code == 'no_pin'
      ? GiftPinKind.noPin
      : (code == 'gift_pin_invalid'
          ? GiftPinKind.invalid
          : GiftPinKind.required);
  return GiftPinChallenge(
    kind: kind,
    attemptsLeft: _asInt(data['attempts_left'] ?? map['attempts_left']),
    message: message,
  );
}
