import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/call_gift_route.dart';
import '../../utilities/call_gift_send.dart';
import '../../utilities/gift_attempt_store.dart';
import '../../utilities/gift_pin.dart';
import '../../widgets/gift_pin_prompt.dart';
import '../feed/money_gifts.dart' show giftsFetcher;
import '../../utilities/functions.dart';

/// The gift sheet for a call that is on the dedicated call route.
///
/// It is only ever opened when the server said it has that route; otherwise the call screen keeps
/// its existing sheet, untouched. Once a send has gone out from here there is no falling back: an
/// unknown answer is shown as unknown and the key stays, so the next attempt is the same charge
/// rather than a second one.
class CallGiftSheet extends StatefulWidget {
  const CallGiftSheet({
    super.key,
    required this.callId,
    required this.peerName,
    this.onSent,
    this.attemptStore,
    this.accountMarker,
    this.transport,
    this.catalog,
  });

  final String callId;
  final String peerName;
  final void Function(Map<String, dynamic> gift)? onSent;

  /// Seams, so the whole path can be driven without a network or a device.
  final GiftAttemptStore? attemptStore;
  final Future<String> Function()? accountMarker;
  final CallGiftTransport? transport;
  final Future<Map<String, dynamic>> Function(String path)? catalog;

  @override
  State<CallGiftSheet> createState() => _CallGiftSheetState();
}

class _CallGiftSheetState extends State<CallGiftSheet> {
  List<Map<String, dynamic>> _gifts = const [];
  bool _loading = true;
  bool _failed = false;
  bool _busy = false;
  String _notice = '';
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String get _scope => 'call:${widget.callId}';

  Future<void> _load() async {
    try {
      final r = await (widget.catalog ?? giftsFetcher)('feed/gifts');
      final d = r['statusCode'] == 200 && r['body'] is Map ? (r['body'] as Map)['data'] : null;
      final list = d is Map ? (d['gifts'] as List? ?? const []) : const [];
      if (!mounted) return;
      setState(() {
        _gifts = list
            .whereType<Map>()
            .map((g) => Map<String, dynamic>.from(g))
            .toList();
        _loading = false;
        _failed = _gifts.isEmpty;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _send(Map<String, dynamic> gift, {String pin = ''}) async {
    if (_busy) return;
    final giftId = '${gift['gift_id'] ?? gift['id'] ?? ''}';
    if (giftId.isEmpty) return;
    setState(() {
      _busy = true;
      _notice = '';
      _error = false;
    });
    final store = widget.attemptStore ?? giftAttemptStore;
    var marker = '';
    try {
      marker = await (widget.accountMarker ?? giftAttemptAccountMarker)()
          .timeout(const Duration(seconds: 3), onTimeout: () => '');
    } catch (_) {
      marker = '';
    }
    if (marker.isEmpty) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = true;
        _notice = tr('Sign in again before sending a gift. Nothing was charged.');
      });
      return;
    }
    final slot = giftAttemptSlot(account: marker, scope: _scope, giftId: giftId);
    Map<String, String> unresolved;
    try {
      unresolved = await store.unresolved(marker, _scope);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = true;
        _notice = tr('Could not check the unconfirmed gifts in this call. Nothing was charged.');
      });
      return;
    }
    if (unresolved.keys.any((g) => g != giftId)) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = true;
        _notice = tr('Another gift in this call is still unconfirmed. Check your wallet first. Nothing was charged for this one.');
      });
      return;
    }
    final eventId = unresolved[giftId] ?? 'cg_${DateTime.now().microsecondsSinceEpoch}';
    try {
      if (!await store.remember(slot, eventId)) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = true;
          _notice = tr('Another gift in this call is still unconfirmed. Check your wallet first.');
        });
        return;
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = true;
        _notice = tr('Could not save the recovery key for this gift. Nothing was charged.');
      });
      return;
    }

    final result = await CallGiftRoute.send(
      callId: widget.callId,
      giftId: giftId,
      eventId: eventId,
      walletPin: pin,
      transport: widget.transport,
    );
    if (!mounted) return;

    final challenge = CallGiftRoute.pinAsked(result);
    if (challenge != null && challenge.kind != GiftPinKind.noPin) {
      setState(() => _busy = false);
      final entered = await showGiftPinPrompt(context, challenge: challenge);
      if (!mounted || entered == null) return;
      await _send(gift, pin: entered);
      return;
    }

    switch (result.outcome) {
      case CallGiftOutcome.sent:
        try {
          await store.forget(slot);
        } catch (_) {
          /* sent is sent; a key that cannot be cleared is not worth another message */
        }
        if (!mounted) return;
        setState(() {
          _busy = false;
          _notice = [
            tr('Gift sent'),
            if (result.giftName.isNotEmpty) result.giftName,
            if (result.chargedText.isNotEmpty) result.chargedText,
            if (result.balanceText.isNotEmpty) '${tr('Your balance')}: ${result.balanceText}',
          ].join(' · ');
        });
        widget.onSent?.call(gift);
        break;
      case CallGiftOutcome.refused:
        if (result.definitive) {
          try {
            await store.forget(slot);
          } catch (_) {
            /* keep it: only a settled attempt is released */
          }
        }
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = true;
          _notice = result.message.isEmpty ? tr('The gift was not sent.') : result.message;
        });
        break;
      case CallGiftOutcome.notSent:
      case CallGiftOutcome.inFlight:
      case CallGiftOutcome.unknown:
        /* the key stays: this attempt is not settled, and nothing is resent or re-routed */
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = true;
          _notice = result.message.isEmpty
              ? tr('The site did not answer. Check your wallet before trying again.')
              : result.message;
        });
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 10, 14, 14 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${tr('Send a gift to')} ${widget.peerName}',
              style: theme.textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
          if (_loading) const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
          if (_failed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(tr('Gifts are not available right now.'),
                  key: const ValueKey('call_gift_unavailable')),
            ),
          if (_notice.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_notice,
                  key: const ValueKey('call_gift_notice'),
                  style: TextStyle(color: _error ? theme.colorScheme.error : null)),
            ),
          if (_gifts.isNotEmpty)
            Flexible(
              child: SingleChildScrollView(
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final g in _gifts)
                    OutlinedButton(
                      key: ValueKey('call_gift_${g['gift_id'] ?? g['id']}'),
                      onPressed: _busy ? null : () => _send(g),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(cleanServerText('${g['name'] ?? g['title'] ?? ''}')),
                        Text(cleanServerText('${g['price_formatted'] ?? g['price'] ?? ''}'),
                            style: theme.textTheme.bodySmall),
                      ]),
                    ),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}
