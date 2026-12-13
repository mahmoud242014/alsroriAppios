import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../common/config.dart' show apiURL;
import '../../utilities/functions.dart';
import 'ad_campaign_screens.dart' show AdsPost, adsErrorText, defaultAdsPost;
import '../../utilities/money_sound.dart' show showAlsroriWait, hideAlsroriWait;
import 'wallet_actions.dart' show normalizePin, validPin, pinField;

String _s(dynamic v) => v == null ? '' : v.toString();
double _n(dynamic v) => v is num ? v.toDouble() : (double.tryParse(_s(v)) ?? 0);
bool _on(dynamic v) => v == true || v == 1 || v == '1';
String _plain(double v) =>
    (v - v.roundToDouble()).abs() < 1e-9 ? v.round().toString() : v.toString();

/// The site's gift images can come back as site-relative paths.
String giftImageUrl(dynamic v) {
  final u = _s(v);
  if (u.isEmpty) return '';
  return u.startsWith('http') ? u : '$apiURL/$u';
}

/// App switches from GET feed/money/status. A missing, malformed or failed fetch
/// stays OFF: send UI is hidden unless the *_app_enabled flag is 1. The server
/// enforces its own gate regardless; these flags only decide visibility.
class MoneyStatus {
  final bool transfers, gifts, ads, storyReply, wallPosts, coloredPosts, supportCenter, tips;
  const MoneyStatus({this.transfers = false, this.gifts = false, this.ads = false, this.storyReply = false, this.wallPosts = false, this.coloredPosts = false, this.supportCenter = false, this.tips = false});
  factory MoneyStatus.fromBody(Map<String, dynamic> r) {
    if (r['statusCode'] != 200 || r['body'] is! Map) return const MoneyStatus();
    final d = (r['body'] as Map)['data'];
    if (d is! Map) return const MoneyStatus();
    return MoneyStatus(
      transfers: _on(d['transfers_app_enabled']),
      gifts: _on(d['gifts_app_enabled']),
      ads: _on(d['ads_app_enabled']),
      storyReply: _on(d['story_reply_app_enabled']),
      wallPosts: _on(d['posts_ext_enabled']) && _on(d['wall_posts_enabled']),
      coloredPosts: _on(d['posts_ext_enabled']) && _on(d['colored_posts_enabled']),
      supportCenter: _on(d['support_center_enabled']) && _on(d['support_app_enabled']),
      tips: _on(d['tips_app_enabled']) && _on(d['tips_enabled']),
    );
  }
}

/// Replaceable in tests.
Future<Map<String, dynamic>> Function(String path) moneyStatusFetcher =
    (path) => sendAPIRequest(path);

final moneyStatusProvider = FutureProvider.autoDispose<MoneyStatus>((ref) async {
  try {
    return MoneyStatus.fromBody(await moneyStatusFetcher('feed/money/status'));
  } catch (_) {
    return const MoneyStatus();
  }
});

/// Replaceable in tests.
Future<Map<String, dynamic>> Function(String path) giftsFetcher =
    (path) => sendAPIRequest(path);

/// Replaceable in tests.
Future<Map<String, dynamic>> Function(String path, Map<String, String> query)
    giftsReceivedFetcher =
    (path, query) => sendAPIRequest(path, queryParameters: query);

/// Send a gift to another user from their profile. Gifts cost POINTS (GET feed/gifts
/// carries the catalog and the viewer's balance). One event_id per send action: created
/// on the first attempt and reused only when the user explicitly retries the same gift
/// after a failure. Never auto-resend after an unknown outcome; the server answers
/// replay:true when a retry lands twice, which reads as success.
class SendGiftSheet extends StatefulWidget {
  final Map to;
  final AdsPost post;

  /// The gift row that was just sent, on the way out. A screen that draws the gift (the call
  /// surface does) needs to know which one, and the sheet is the only place that knows.
  final void Function(Map gift)? onSent;

  const SendGiftSheet({super.key, required this.to, this.post = defaultAdsPost, this.onSent});
  @override
  State<SendGiftSheet> createState() => SendGiftSheetState();
}

class SendGiftSheetState extends State<SendGiftSheet> {
  bool _loading = true, _failed = false, _busy = false, _canSend = false;
  double _viewerPoints = 0;

  /// What the site says the wallet holds, in its own formatting. Shown instead of the points
  /// figure, because a gift is paid for with money and the number he watches must be his balance.
  String _walletLabel = '';
  List<Map> _gifts = [];
  Map? _picked;
  String? _err;

  /// Shown after a gift the site accepted, with the balance it left behind.
  String _sentNote = '';
  String? _eventId;
  String _eventKey = '';
  /* the wallet PIN is typed for this send, kept only until the answer, then cleared */
  final _pin = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final r = await giftsFetcher('feed/gifts');
      if (!mounted) return;
      final d = r['statusCode'] == 200 && r['body'] is Map
          ? (r['body'] as Map)['data']
          : null;
      if (d is! Map || !_on(d['app_enabled'])) {
        setState(() {
          _loading = false;
          _failed = true;
        });
        return;
      }
      setState(() {
        _loading = false;
        _canSend = _on(d['can_send']);
        _viewerPoints = _n(d['viewer_points']);
        _walletLabel = (d['wallet_balance_formatted'] ?? '').toString().trim();
        _gifts = (d['gifts'] as List? ?? const []).whereType<Map>().toList();
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  /// The wallet after a send: the answer's own figure first, then a fresh read of the site.
  Future<String> _refreshWallet(Map<String, dynamic> data) async {
    for (final key in <String>['wallet_balance_formatted', 'balance_formatted']) {
      final v = _s(data[key]).trim();
      if (v.isNotEmpty) return v;
    }
    final wallet = data['wallet'];
    if (wallet is Map) {
      final v = _s(wallet['wallet_balance_formatted'] ?? wallet['balance_formatted']).trim();
      if (v.isNotEmpty) return v;
    }
    try {
      final r = await giftsFetcher('feed/gifts');
      final d = r['statusCode'] == 200 && r['body'] is Map ? (r['body'] as Map)['data'] : null;
      if (d is Map) {
        final v = _s(d['wallet_balance_formatted']).trim();
        if (v.isNotEmpty) return v;
      }
    } catch (_) {
      /* a stale balance is worse than none: the sent note carries the site's charge either way */
    }
    return _walletLabel;
  }

  /// The gift's price as the site formats it. The app formats no money of its own.
  String _priceOf(Map gift) {
    final formatted = _s(gift['price_formatted']).trim();
    if (formatted.isNotEmpty) return formatted;
    final price = _n(gift['price']);
    return _plain(price);
  }

  String get _toName {
    final f = _s(widget.to['user_fullname']);
    return f.isEmpty ? _s(widget.to['user_name']) : f;
  }

  Future<void> _send() async {
    if (_busy || _picked == null) return;
    final giftId = _s(_picked!['gift_id']);
    /* a gift is paid from the wallet in money, and the site asks for the wallet PIN to authorise it */
    final pin = normalizePin(_pin.text);
    if (!validPin(pin)) {
      setState(() => _err = tr('Enter your 8-digit wallet PIN.'));
      return;
    }
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const ValueKey('gift-confirm'),
        title: Text(tr('Confirm')),
        content: Text(tr(
                'Send this gift to {}? It costs {} and it leaves your balance right away.')
            .replaceFirst('{}', _toName)
            .replaceFirst('{}', _priceOf(_picked!))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('Cancel'))),
          FilledButton(
              key: const ValueKey('gift_confirm'),
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('Send gift'))),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    /* the site's branded waiting card, up from the tap until the server answers */
    showAlsroriWait(context, tr('Sending the gift...'));
    final key = '${_s(widget.to['user_id'])}|$giftId';
    if (_eventId == null || _eventKey != key) {
      _eventId = getGUID();
      _eventKey = key;
    }
    Map<String, dynamic> r;
    try {
      r = await widget.post('feed/gift/send', {
        'user_id': _s(widget.to['user_id']),
        'gift_id': giftId,
        'event_id': _eventId!,
        'wallet_pin': pin,
      });
    } catch (_) {
      /* unknown outcome: no auto-resend; the user's explicit retry reuses the same event_id */
      r = const {'statusCode': 0, 'body': <String, dynamic>{}};
    }
    /* the card comes down on any answer, success, refusal or unknown, and never stays behind */
    hideAlsroriWait();
    /* the PIN does not outlive the request */
    _pin.clear();
    if (!mounted) return;
    setState(() => _busy = false);
    /* the site answers HTTP 200 even when it refuses, with {"status":"error","message":...} in the
       body. Reading the status code alone is how a refused gift used to be reported as sent, which
       is the app lying about money. The status field is the truth. */
    final body = r['body'] is Map ? Map<String, dynamic>.from(r['body'] as Map) : <String, dynamic>{};
    final status = body['status']?.toString() ?? '';
    final data = body['data'] is Map ? Map<String, dynamic>.from(body['data'] as Map) : <String, dynamic>{};
    if (r['statusCode'] != 200 || status == 'error') {
      final msg = body['message']?.toString() ?? '';
      setState(() {
        _err = msg.contains('||NO_PIN')
            ? tr('Set your wallet PIN first')
            : (msg.isNotEmpty ? msg : adsErrorText(r));
        _sentNote = '';
      });
      /* the sheet stays open and the gift stays picked: he tops up and presses again from here */
      return;
    }
    final sent = _picked;
    if (sent != null) widget.onSent?.call(sent);
    final fresh = await _refreshWallet(data);
    if (!mounted) return;
    setState(() {
      _err = null;
      _walletLabel = fresh;
      final charged = _s(data['price_formatted']);
      _sentNote = charged.isEmpty ? tr('Gift sent') : '${tr('Gift sent')} - $charged';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const SizedBox(
          height: 240, child: Center(child: CircularProgressIndicator()));
    }
    if (_failed) {
      return SizedBox(
        height: 200,
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr('Gifts are not available right now.')),
            TextButton(
                key: const Key('gifts_retry'),
                onPressed: _load,
                child: Text(tr('Retry'))),
          ]),
        ),
      );
    }
    if (!_canSend) {
      return SizedBox(
          height: 160,
          child: Center(child: Text(tr('You cannot send gifts right now.'))));
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Text(tr('Choose a gift'),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const Spacer(),
              Text(
                  '${tr('Balance')}: ${_walletLabel.isNotEmpty ? _walletLabel : '-'}',
                  key: const Key('gifts_viewer_points')),
            ]),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              children: [
                for (final g in _gifts)
                  InkWell(
                    key: Key('gift_${_s(g['gift_id'])}'),
                    onTap: () => setState(() => _picked = g),
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(
                          width: 2,
                          color: _picked == g
                              ? Theme.of(context).colorScheme.primary
                              : Colors.transparent,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      padding: const EdgeInsets.all(4),
                      child: Column(children: [
                        Expanded(
                          child: giftImageUrl(g['image']).isEmpty
                              ? const Icon(Icons.card_giftcard, size: 40)
                              : CachedNetworkImage(
                                  imageUrl: giftImageUrl(g['image']),
                                  fit: BoxFit.contain,
                                  placeholder: (_, __) => const Icon(
                                      Icons.card_giftcard,
                                      size: 40),
                                  errorWidget: (_, __, ___) => const Icon(
                                      Icons.card_giftcard,
                                      size: 40),
                                ),
                        ),
                        /* the site's own money string, printed by the site: one formatter, not two.
                           The charge path is untouched: this is what the sheet shows. */
                        Text(
                            _s(g['price_formatted']).isNotEmpty
                                ? _s(g['price_formatted'])
                                : _priceOf(g),
                            key: Key('gift_price_${_s(g['id'])}'),
                            style: const TextStyle(fontSize: 12)),
                      ]),
                    ),
                  ),
              ],
            ),
            if (_sentNote.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_sentNote,
                      key: const Key('gift_sent_note'),
                      style: TextStyle(color: Theme.of(context).colorScheme.primary))),
            pinField(_pin, key: const Key('gift_pin')),
            if (_err != null)
              Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_err!,
                      style:
                          TextStyle(color: Theme.of(context).colorScheme.error))),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('gift_go'),
              onPressed: _busy || _picked == null ? null : _send,
              child: Text(_busy ? tr('Sending...') : tr('Send gift')),
            ),
          ]),
    );
  }
}

/// The viewer's own received gifts (GET feed/gifts/received), paged by offset.
class ReceivedGiftsScreen extends StatefulWidget {
  final Future<Map<String, dynamic>> Function(String, Map<String, String>)?
      fetcher;
  const ReceivedGiftsScreen({super.key, this.fetcher});
  @override
  State<ReceivedGiftsScreen> createState() => ReceivedGiftsScreenState();
}

class ReceivedGiftsScreenState extends State<ReceivedGiftsScreen> {
  final _items = <Map>[];
  bool _loading = true, _failed = false, _hasMore = false, _more = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    setState(() {
      if (more) {
        _more = true;
      } else {
        _loading = true;
      }
      _failed = false;
    });
    try {
      final r = await (widget.fetcher ?? giftsReceivedFetcher)(
          'feed/gifts/received', {'offset': '${_items.length}'});
      if (!mounted) return;
      final b = r['body'];
      final d = r['statusCode'] == 200 && b is Map ? b['data'] : null;
      if (d is! List) {
        setState(() {
          _loading = false;
          _more = false;
          _failed = true;
        });
        return;
      }
      setState(() {
        _items.addAll(d.whereType<Map>());
        _hasMore = _on((b as Map)['has_more']);
        _loading = false;
        _more = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _more = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Gifts received'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(tr('Could not load')),
                  TextButton(
                      key: const Key('gifts_received_retry'),
                      onPressed: _load,
                      child: Text(tr('Retry'))),
                ]))
              : ListView(padding: const EdgeInsets.all(8), children: [
                  if (_items.isEmpty)
                    Padding(
                        padding: const EdgeInsets.only(top: 120),
                        child: Center(child: Text(tr('No gifts yet.')))),
                  for (final g in _items)
                    ListTile(
                      key: Key('gift_received_${_s(g['id'])}'),
                      leading: SizedBox(
                        width: 48,
                        height: 48,
                        child: giftImageUrl(g['image']).isEmpty
                            ? const Icon(Icons.card_giftcard)
                            : CachedNetworkImage(
                                imageUrl: giftImageUrl(g['image']),
                                fit: BoxFit.contain,
                                errorWidget: (_, __, ___) =>
                                    const Icon(Icons.card_giftcard),
                              ),
                      ),
                      title: Text(_s(g['user_fullname']).isEmpty
                          ? _s(g['user_name'])
                          : _s(g['user_fullname'])),
                      subtitle: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                            '+${_plain(_n(g['points']))} ${tr('points')}',
                            textDirection: ui.TextDirection.ltr),
                      ),
                    ),
                  if (_hasMore)
                    Center(
                      child: _more
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: CircularProgressIndicator())
                          : TextButton(
                              key: const Key('gifts_received_more'),
                              onPressed: () => _load(more: true),
                              child: Text(tr('Load more'))),
                    ),
                ]),
    );
  }
}
