import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import 'wallet_actions.dart' show normalizePin, validPin, pinField;

/// Tips are built and shown. The profile button needs the server flag
/// (GET feed/money/status tips_app_enabled and tips_enabled) AND this release switch.
/// The owner asked for Review and Tip on app posts on the evening of 8 Dec, which
/// replaced the earlier "tips stay hidden" instruction, so the switch is on.
const bool kTipsUiReleased = true;

/// Replaceable in tests. Reads and the one write of the tip flow.
Future<Map<String, dynamic>> Function(String endpoint, {String method, Map<String, dynamic>? body}) tipsApi =
    (endpoint, {method = 'GET', body}) => sendAPIRequest(endpoint, method: method, body: body);

Duration tipsTimeout = const Duration(seconds: 20);

/// Tip a user: GET feed/tips/status (min, max, pin_set), then POST feed/tip/send
/// {user_id, amount, wallet_pin, event_id}. Money moves right away. One event_id per tip,
/// reused only on the user's explicit retry of the same user and amount. Never auto-resends.
class TipSheet extends StatefulWidget {
  final Map to;
  const TipSheet({super.key, required this.to});
  @override
  State<TipSheet> createState() => _TipSheetState();
}

class _TipSheetState extends State<TipSheet> {
  final _amount = TextEditingController();
  final _pin = TextEditingController();
  num _min = 0, _max = 0;
  bool _ready = false, _busy = false, _pinSet = false, _off = false;
  String? _err;
  String? _eventId, _eventKey;

  @override
  void initState() {
    super.initState();
    _status();
  }

  Future<void> _status() async {
    try {
      final r = await tipsApi('feed/tips/status');
      final b = r['body'];
      final d = b is Map ? b['data'] : null;
      if (r['statusCode'] == 200 && d is Map && (d['tips_app_enabled'] == true || d['tips_app_enabled'] == 1) && (d['tips_enabled'] == true || d['tips_enabled'] == 1)) {
        _min = num.tryParse('${d['min']}') ?? 0;
        _max = num.tryParse('${d['max']}') ?? 0;
        _pinSet = d['pin_set'] == true || d['pin_set'] == 1;
        _ready = true;
      } else {
        _off = true;
      }
    } catch (_) {
      _off = true; /* unreadable counts as closed */
    }
    if (mounted) setState(() {});
  }

  String get _name {
    final t = widget.to;
    final f = '${t['user_fullname'] ?? ''}';
    return f.isEmpty ? '${t['user_name'] ?? ''}' : f;
  }

  Future<void> _send() async {
    if (_busy || !_ready) return;
    final a = num.tryParse(_amount.text.trim().replaceAll(',', '.'));
    if (a == null || a <= 0) return setState(() => _err = tr('You must enter valid amount of money'));
    if (a < _min) return setState(() => _err = '${tr('Minimum tip')}: $_min');
    if (_max > 0 && a > _max) return setState(() => _err = '${tr('Maximum tip')}: $_max');
    if (!_pinSet) return setState(() => _err = tr('Set your wallet PIN on the site first'));
    if (!validPin(_pin.text)) return setState(() => _err = tr('Please enter your 8-digit PIN code to authorize this transaction'));
    setState(() => _err = null);
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Confirm')),
        content: Text(tr('Tip {} to {}? It leaves your wallet right away and the app cannot take it back.').replaceFirst('{}', '$a').replaceFirst('{}', _name)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          TextButton(key: const Key('tip_confirm'), onPressed: () => Navigator.pop(c, true), child: Text(tr('Send'))),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    final key = '${widget.to['user_id']}|$a';
    if (_eventId == null || _eventKey != key) {
      _eventId = getGUID();
      _eventKey = key;
    }
    String? err;
    var done = false;
    try {
      final r = await tipsApi('feed/tip/send', method: 'POST', body: {
        'user_id': '${widget.to['user_id']}',
        'amount': '$a',
        'wallet_pin': normalizePin(_pin.text),
        'event_id': _eventId,
      }).timeout(tipsTimeout);
      final b = r['body'];
      final c = r['statusCode'];
      if (c == 200 && b is Map && '${b['message'] ?? ''}'.contains('||NO_PIN')) {
        err = tr('Set your wallet PIN on the site first');
        _eventId = null;
      } else if (c == 200 && b is Map && b['status'] == 'success') {
        done = true;
      } else if (c is int && c >= 400 && c < 500 && b is Map && b['message'] != null) {
        final m = '${b['message']}';
        /* the site's "||NO_PIN" marker means this account has no wallet PIN yet. It is not a
           failure to retry: the PIN has to be set on the site first. */
        err = m.contains('||NO_PIN') ? tr('Set your wallet PIN on the site first') : m;
        _eventId = null; /* refused: nothing was sent */
      } else {
        err = tr('Could not confirm the tip. Check your wallet before trying again. Tap send to retry, it will not be sent twice.');
      }
    } catch (_) {
      err = tr('Could not confirm the tip. Check your wallet before trying again. Tap send to retry, it will not be sent twice.');
    }
    if (!mounted) return;
    _pin.clear();
    if (done) {
      _eventId = null;
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _err = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${tr('Send a tip to')} $_name', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 8),
          if (_off) Text(tr('Tips are not available right now.'), key: const Key('tip_off')),
          if (!_ready && !_off) const LinearProgressIndicator(),
          if (_ready) ...[
            Text('${tr('Minimum tip')}: $_min  ·  ${tr('Maximum tip')}: $_max', style: const TextStyle(color: Colors.grey)),
            TextField(key: const Key('tip_amount'), controller: _amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('Amount'))),
            pinField(_pin, key: const Key('tip_pin')),
            if (_err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_err!, key: const Key('tip_err'), style: TextStyle(color: Theme.of(context).colorScheme.error))),
            const SizedBox(height: 12),
            FilledButton(key: const Key('tip_go'), onPressed: _busy ? null : _send, child: Text(_busy ? tr('Sending...') : tr('Review'))),
          ],
        ]),
      ),
    );
  }
}
