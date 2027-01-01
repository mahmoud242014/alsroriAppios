import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../utilities/functions.dart' show getGUID;
import '../../utilities/live_api.dart';
import '../../utilities/live_gift_send.dart';
import '../../utilities/gift_attempt_store.dart';
import '../../utilities/gift_pin.dart';
import '../../utilities/money_text.dart';
import '../../widgets/gift_pin_prompt.dart';

/// The gift sheet inside a live room.
///
/// It sends through [LiveGiftSender], which sends once and reports the site's own answer. What the
/// sheet does with that answer is the point:
///
/// * a refusal is shown in the site's words, the sheet stays open, and the gift he picked stays
///   picked - so he can top up and press it again without starting over.
/// * a success refreshes the balance from the site, so the number he is looking at is the number he
///   has.
/// * an unsettled send locks the sheet until it is settled. Nothing here offers a second purchase.
class LiveGiftSheet extends StatefulWidget {
  const LiveGiftSheet({
    this.targetUid = '',
    super.key,
    required this.postId,
    required this.gifts,
    this.balanceText = '',
    this.balanceRaw,
    this.onSent,
    this.senderFor,
    this.walletRefresh,
    this.attemptStore,
    this.accountMarker,
    this.initialGiftId = '',
    this.siteRecentIds = const [],
    this.recentRead,
    this.recentWrite,
  });

  final String postId;

  /// Whose tile the gift is for. Empty means the room's host, which is what the site does
  /// when no tile is selected.
  final String targetUid;
  final List<LiveGift> gifts;
  final String balanceText;

  /// The wallet's raw number, used only to tell "the money left" from "it did not" when an answer
  /// never arrives. Never used to compute a charge.
  final double? balanceRaw;

  final void Function(LiveGift gift)? onSent;

  /// Test seams: one sender per gift (handed the event id it must send), and a way to re-read the
  /// wallet.
  final GiftSendPort Function(LiveGift gift, String eventId, String walletPin)?
      senderFor;
  final Future<({double raw, String text})> Function()? walletRefresh;

  /// Where an unsettled attempt's key is kept, and the account/session marker it is kept under. Both
  /// are seams: the default is the app's own store and whoever is signed in.
  final GiftAttemptStore? attemptStore;
  final Future<String> Function()? accountMarker;

  /// The gift a quick chip already pointed at: the sheet opens with it picked, so a tap on a chip
  /// leads to one press to send rather than a second search through the list.
  final String initialGiftId;

  /// The gifts this person actually sends, and where that list is kept. The site hands out no
  /// usage list, so the frequent row is built from real sends on this device; with no history it
  /// draws nothing rather than a row of guesses. Both are seams so a test can seed a history.
  /// The site's own most-sent list for this account, when it sends one. The reference's row
  /// follows the account, not the phone, so this wins whenever it is non-empty; the device
  /// history is only the fallback while the site sends nothing.
  final List<String> siteRecentIds;

  final Future<List<String>> Function()? recentRead;
  final Future<void> Function(List<String>)? recentWrite;

  @override
  State<LiveGiftSheet> createState() => LiveGiftSheetState();
}

class LiveGiftSheetState extends State<LiveGiftSheet> {
  late String _balance;
  double? _balanceRaw;
  @override
  void initState() {
    super.initState();
    _readRecent().then((ids) {
      if (mounted && ids.isNotEmpty) setState(() => _recent = ids);
    });
    _readHidden().then((ids) {
      if (mounted && ids.isNotEmpty) setState(() => _hidden = ids);
    });
    _balance = widget.balanceText;
    _balanceRaw = widget.balanceRaw;
    /* the number he reads before choosing a gift has to be the site's current one, not whatever
       the screen that opened this sheet last saw: a stale balance is how he picks a gift he
       cannot pay for. The seeded value stands until the answer lands. */
    _refreshWallet(fallback: _balance).then((now) {
      if (mounted && now.isNotEmpty && now != _balance) setState(() => _balance = now);
    });
    if (widget.initialGiftId.isNotEmpty) {
      for (final g in widget.gifts) {
        if (g.id == widget.initialGiftId) {
          _picked = g;
          break;
        }
      }
    }
  }

  LiveGift? _picked;

  /// Gift ids this person sent, most recent first. Kept on the device: an invented «frequent» row
  /// would tell him he sends gifts he has never sent.
  List<String> _recent = const [];
  bool _editingRecent = false;

  static const _recentKey = 'live_gift_recent';

  Future<List<String>> _readRecent() async {
    try {
      final read = widget.recentRead;
      if (read != null) return read();
      final prefs = await SharedPreferences.getInstance();
      return prefs.getStringList(_recentKey) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  static const _hiddenKey = 'live_gift_hidden';

  Future<List<String>> _readHidden() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getStringList(_hiddenKey) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _writeHidden(List<String> ids) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_hiddenKey, ids);
    } catch (_) {}
  }

  Future<void> _writeRecent(List<String> ids) async {
    try {
      final write = widget.recentWrite;
      if (write != null) return write(ids);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_recentKey, ids);
    } catch (_) {/* a history that cannot be written costs the row, never the send */}
  }

  /// The recent ids that this room's catalogue actually carries, newest first.
  /// The gifts the row would carry, hidden ones included, while Edit is open.
  List<LiveGift> get _editableRecent {
    final ids = widget.siteRecentIds.isNotEmpty ? widget.siteRecentIds : _recent;
    final out = <LiveGift>[];
    for (final id in ids) {
      for (final g in widget.gifts) {
        if (g.id == id && !out.any((x) => x.id == id)) out.add(g);
      }
    }
    return out;
  }

  /// Gifts hidden on this device. Hiding is a local preference: the ordering always comes from
  /// whichever list is used, the site's when it sends one.
  List<String> _hidden = const [];

  List<LiveGift> get _recentGifts {
    final ids = (widget.siteRecentIds.isNotEmpty ? widget.siteRecentIds : _recent)
        .where((id) => !_hidden.contains(id))
        .toList();
    final out = <LiveGift>[];
    for (final id in ids) {
      for (final g in widget.gifts) {
        if (g.id == id && !out.any((x) => x.id == id)) out.add(g);
      }
    }
    return out;
  }

  Future<void> _remember(LiveGift gift) async {
    final next = [gift.id, ..._recent.where((id) => id != gift.id)].take(8).toList();
    setState(() => _recent = next);
    await _writeRecent(next);
  }

  String get _scope => 'live:${widget.postId}';

  /// One key per gift per action: generated on the first attempt, reused only when he presses the
  /// same gift again, so the site can claim it and refuse to charge twice.
  String _eventId = '';
  String _eventKey = '';

  bool _busy = false;
  bool _locked = false;
  String _notice = '';
  bool _noticeIsError = false;
  String _sentNote = '';

  Future<void> _send(LiveGift gift, {String pin = ''}) async {
    if (_busy || _locked) return;
    setState(() {
      _busy = true;
      _picked = gift;
      _notice = '';
      _noticeIsError = false;
      _sentNote = '';
    });
    /* An attempt that was never settled keeps its key, even across a closed and reopened sheet: a
       fresh key would be a second charge for the same tap. */
    final store = widget.attemptStore ?? giftAttemptStore;
    /* A paid send needs a recovery slot before it goes out: if the account or the storage cannot be
       resolved, the honest answer is that nothing was sent, not a gift that may have charged twice. */
    String marker = '';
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
        _notice =
            tr('Sign in again before sending a gift. Nothing was charged.');
        _noticeIsError = true;
      });
      return;
    }
    final slot =
        giftAttemptSlot(account: marker, scope: _scope, giftId: gift.id);
    Map<String, String> unresolved;
    try {
      unresolved = await store.unresolved(marker, _scope);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = tr(
            'Could not check the unconfirmed gifts in this room. Nothing was charged.');
        _noticeIsError = true;
      });
      return;
    }
    final other = unresolved.keys.where((g) => g != gift.id).toList();
    if (other.isNotEmpty) {
      /* another gift here is still unconfirmed: it is never silently replaced by a new attempt */
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = tr(
            'Another gift here is still unconfirmed. Send that one again or check your wallet first. Nothing was charged for this one.');
        _noticeIsError = true;
      });
      return;
    }
    if (_eventId.isEmpty || _eventKey != gift.id) {
      _eventId = unresolved[gift.id] ?? getGUID();
      _eventKey = gift.id;
    }
    try {
      if (!await store.remember(slot, _eventId)) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _notice = tr(
              'Another gift here is still unconfirmed. Check your wallet first. Nothing was charged for this one.');
          _noticeIsError = true;
        });
        return;
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = tr(
            'Could not save the recovery key for this gift. Nothing was charged.');
        _noticeIsError = true;
      });
      return;
    }
    final sender = widget.senderFor?.call(gift, _eventId, pin) ??
        LiveGiftSender(
            postId: widget.postId,
            giftId: gift.id,
            targetUid: widget.targetUid,
            eventId: _eventId,
            walletPin: pin);
    final result = await sender.send(balanceBefore: _balanceRaw);
    if (!mounted) return;

    switch (result.outcome) {
      case GiftSendOutcome.sent:
        try {
          await store.forget(slot);
        } catch (_) {
          /* the gift is sent; a key that cannot be cleared is not worth a second message */
        }
        await _remember(gift);
        final refreshed = await _refreshWallet(fallback: result.balanceText);
        if (!mounted) return;
        setState(() {
          _busy = false;
          _balance = refreshed;
          _notice = '';
          /* the site's own numbers: which gift, what it charged, and the balance it now holds */
          final parts = <String>[
            tr('Gift sent'),
            if (result.giftName.isNotEmpty) result.giftName,
            if (result.chargedText.isNotEmpty) result.chargedText,
            if (refreshed.isNotEmpty) '${tr('Your balance')}: $refreshed',
          ];
          _sentNote = parts.join(' · ');
        });
        widget.onSent?.call(gift);
        break;
      case GiftSendOutcome.inFlight:
        /* the key stays: this attempt is not settled, and nothing is resent on its own */
        setState(() {
          _busy = false;
          _notice = result.message.isEmpty
              ? tr(
                  'The site is still processing this gift. Check your wallet before trying again.')
              : result.message;
          _noticeIsError = true;
        });
        break;
      case GiftSendOutcome.refused:
        final challenge = result.pinChallenge;
        if (challenge == null && result.definitive) {
          try {
            await store.forget(slot);
          } catch (_) {
            /* keep it: a key is only released when the site said nothing was debited */
          }
        }
        if (challenge != null && challenge.kind == GiftPinKind.noPin) {
          /* the account has no wallet PIN at all: a retry sheet would be a lie */
          setState(() {
            _busy = false;
            _notice = challenge.message.isEmpty
                ? tr('Set a wallet PIN in wallet settings first.')
                : challenge.message;
            _noticeIsError = true;
          });
          break;
        }
        if (challenge != null) {
          await _askPinAndRetry(gift, challenge);
          return;
        }
        setState(() {
          _busy = false;
          _notice = result.message.isEmpty
              ? tr('The gift was not sent.')
              : result.message;
          _noticeIsError = true;
          if (result.balanceText.isNotEmpty) _balance = result.balanceText;
        });
        break;
      case GiftSendOutcome.notSent:
        setState(() {
          _busy = false;
          _notice = result.message.isEmpty
              ? tr('The gift was not sent.')
              : result.message;
          _noticeIsError = true;
          if (result.balanceText.isNotEmpty) _balance = result.balanceText;
        });
        break;
      case GiftSendOutcome.unknown:
        setState(() {
          _busy = false;
          _locked = true;
          _notice = result.message.isEmpty
              ? tr(
                  'The site did not answer. Check your balance before sending again.')
              : result.message;
          _noticeIsError = true;
        });
        break;
    }
  }

  /// The site asked for the wallet PIN for this room. Ask once, then send the same attempt again
  /// with it: same event id, so a room can never be charged twice for one gift.
  Future<void> _askPinAndRetry(
      LiveGift gift, GiftPinChallenge challenge) async {
    setState(() {
      _busy = false;
      _notice = '';
      _noticeIsError = false;
    });
    final pin = await showGiftPinPrompt(context, challenge: challenge);
    if (!mounted || pin == null) return;
    await _send(gift, pin: pin);
  }

  /// The balance after a send comes from the site, not from arithmetic here.
  Future<String> _refreshWallet({String fallback = ''}) async {
    try {
      final read = widget.walletRefresh;
      final now = read != null ? await read() : await _siteWallet();
      _balanceRaw = now.raw;
      if (now.text.isNotEmpty) return now.text;
    } catch (_) {
      /* the answer's own balance is better than a stale number, and better than nothing */
    }
    return fallback.isNotEmpty ? fallback : _balance;
  }

  static Future<({double raw, String text})> _siteWallet() async {
    final (_, wallet, _, _) = await LiveApi.gifts();
    final raw = wallet['balance'] ?? wallet['wallet_balance'];
    final text = (wallet['balance_formatted'] ??
            wallet['wallet_balance_formatted'] ??
            raw ??
            '')
        .toString();
    return (
      raw: raw is num ? raw.toDouble() : double.tryParse('$raw') ?? 0,
      /* the site sends the balance wrapped in a span, and the screen prints it as it is */
      text: moneyIsolated(text)
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final picked = _picked;
    String price(LiveGift g) => g.priceFormatted.isNotEmpty
        ? moneyIsolated(g.priceFormatted)
        : moneyAmount('${g.price}');
    return SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(tr('Gifts'),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              Text(
                '${tr('Balance')}: ${_balance.isEmpty ? '-' : _balance}',
                key: const ValueKey('live_gift_balance'),
              ),
            ],
          ),
        ),
        if (_notice.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: Text(
              _notice,
              key: const ValueKey('live_gift_notice'),
              style: TextStyle(
                  color: _noticeIsError ? theme.colorScheme.error : theme.colorScheme.primary),
            ),
          ),
        if (_sentNote.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: Text(_sentNote,
                key: const ValueKey('live_gift_sent'),
                style: TextStyle(color: theme.colorScheme.primary)),
          ),
        /* the reference's frequent row: what he actually sends, with Edit to take one off */
        if (_recentGifts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 2),
            child: Row(children: [
              Text(tr('Frequently sent'),
                  style: const TextStyle(color: Color(0xFF8A8D91), fontSize: 11)),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 34,
                  child: ListView.separated(
                    key: const ValueKey('live_gift_recent'),
                    scrollDirection: Axis.horizontal,
                    itemCount: _editingRecent ? _editableRecent.length : _recentGifts.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (context, i) {
                      final g = (_editingRecent ? _editableRecent : _recentGifts)[i];
                      return GestureDetector(
                        key: ValueKey('live_gift_recent_${g.id}'),
                        onTap: _editingRecent
                            ? () async {
                                final next = _hidden.contains(g.id)
                                    ? _hidden.where((id) => id != g.id).toList()
                                    : [..._hidden, g.id];
                                setState(() => _hidden = next);
                                await _writeHidden(next);
                              }
                            : () => setState(() => _picked = g),
                        child: Opacity(
                          opacity: _hidden.contains(g.id) ? 0.45 : 1,
                          child: Container(
                          padding: const EdgeInsetsDirectional.fromSTEB(8, 0, 8, 0),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _picked?.id == g.id
                                ? const Color(0xFF3A1220)
                                : const Color(0xFF1B2029),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                                color: _picked?.id == g.id
                                    ? const Color(0xFFFF2D6E)
                                    : const Color(0xFF2A3340)),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Text(g.name,
                                style: const TextStyle(color: Colors.white, fontSize: 11)),
                            if (_editingRecent) ...[
                              const SizedBox(width: 4),
                              Icon(_hidden.contains(g.id) ? Icons.add : Icons.close,
                                  size: 12,
                                  color: _hidden.contains(g.id)
                                      ? const Color(0xFF5E72E4)
                                      : const Color(0xFFFF2D6E)),
                            ],
                          ]),
                        )),
                      );
                    },
                  ),
                ),
              ),
              TextButton(
                key: const ValueKey('live_gift_recent_edit'),
                onPressed: () => setState(() => _editingRecent = !_editingRecent),
                child: Text(tr(_editingRecent ? 'Done' : 'Edit'),
                    style: const TextStyle(color: Color(0xFF5E72E4), fontSize: 12)),
              ),
            ]),
          ),
        /* the reference's grid: four to a row, the gift over its name and its coin price. A tap
           picks the gift; the row under the grid turns into Send, so a tap never charges twice
           by accident. */
        Flexible(
          child: GridView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 0.78,
            ),
            itemCount: widget.gifts.length,
            itemBuilder: (context, i) {
              final g = widget.gifts[i];
              final on = picked?.id == g.id;
              return GestureDetector(
                key: ValueKey('live_gift_${g.id}'),
                onTap: (_locked || _busy)
                    ? null
                    : () => setState(() {
                          _picked = g;
                          _notice = '';
                          _noticeIsError = false;
                        }),
                child: Container(
                  decoration: BoxDecoration(
                    color: on ? const Color(0xFF3A1220) : const Color(0xFF1B2029),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: on ? const Color(0xFFFF2D6E) : const Color(0xFF2A3340),
                        width: on ? 1.5 : 1),
                  ),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    if (g.image.isEmpty)
                      const Icon(Icons.card_giftcard, color: Color(0xFFF5B942), size: 26)
                    else
                      Image.network(g.image,
                          width: 30,
                          height: 30,
                          errorBuilder: (_, __, ___) =>
                              const Icon(Icons.card_giftcard, color: Color(0xFFF5B942), size: 26)),
                    const SizedBox(height: 5),
                    Text(g.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 11)),
                    const SizedBox(height: 2),
                    Text(price(g),
                        style: const TextStyle(color: Color(0xFFF5B942), fontSize: 10)),
                  ]),
                ),
              );
            },
          ),
        ),
        /* the selected cell turns this row into Send, with what is about to be spent on it */
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
          child: Row(children: [
            Expanded(
              child: Text(
                picked == null ? tr('Pick a gift') : '${picked.name} · ${price(picked)}',
                key: const ValueKey('live_gift_picked'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: picked == null ? const Color(0xFF8A8D91) : Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 10),
            FilledButton(
              key: const ValueKey('live_gift_send'),
              onPressed: (picked == null || _busy || _locked) ? null : () => _send(picked),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF2D6E),
                disabledBackgroundColor: const Color(0xFF2A3340),
                minimumSize: const Size(96, 42),
              ),
              child: _busy
                  ? const SizedBox(
                      width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(tr('Send')),
            ),
          ]),
        ),
      ]),
    );
  }
}
