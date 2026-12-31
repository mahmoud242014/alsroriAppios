import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../utilities/functions.dart';
import 'ad_campaign_screens.dart' show AdsPost, defaultAdsPost, adsErrorText, capBlockedRefreshing, setWalletCaps, showUnavailable;
import 'money_gifts.dart' show MoneyStatus, moneyStatusFetcher;
import '../../utilities/money_sound.dart';
import '../../providers/user_provider.dart';
import '../../utilities/money_sound.dart' show showAlsroriWait, hideAlsroriWait;
import '../../utilities/pay_route.dart';
import '../../utilities/money_text.dart';

/// Wallet actions that exist on the site and that the app can run through the
/// feed module: send money to a user, and move earnings or points into the wallet.
/// Every action asks for a review and a confirmation first. The server runs the
/// site's own wallet rules (switches, limits, balances) inside one database
/// transaction and refuses an identical request repeated within a minute.

String _t(dynamic v) => v == null ? '' : v.toString();
double _n(dynamic v) => v is num ? v.toDouble() : (double.tryParse(_t(v)) ?? 0);

String walletSourceLabel(String source) {
  switch (source) {
    case 'points':
      return tr('Points');
    case 'affiliates':
      return tr('Affiliates');
    case 'market':
      return tr('Marketplace earnings');
    case 'funding':
      return tr('Funding earnings');
    case 'monetization':
      return tr('Monetization earnings');
  }
  return source;
}

/// Parses a typed amount. Returns null when it is not a positive number.
double? parseWalletAmount(String text) {
  final v = double.tryParse(text.trim().replaceAll(',', '.'));
  if (v == null || v <= 0 || v.isNaN || v.isInfinite) return null;
  return v;
}

/// Money text in the site's own currency symbol, taken from an already formatted sample.
/// The order is the site's: the amount, one non-breaking space, then the symbol («50.00 ج.م»).
String fmtMoney(String sample, double v) => moneyText(sample, v);

/// Points are a count; their money value follows the site's rate (points_per_currency points = 1 unit).
String pointsLine(Map s) {
  final pts = _n(s['points']), rate = _n(s['points_per_currency']);
  if (_t(s['source']) != 'points' || rate <= 0) return _t(s['balance_formatted']);
  return '${_plain(pts)} ${tr('points')} = ${_t(s['balance_formatted'])}';
}

String _plain(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

class WalletActions extends StatelessWidget {
  final Map<String, dynamic> data;
  final VoidCallback onChanged;
  final AdsPost post;
  /// GET feed/money/status transfers_app_enabled. Send UI stays hidden unless the flag is 1.
  final bool transfersAppEnabled;
  const WalletActions({super.key, required this.data, required this.onChanged, this.post = defaultAdsPost, this.transfersAppEnabled = false});

  @override
  Widget build(BuildContext context) {
    final transfer = data['transfer'] is Map ? data['transfer'] as Map : const {};
    final sources = ((data['convert_sources'] as List?) ?? const []).whereType<Map>().toList();
    final canSend = kWalletTransferEnabled && isTrue(transfer['enabled']) && transfersAppEnabled;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (canSend)
          FilledButton.icon(
            key: const Key('wallet_send'),
            icon: const Icon(Icons.send_rounded),
            label: Text(tr('Send money')),
            onPressed: () async {
              if (!isTrue(data['pin_set'])) {
                // site rule: sending money needs the wallet PIN, so setting it comes first
                final go = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                          key: const Key('pin_first_dialog'),
                          title: Text(tr('Set your wallet PIN first')),
                          content: Text(tr('Sending money needs your 8-digit wallet PIN. Set it now, then send.')),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
                            FilledButton(key: const Key('pin_first_go'), onPressed: () => Navigator.pop(c, true), child: Text(tr('Set wallet PIN'))),
                          ],
                        ));
                if (go == true && context.mounted) {
                  final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => WalletPinScreen(hasPin: false, post: post)));
                  if (ok == true) onChanged();
                }
                return;
              }
              if (await transferClosed()) {
                if (!context.mounted) return;
                await showUnavailable(context, 'transfer');
                return;
              }
              final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
                  builder: (_) => SendMoneyScreen(
                        maxLabel: _t(transfer['max_formatted']),
                        max: _n(transfer['max']),
                        balance: _n(data['balance']),
                        balanceLabel: _t(data['balance_formatted']),
                        post: post,
                      )));
              if (ok == true) onChanged();
            },
          ),
        OutlinedButton.icon(
          key: const Key('wallet_pin'),
          icon: const Icon(Icons.lock_outline),
          label: Text(isTrue(data['pin_set']) ? tr('Change wallet PIN') : tr('Set wallet PIN')),
          onPressed: () async {
            final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => WalletPinScreen(hasPin: isTrue(data['pin_set']), post: post)));
            if (ok == true) onChanged();
          },
        ),
      ]),
      for (final s in sources)
        if (_n(s['balance']) > 0)
          ListTile(
            key: Key('convert_${_t(s['source'])}'),
            contentPadding: EdgeInsets.zero,
            title: Text(walletSourceLabel(_t(s['source']))),
            subtitle: Align(alignment: AlignmentDirectional.centerStart, child: Text(pointsLine(s))),
            trailing: TextButton(
              onPressed: () async {
                final ok = await convertToWallet(context, s, post, pinSet: isTrue(data['pin_set']));
                if (ok == true) onChanged();
              },
              child: Text(tr('Add to wallet')),
            ),
          ),
    ]);
  }
}

/// Review, confirm, then move [source] into the wallet. Returns true on success.
Future<bool?> convertToWallet(BuildContext context, Map source, AdsPost post, {bool pinSet = true}) async {
  if (await capBlockedRefreshing('convert')) {
    if (!context.mounted) return null;
    await showUnavailable(context, 'convert');
    return null;
  }
  final needsPin = _t(source['source']) == 'points'; // site rule: PIN for points only
  final pinCtrl = TextEditingController();
  final max = _n(source['balance']);
  final ctrl = TextEditingController(text: _plain(double.parse(max.toStringAsFixed(2))));
  final name = walletSourceLabel(_t(source['source']));
  final amount = await showDialog<double>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(name),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
          key: const Key('convert_amount'),
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: tr('Amount in money'), helperText: '${tr('Available')}: ${pointsLine(source)}'),
        ),
        if (needsPin) pinField(pinCtrl, key: const Key('convert_pin')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
        TextButton(
          key: const Key('convert_review'),
          onPressed: () {
            final v = parseWalletAmount(ctrl.text);
            if (v == null || v > max + 0.000001) return;
            if (needsPin && !validPin(pinCtrl.text)) return;
            Navigator.pop(c, v);
          },
          child: Text(tr('Continue')),
        ),
      ],
    ),
  );
  if (amount == null || !context.mounted) return null;
  final sure = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(tr('Confirm')),
      content: Text(_t(source['source']) == 'points' && _n(source['points_per_currency']) > 0
          ? tr('Convert {} points ({} points = 1 unit) into {} in your wallet now? The points are deducted right away.')
              .replaceFirst('{}', _plain(amount * _n(source['points_per_currency'])))
              .replaceFirst('{}', _plain(_n(source['points_per_currency'])))
              .replaceFirst('{}', fmtMoney(_t(source['balance_formatted']), amount))
          : tr('Move {} from {} into your wallet now? This is done right away.').replaceFirst('{}', fmtMoney(_t(source['balance_formatted']), amount)).replaceFirst('{}', name)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
        TextButton(key: const Key('convert_confirm'), onPressed: () => Navigator.pop(c, true), child: Text(tr('Confirm'))),
      ],
    ),
  );
  if (sure != true || !context.mounted) return null;
  final r = await post('feed/wallet/convert', {'source': _t(source['source']), 'amount': _plain(amount), if (needsPin) 'wallet_pin': normalizePin(pinCtrl.text)});
  if (!context.mounted) return null;
  final ok = r['statusCode'] == 200;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? tr('Done') : adsErrorText(r))));
  return ok;
}

class SendMoneyScreen extends ConsumerStatefulWidget {
  final String maxLabel, balanceLabel;
  final double max, balance;
  final AdsPost post;
  final Future<List<Map>> Function(String query)? search;
  /// Pre-chosen recipient (send money from a user's profile). Still changeable.
  final Map? to;
  const SendMoneyScreen({super.key, required this.maxLabel, required this.max, required this.balance, required this.balanceLabel, this.post = defaultAdsPost, this.search, this.to});
  @override
  ConsumerState<SendMoneyScreen> createState() => _SendMoneyScreenState();
}

class _SendMoneyScreenState extends ConsumerState<SendMoneyScreen> {
  final _q = TextEditingController(), _amount = TextEditingController(), _pin = TextEditingController();
  List<Map> _found = [];
  Map? _to;
  bool _busy = false, _searching = false;
  String? _err;
  /* one event_id per send action: created on the first attempt, reused only when the user
     explicitly retries the same recipient+amount after a failure. Never auto-resend after an
     unknown outcome; the server answers replay:true when a retry lands twice. */
  String? _eventId;
  String _eventKey = '';

  @override
  void initState() {
    super.initState();
    _to = widget.to;
  }

  Future<List<Map>> _defaultSearch(String q) async {
    final r = await sendAPIRequest('chat/contacts', queryParameters: {'query': q, 'offset': '0'});
    final d = r['statusCode'] == 200 && r['body'] is Map ? r['body']['data'] : null;
    return d is List ? d.whereType<Map>().toList() : <Map>[];
  }

  Future<void> _doSearch() async {
    final q = _q.text.trim();
    if (q.isEmpty) return;
    setState(() => _searching = true);
    try {
      final f = await (widget.search ?? _defaultSearch)(q);
      if (mounted) setState(() => _found = f);
    } catch (_) {
      if (mounted) setState(() => _found = []);
    }
    if (mounted) setState(() => _searching = false);
  }

  String _name(Map u) => _t(u['user_fullname']).isEmpty ? _t(u['user_name']) : _t(u['user_fullname']);

  Future<void> _send() async {
    if (_busy) return;
    final amount = parseWalletAmount(_amount.text);
    if (_to == null) return setState(() => _err = tr('You must search for a user to send money to'));
    if (amount == null) return setState(() => _err = tr('You must enter valid amount of money'));
    if (!validPin(_pin.text)) return setState(() => _err = tr('Please enter your 8-digit PIN code to authorize this transaction'));
    if (amount > widget.balance + 0.000001) return setState(() => _err = tr('There is no enough credit in your wallet'));
    if (widget.max > 0 && amount > widget.max) return setState(() => _err = '${tr("You can't transfer more than")} ${widget.maxLabel}');
    setState(() => _err = null);
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Confirm')),
        content: Text(tr('Send {} to {}? It leaves your wallet right away and the app cannot take it back.').replaceFirst('{}', fmtMoney(widget.balanceLabel, amount)).replaceFirst('{}', _name(_to!))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          TextButton(key: const Key('send_confirm'), onPressed: () => Navigator.pop(c, true), child: Text(tr('Send'))),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    /* the site's branded waiting card, up from the tap until the server answers */
    showAlsroriWait(context, tr('Sending the transfer...'));
    final ekey = '${_t(_to!['user_id'])}|${_plain(amount)}';
    if (_eventId == null || _eventKey != ekey) {
      _eventId = getGUID();
      _eventKey = ekey;
    }
    Map<String, dynamic> r;
    try {
      r = await widget.post('feed/wallet/transfer', {'user_id': _t(_to!['user_id']), 'amount': _plain(amount), 'wallet_pin': normalizePin(_pin.text), 'event_id': _eventId!});
    } catch (_) {
      /* unknown outcome: no auto-resend; the user's explicit retry reuses the same event_id */
      r = const {'statusCode': 0, 'body': <String, dynamic>{}};
    }
    /* the card comes down on any answer, success, refusal or unknown, and never stays behind */
    hideAlsroriWait();
    if (!mounted) return;
    setState(() => _busy = false);
    if (r['statusCode'] == 200) {
      /* the chime belongs to a confirmed success only: nothing plays on a failure or an
         unknown outcome, and it obeys the phone's silent switch and the sound setting */
      await playMoneySent(enabled: soundsOn(ref.read(userProvider)));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Done'))));
      Navigator.of(context).pop(true);
    } else {
      setState(() => _err = adsErrorText(r));
    }
  }

  @override
  Widget build(BuildContext context) => !kWalletTransferEnabled
      ? const Scaffold(body: SizedBox.shrink())
      : Scaffold(
        appBar: AppBar(title: Text(tr('Send money'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text('${tr('Wallet balance')}: ${widget.balanceLabel}'),
          if (widget.max > 0) Text('${tr('Maximum per transfer')}: ${widget.maxLabel}', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          const SizedBox(height: 12),
          if (_to == null) ...[
            TextField(
              key: const Key('send_search'),
              controller: _q,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _doSearch(),
              decoration: InputDecoration(labelText: tr('Search for a user'), suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _doSearch)),
            ),
            if (_searching) const LinearProgressIndicator(),
            for (final u in _found)
              ListTile(
                key: Key('pick_${_t(u['user_id'])}'),
                title: Text(_name(u)),
                subtitle: Align(alignment: AlignmentDirectional.centerStart, child: Text('@${_t(u['user_name'])}', textDirection: ui.TextDirection.ltr)),
                onTap: () => setState(() => _to = u),
              ),
          ] else
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_name(_to!)),
              subtitle: Align(alignment: AlignmentDirectional.centerStart, child: Text('@${_t(_to!['user_name'])}', textDirection: ui.TextDirection.ltr)),
              trailing: TextButton(onPressed: () => setState(() => _to = null), child: Text(tr('Change'))),
            ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('send_amount'),
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('Amount')),
          ),
          pinField(_pin, key: const Key('send_pin')),
          if (_err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_err!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          const SizedBox(height: 16),
          FilledButton(key: const Key('send_go'), onPressed: _busy ? null : _send, child: Text(_busy ? tr('Sending...') : tr('Review'))),
        ]),
      );
}


/// Replaceable in tests.
Future<Map<String, dynamic>> Function(String path) walletGet =
    (path) => sendAPIRequest(path);

/// Send money from another user's profile: read the wallet first (balance, limits, PIN
/// status, capability flags), then the same SendMoneyScreen the wallet tab uses, with the
/// recipient already chosen.
Future<void> openSendMoneyTo(BuildContext context, Map to,
    {AdsPost post = defaultAdsPost}) async {
  /* the Play build has no peer-to-peer transfer at all, so this route goes nowhere */
  if (!kWalletTransferEnabled) return;
  void say(String m) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  Map<String, dynamic>? d;
  try {
    final r = await walletGet('feed/wallet');
    if (r['statusCode'] == 200 &&
        r['body'] is Map &&
        (r['body'] as Map)['data'] is Map) {
      d = Map<String, dynamic>.from((r['body'] as Map)['data'] as Map);
      setWalletCaps(d['capabilities']);
    }
  } catch (_) {}
  if (!context.mounted) return;
  if (d == null) return say(tr('Could not load'));
  if (!isTrue(d['pin_set'])) {
    // site rule: sending money needs the wallet PIN, so setting it comes first
    final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              key: const Key('pin_first_dialog'),
              title: Text(tr('Set your wallet PIN first')),
              content: Text(tr(
                  'Sending money needs your 8-digit wallet PIN. Set it now, then send.')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: Text(tr('Cancel'))),
                FilledButton(
                    key: const Key('pin_first_go'),
                    onPressed: () => Navigator.pop(c, true),
                    child: Text(tr('Set wallet PIN'))),
              ],
            ));
    if (go != true || !context.mounted) return;
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => WalletPinScreen(hasPin: false, post: post)));
    if (ok != true || !context.mounted) return;
  }
  if (await transferClosed()) {
    if (!context.mounted) return;
    await showUnavailable(context, 'transfer');
    return;
  }
  final transfer = d['transfer'] is Map ? d['transfer'] as Map : const {};
  await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => SendMoneyScreen(
            maxLabel: _t(transfer['max_formatted']),
            max: _n(transfer['max']),
            balance: _n(d!['balance']),
            balanceLabel: _t(d['balance_formatted']),
            post: post,
            to: to,
          )));
}

/// The site asks for the 8-digit wallet PIN before a transfer or a points conversion.
/// It is typed into an obscured field, sent once with the request and never stored or logged.
String normalizePin(String v) {
  const east = '٠١٢٣٤٥٦٧٨٩', persian = '۰۱۲۳۴۵۶۷۸۹';
  final b = StringBuffer();
  for (final r in v.trim().runes) {
    final c = String.fromCharCode(r);
    final i = east.indexOf(c) >= 0 ? east.indexOf(c) : persian.indexOf(c);
    if (i >= 0) {
      b.write(i);
    } else if (r >= 48 && r <= 57) {
      b.write(c);
    }
  }
  return b.toString();
}

bool validPin(String v) => normalizePin(v).length == 8;

Widget pinField(TextEditingController c, {Key? key, String? label}) => TextField(
      key: key,
      controller: c,
      obscureText: true,
      keyboardType: TextInputType.number,
      maxLength: 8,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(labelText: label ?? tr('Wallet PIN (8 digits)'), counterText: ''),
    );

/// Create or change the wallet PIN (site rule: the current PIN is required when one exists).
class WalletPinScreen extends StatefulWidget {
  final bool hasPin;
  final AdsPost post;
  const WalletPinScreen({super.key, required this.hasPin, this.post = defaultAdsPost});
  @override
  State<WalletPinScreen> createState() => _WalletPinScreenState();
}

class _WalletPinScreenState extends State<WalletPinScreen> {
  final _cur = TextEditingController(), _new = TextEditingController(), _conf = TextEditingController();
  bool _busy = false;
  String? _err;

  Future<void> _save() async {
    if (_busy) return;
    if (widget.hasPin && !validPin(_cur.text)) return setState(() => _err = tr('Please enter your current 8-digit PIN code'));
    if (!validPin(_new.text)) return setState(() => _err = tr('PIN code must be exactly 8 digits (numbers 0-9)'));
    if (normalizePin(_new.text) != normalizePin(_conf.text)) return setState(() => _err = tr('PIN code confirmation does not match'));
    setState(() {
      _busy = true;
      _err = null;
    });
    final r = await widget.post('feed/wallet/pin', {
      'pin': normalizePin(_new.text),
      'confirm_pin': normalizePin(_conf.text),
      if (widget.hasPin) 'current_pin': normalizePin(_cur.text),
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (r['statusCode'] == 200) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Done'))));
      Navigator.of(context).pop(true);
    } else {
      setState(() => _err = adsErrorText(r));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.hasPin ? tr('Change wallet PIN') : tr('Set wallet PIN'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text(tr('The PIN protects transfers and points conversion. Keep it private.')),
          const SizedBox(height: 12),
          if (widget.hasPin) pinField(_cur, key: const Key('pin_current'), label: tr('Current PIN')),
          pinField(_new, key: const Key('pin_new'), label: tr('New PIN (8 digits)')),
          pinField(_conf, key: const Key('pin_confirm'), label: tr('Confirm PIN')),
          if (_err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_err!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          const SizedBox(height: 16),
          FilledButton(key: const Key('pin_save'), onPressed: _busy ? null : _save, child: Text(_busy ? tr('Sending...') : tr('Save'))),
        ]),
      );
}


/// Send money is closed only when the site's own switch says so: GET feed/money/status transfers_app_enabled
/// (read fresh). An unreadable answer also counts as closed. This replaces the older check against
/// GET feed/wallet capabilities.transfer, which the site does not send, so it blocked every send.
/// The server enforces its own gate on the transfer itself.
Future<bool> transferClosed() async {
  try {
    return !MoneyStatus.fromBody(await moneyStatusFetcher('feed/money/status')).transfers;
  } catch (_) {
    return true;
  }
}
