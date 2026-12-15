/// The in-call gift, prepared for the site's dedicated call route.
///
/// This file is the native side of the first-gift wallet PIN for calls. It is deliberately not
/// wired into any screen yet: the call screen keeps sending through the existing feed gift sheet,
/// with its existing behaviour, until the site's call route is verified and the shared contract is
/// final. What is here is the interface and the rules the UI will use when that lands.
///
/// The rules that matter, and why they are written down here rather than left to the caller:
///
/// * every charge attempt carries an explicit idempotency key. It is created once per gift and
///   reused on every retry of that same gift, so a lost answer can never become a second charge.
/// * an answer that never arrived is [CallGiftOutcome.unknown]. It is not a refusal, it is not a
///   success, and nothing in this file retries it. The caller decides, and if it retries it retries
///   the same key.
/// * the wallet PIN is sent only on the attempt the site asked about, and the site's grant is what
///   makes the next gift in the same call skip the PIN. This file keeps no grant of its own.
library;

import 'gift_pin.dart';

/// The field name for the charge-retry key. The staged contract names it `event_id`, the same field
/// the live gift already uses; the independent backend review is still pending, so the name lives in
/// one place and this is the single line to change if that review renames it.
const String callGiftIdempotencyField = 'event_id';

/// What happened to one attempt.
enum CallGiftOutcome {
  /// The site took it.
  sent,

  /// The site refused it and said why.
  refused,

  /// The site answered that nothing was charged and the attempt did not land.
  notSent,

  /// The site says this same key is still being processed. Not a refusal and not a success: the
  /// key stays, and nothing is resent.
  inFlight,

  /// No usable answer. Nothing may be retried automatically, and a retry reuses the same key.
  unknown,
}

class CallGiftResult {
  const CallGiftResult({
    required this.outcome,
    required this.idempotencyKey,
    this.message = '',
    this.giftName = '',
    this.balanceText = '',
    this.chargedText = '',
    this.pinChallenge,
    this.definitive = false,
  });

  final CallGiftOutcome outcome;

  /// The key this attempt used. A retry of this attempt must send this same value.
  final String idempotencyKey;

  final String message;
  final String giftName;
  final String balanceText;
  final String chargedText;

  /// Set when the site sent the gift back to the PIN sheet for this call.
  final GiftPinChallenge? pinChallenge;

  /// True when the refusal is one of the site's typed pre-debit denials: nothing was charged, so
  /// the key may be released. Any other refusal keeps the key, because it may still have charged.
  final bool definitive;

  bool get isSent => outcome == CallGiftOutcome.sent;

  /// Only a refusal the site phrased, or an answer that says nothing was charged, may be retried.
  bool get canTryAgain =>
      outcome == CallGiftOutcome.refused || outcome == CallGiftOutcome.notSent;
}

/// The raw answer, as the app's request helper returns it: a status code and a body.
typedef CallGiftTransport = Future<Map<String, dynamic>> Function(
    String path, Map<String, dynamic> body);

/// What the call screen will need from a sender once the route is verified.
abstract class CallGiftPort {
  Future<CallGiftResult> send({String walletPin = ''});
}

/// One gift in one call, one attempt at a time, with one key for the whole attempt.
class CallGiftSender implements CallGiftPort {
  CallGiftSender({
    required this.callId,
    required this.giftId,
    required this.idempotencyKey,
    this.walletPin = '',
    CallGiftTransport? transport,
  }) : _transport = transport ?? _unavailable;

  final String callId;
  final String giftId;

  /// Created once per gift by the caller and never regenerated for a retry of the same gift.
  final String idempotencyKey;

  /// Sent only on the attempt the site asked about.
  final String walletPin;

  final CallGiftTransport _transport;

  /// No route is wired yet: a sender built without a transport cannot pretend it sent anything.
  static Future<Map<String, dynamic>> _unavailable(
          String path, Map<String, dynamic> body) async =>
      throw StateError('the call gift route is not wired yet');

  @override
  Future<CallGiftResult> send({String walletPin = ''}) async {
    final pin = walletPin.isNotEmpty ? walletPin : this.walletPin;
    Map<String, dynamic> answer;
    try {
      answer = await _transport('chat/calls/gift', <String, dynamic>{
        'call_id': callId,
        'gift_id': giftId,
        callGiftIdempotencyField: idempotencyKey,
        if (pin.isNotEmpty) 'wallet_pin': pin,
      });
    } catch (_) {
      /* nothing came back: unknown, and this file will not try again on its own */
      return CallGiftResult(
        outcome: CallGiftOutcome.unknown,
        idempotencyKey: idempotencyKey,
        message:
            'The site did not answer. Check your wallet before sending again.',
      );
    }
    final body = answer['body'] is Map
        ? Map<String, dynamic>.from(answer['body'] as Map)
        : <String, dynamic>{};
    final data = body['data'] is Map
        ? Map<String, dynamic>.from(body['data'] as Map)
        : <String, dynamic>{};
    final ok = answer['statusCode'] == 200 &&
        (body['status'] == null ||
            body['status'].toString().toLowerCase() != 'error');
    if (!ok) {
      /* the site says this same key is still being processed: not a refusal, not a success, and
         the key stays exactly as it is */
      if (giftInFlightOf(answer)) {
        return CallGiftResult(
          outcome: CallGiftOutcome.inFlight,
          idempotencyKey: idempotencyKey,
          message: _inFlight(answer),
        );
      }
      final definitive = isDefinitiveGiftDenial(answer);
      final challenge = giftPinChallengeOf(answer);
      if (challenge != null) {
        return CallGiftResult(
          outcome: CallGiftOutcome.refused,
          idempotencyKey: idempotencyKey,
          message: challenge.message,
          pinChallenge: challenge,
          definitive: definitive,
        );
      }
      final said = (body['message'] ?? data['message'] ?? '').toString().trim();
      return CallGiftResult(
        outcome:
            said.isEmpty ? CallGiftOutcome.unknown : CallGiftOutcome.refused,
        idempotencyKey: idempotencyKey,
        message: said.isEmpty
            ? 'The site did not answer. Check your wallet before sending again.'
            : giftPinSentence(said),
        definitive: said.isNotEmpty && definitive,
      );
    }
    return CallGiftResult(
      outcome: CallGiftOutcome.sent,
      idempotencyKey: idempotencyKey,
      giftName: (data['gift_name'] ?? data['name'] ?? '').toString().trim(),
      balanceText:
          _money(data, const ['balance_formatted', 'wallet_balance_formatted']),
      chargedText: _money(data, const ['price_formatted', 'charged_formatted']),
    );
  }

  static String _inFlight(Map<String, dynamic> answer) {
    final body = answer['body'];
    final said =
        body is Map ? giftPinSentence((body['message'] ?? '').toString()) : '';
    return said.isEmpty
        ? 'The site is still processing this gift. Check your wallet before trying again.'
        : said;
  }

  static String _money(Map<String, dynamic> data, List<String> keys) {
    for (final key in keys) {
      final v = data[key]?.toString().trim() ?? '';
      if (v.isNotEmpty) return v;
    }
    final wallet = data['wallet'];
    if (wallet is Map) {
      for (final key in keys) {
        final v = wallet[key]?.toString().trim() ?? '';
        if (v.isNotEmpty) return v;
      }
    }
    return '';
  }
}
