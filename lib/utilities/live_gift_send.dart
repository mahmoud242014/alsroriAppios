/// Sending a gift in a live room, and reading what the site says about it.
///
/// The site charges the gift's price from the wallet. The app does not compute a charge, does not
/// deduct anything locally, and never guesses: it sends, then reports the site's own answer. Three
/// things this file exists for, all of them learned from how the room behaved before:
///
/// * a refusal has to reach the person in the site's words, with the gift still in hand. "The gift
///   was not sent" tells him nothing he can act on; the site knows whether it was the balance.
/// * a send that might have reached the server is never offered as a second purchase. When the
///   answer never arrives, the wallet is read and compared with what it held before the attempt:
///   the site's own numbers decide whether it landed.
/// * the balance shown is the site's formatted string, not a number the app worked out.
library;

import 'gift_pin.dart';
import 'live_api.dart';
import 'money_text.dart';

/// What happened to one attempt.
enum GiftSendOutcome {
  /// The site took it.
  sent,

  /// The site refused it and said why. Safe to try again once he has fixed the reason.
  refused,

  /// The answer never arrived and the wallet says nothing changed. Safe to try again.
  notSent,

  /// The answer never arrived and the outcome is not settled. Nothing else may be attempted until
  /// this resolves.
  unknown,

  /// The site says this same event is still being processed. Not a refusal, not a success: the key
  /// stays, and nothing is resent on its own.
  inFlight,
}

class GiftSendResult {
  const GiftSendResult({
    required this.outcome,
    this.message = '',
    this.giftName = '',
    this.balanceText = '',
    this.chargedText = '',
    this.pinChallenge,
    this.eventId = '',
    this.definitive = false,
  });

  final GiftSendOutcome outcome;

  /// The site's own words for a refusal, or a plain sentence when the app has to explain itself.
  final String message;

  /// The gift's own name as the site sent it back, so the confirmation names what he sent rather
  /// than saying "the gift".
  final String giftName;

  /// The wallet as the site formats it, when the answer carried it.
  final String balanceText;

  /// The amount the site says it charged, formatted, when the answer carried it.
  final String chargedText;

  /// Set when the site refused this gift only because this room or call still needs the wallet PIN.
  final GiftPinChallenge? pinChallenge;

  /// The key this attempt used. An unsettled attempt must be retried with this same value.
  final String eventId;

  bool get isInFlight => outcome == GiftSendOutcome.inFlight;

  /// True only when the site refused with one of its typed pre-debit codes: nothing was debited and
  /// the client's key is spent. An uncoded refusal leaves the key where it is.
  final bool definitive;

  bool get isSent => outcome == GiftSendOutcome.sent;
  bool get canTryAgain =>
      outcome == GiftSendOutcome.refused || outcome == GiftSendOutcome.notSent;
}

/// The raw site answer, as the app's request helper returns it: a status code and a body.
typedef GiftTransport = Future<Map<String, dynamic>> Function(
    String path, Map<String, dynamic> body);

/// Reads the wallet: its raw number and the site's formatted string.
typedef WalletReader = Future<({double raw, String text})> Function();

/// What the sheet needs from a sender, so a test can hand it a scripted one.
abstract class GiftSendPort {
  Future<GiftSendResult> send({double? balanceBefore});
}

/// One gift, one attempt at a time.
class LiveGiftSender implements GiftSendPort {
  LiveGiftSender({
    required this.postId,
    required this.giftId,
    this.targetUid = '',
    this.eventId = '',
    this.walletPin = '',
    GiftTransport? transport,
    WalletReader? wallet,
  })  : _transport = transport ?? _defaultTransport,
        _wallet = wallet ?? _defaultWallet;

  final String postId;
  final String giftId;

  /// The tile the gift was aimed at: the person on the stage the sender tapped. The site
  /// charges and credits by this id, so leaving it out sends to the room's host instead of
  /// to the person whose picture was under the finger.
  final String targetUid;

  /// The key the site claims before it charges, so a retry of the same attempt cannot charge twice.
  /// Same field name as the in-call path's event_id, generated on the first attempt and reused only
  /// on an explicit retry of the same gift.
  final String eventId;

  /// The PIN the site asked for, sent only on the attempt it asked about. It is never kept: the
  /// caller holds it for the one retry and drops it, and the next gift in the same room is sent
  /// without it, because the site is what remembers that this room is authorised.
  final String walletPin;
  final GiftTransport _transport;
  final WalletReader _wallet;

  bool _busy = false;
  bool get busy => _busy;

  static Future<Map<String, dynamic>> _defaultTransport(
          String path, Map<String, dynamic> body) =>
      livePost(path, body);

  /// The wallet, read from the site: its raw number for comparison, and its own formatting for the
  /// person looking at it.
  static Future<({double raw, String text})> _defaultWallet() async {
    final (_, wallet, _, _) = await LiveApi.gifts();
    final raw = wallet['balance'] ?? wallet['wallet_balance'];
    final text = (wallet['balance_formatted'] ??
            wallet['wallet_balance_formatted'] ??
            raw ??
            '')
        .toString()
        .trim();
    return (
      raw: raw is num ? raw.toDouble() : double.tryParse('$raw') ?? 0,
      text: moneyIsolated(text)
    );
  }

  /// Sends once. Never throws: an unanswered send is resolved by reading the wallet, and only then
  /// does the caller hear whether it landed.
  @override
  Future<GiftSendResult> send({double? balanceBefore}) async {
    if (_busy) {
      /* a second tap while the first is in flight is not a second purchase */
      return const GiftSendResult(outcome: GiftSendOutcome.unknown);
    }
    _busy = true;
    try {
      Map<String, dynamic> answer;
      try {
        answer = await _transport('live/gift', <String, dynamic>{
          'post_id': postId,
          'gift_id': giftId,
          /* the site's own field: alrlive_send_gift reads target_uid, and a target_id is ignored,
             which silently aims every gift at the host */
          if (targetUid.isNotEmpty) 'target_uid': targetUid,
          if (eventId.isNotEmpty) 'event_id': eventId,
          if (walletPin.isNotEmpty) 'wallet_pin': walletPin,
        });
      } catch (_) {
        return _resolveUnknown(balanceBefore);
      }
      final body = answer['body'] is Map
          ? Map<String, dynamic>.from(answer['body'] as Map)
          : <String, dynamic>{};
      final data = body['data'] is Map
          ? Map<String, dynamic>.from(body['data'] as Map)
          : <String, dynamic>{};
      /* The site's verdict is in the body, on whatever code it chose: 400 for a business refusal
         now, 500 before the server was changed, and 200 on the site's own page route. No code is
         read as a verdict, and a refusal that carries a sentence is never reported as "unknown". */
      /* the site says this event is still in flight: not a refusal, not a success, and the key
         stays exactly as it is */
      if (giftInFlightOf(answer)) {
        return GiftSendResult(
          outcome: GiftSendOutcome.inFlight,
          eventId: eventId,
          message: _inFlightSentence(answer),
        );
      }
      final verdict = liveVerdict(answer);
      if (!verdict.ok) {
        /* the site wants the wallet PIN for this room or call: that is not a refusal to act on,
           it is a question to answer, and the caller asks it once */
        final definitive = isDefinitiveGiftDenial(answer);
        final challenge = giftPinChallengeOf(answer);
        if (challenge != null) {
          return GiftSendResult(
            outcome: GiftSendOutcome.refused,
            message: challenge.message,
            pinChallenge: challenge,
            balanceText: _balanceText(data),
            eventId: eventId,
            definitive: definitive,
          );
        }
        if (verdict.message.isNotEmpty) {
          return GiftSendResult(
            outcome: GiftSendOutcome.refused,
            message: verdict.message,
            balanceText: _balanceText(data),
            eventId: eventId,
            definitive: definitive,
          );
        }
        /* an HTTP failure the site did not phrase: it may or may not have reached the server */
        return _resolveUnknown(balanceBefore);
      }
      return GiftSendResult(
        outcome: GiftSendOutcome.sent,
        eventId: eventId,
        giftName: _giftName(data),
        balanceText: _balanceText(data),
        chargedText: _chargedText(data),
      );
    } finally {
      _busy = false;
    }
  }

  /// The answer never arrived: ask the wallet whether the money left.
  ///
  /// The site owns the balance, so its number is the evidence. Unchanged means nothing was charged,
  /// which is the only case where offering another attempt is honest.
  Future<GiftSendResult> _resolveUnknown(double? balanceBefore) async {
    if (balanceBefore == null) {
      return const GiftSendResult(
        outcome: GiftSendOutcome.unknown,
        message:
            'The site did not answer. Check your balance before sending again.',
      );
    }
    ({double raw, String text}) now;
    try {
      now = await _wallet();
    } catch (_) {
      return const GiftSendResult(
        outcome: GiftSendOutcome.unknown,
        message:
            'The site did not answer. Check your balance before sending again.',
      );
    }
    if (now.raw < balanceBefore) {
      return GiftSendResult(
        outcome: GiftSendOutcome.sent,
        eventId: eventId,
        balanceText: now.text,
      );
    }
    return GiftSendResult(
      outcome: GiftSendOutcome.notSent,
      eventId: eventId,
      message: 'The gift did not reach the site. Nothing was charged.',
      balanceText: now.text,
    );
  }

  /// The site's own sentence for an in-flight gift, with its `||CODE` suffix stripped, or a plain
  /// one when it did not phrase it.
  static String _inFlightSentence(Map<String, dynamic> answer) {
    final body = answer['body'];
    final said =
        body is Map ? giftPinSentence((body['message'] ?? '').toString()) : '';
    return said.isEmpty
        ? 'The site is still processing this gift. Check your wallet before trying again.'
        : said;
  }

  static String _balanceText(Map<String, dynamic> data) {
    for (final key in <String>[
      'balance_formatted',
      'wallet_balance_formatted',
      'balance_text'
    ]) {
      final v = data[key]?.toString().trim() ?? '';
      if (v.isNotEmpty) return v;
    }
    final wallet = data['wallet'];
    if (wallet is Map) {
      for (final key in <String>[
        'balance_formatted',
        'wallet_balance_formatted'
      ]) {
        final v = wallet[key]?.toString().trim() ?? '';
        if (v.isNotEmpty) return v;
      }
    }
    return '';
  }

  /// The gift the site says it charged for: the name it sent back in `gift`.
  static String _giftName(Map<String, dynamic> data) {
    final gift = data['gift'];
    if (gift is Map) return gift['name']?.toString().trim() ?? '';
    return '';
  }

  static String _chargedText(Map<String, dynamic> data) {
    for (final key in <String>[
      'price_formatted',
      'amount_formatted',
      'charged_formatted'
    ]) {
      final v = data[key]?.toString().trim() ?? '';
      if (v.isNotEmpty) return v;
    }
    return '';
  }
}
