import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../common/config.dart';
import '../../utilities/functions.dart';
import 'ad_campaign_screens.dart' show AdsPost, defaultAdsPost, adsErrorText;

/// Wallet actions that exist on the site and that the app can run through the
/// feed module: send money to a user, and move earnings or points into the wallet.
/// Every action asks for a review and a confirmation first. The server runs the
/// site's own wallet rules (switches, limits, balances) inside one database
/// transaction and refuses an identical request repeated within a minute.
/// Top-up goes through payment gateways, so it opens the site's own wallet page.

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

String _plain(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

class WalletActions extends StatelessWidget {
  final Map<String, dynamic> data;
  final VoidCallback onChanged;
  final AdsPost post;
  const WalletActions({super.key, required this.data, required this.onChanged, this.post = defaultAdsPost});

  @override
  Widget build(BuildContext context) {
    final transfer = data['transfer'] is Map ? data['transfer'] as Map : const {};
    final sources = ((data['convert_sources'] as List?) ?? const []).whereType<Map>().toList();
    final canSend = isTrue(transfer['enabled']);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (canSend)
          FilledButton.icon(
            key: const Key('wallet_send'),
            icon: const Icon(Icons.send_rounded),
            label: Text(tr('Send money')),
            onPressed: () async {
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
          key: const Key('wallet_topup'),
          icon: const Icon(Icons.add_card_rounded),
          label: Text(tr('Top up on the website')),
          onPressed: () => launchUrl(Uri.parse('$apiURL/wallet'), mode: LaunchMode.externalApplication),
        ),
      ]),
      for (final s in sources)
        if (_n(s['balance']) > 0)
          ListTile(
            key: Key('convert_${_t(s['source'])}'),
            contentPadding: EdgeInsets.zero,
            title: Text(walletSourceLabel(_t(s['source']))),
            subtitle: Align(alignment: AlignmentDirectional.centerStart, child: Text(_t(s['balance_formatted']), textDirection: ui.TextDirection.ltr)),
            trailing: TextButton(
              onPressed: () async {
                final ok = await convertToWallet(context, s, post);
                if (ok == true) onChanged();
              },
              child: Text(tr('Add to wallet')),
            ),
          ),
    ]);
  }
}

/// Review, confirm, then move [source] into the wallet. Returns true on success.
Future<bool?> convertToWallet(BuildContext context, Map source, AdsPost post) async {
  final max = _n(source['balance']);
  final ctrl = TextEditingController(text: _plain(double.parse(max.toStringAsFixed(2))));
  final name = walletSourceLabel(_t(source['source']));
  final amount = await showDialog<double>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(name),
      content: TextField(
        key: const Key('convert_amount'),
        controller: ctrl,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: tr('Amount'), helperText: '${tr('Available')}: ${_t(source['balance_formatted'])}'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
        TextButton(
          key: const Key('convert_review'),
          onPressed: () {
            final v = parseWalletAmount(ctrl.text);
            if (v == null || v > max + 0.000001) return;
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
      content: Text(tr('Move {} from {} into your wallet now? This is done right away.').replaceFirst('{}', _plain(amount)).replaceFirst('{}', name)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
        TextButton(key: const Key('convert_confirm'), onPressed: () => Navigator.pop(c, true), child: Text(tr('Confirm'))),
      ],
    ),
  );
  if (sure != true || !context.mounted) return null;
  final r = await post('feed/wallet/convert', {'source': _t(source['source']), 'amount': _plain(amount)});
  if (!context.mounted) return null;
  final ok = r['statusCode'] == 200;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? tr('Done') : adsErrorText(r))));
  return ok;
}

class SendMoneyScreen extends StatefulWidget {
  final String maxLabel, balanceLabel;
  final double max, balance;
  final AdsPost post;
  final Future<List<Map>> Function(String query)? search;
  const SendMoneyScreen({super.key, required this.maxLabel, required this.max, required this.balance, required this.balanceLabel, this.post = defaultAdsPost, this.search});
  @override
  State<SendMoneyScreen> createState() => _SendMoneyScreenState();
}

class _SendMoneyScreenState extends State<SendMoneyScreen> {
  final _q = TextEditingController(), _amount = TextEditingController();
  List<Map> _found = [];
  Map? _to;
  bool _busy = false, _searching = false;
  String? _err;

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
    if (amount > widget.balance + 0.000001) return setState(() => _err = tr('There is no enough credit in your wallet'));
    if (widget.max > 0 && amount > widget.max) return setState(() => _err = '${tr("You can't transfer more than")} ${widget.maxLabel}');
    setState(() => _err = null);
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Confirm')),
        content: Text(tr('Send {} to {}? It leaves your wallet right away and the app cannot take it back.').replaceFirst('{}', _plain(amount)).replaceFirst('{}', _name(_to!))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          TextButton(key: const Key('send_confirm'), onPressed: () => Navigator.pop(c, true), child: Text(tr('Send'))),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    final r = await widget.post('feed/wallet/transfer', {'user_id': _t(_to!['user_id']), 'amount': _plain(amount)});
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
        appBar: AppBar(title: Text(tr('Send money'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text('${tr('Wallet balance')}: ${widget.balanceLabel}'),
          if (widget.max > 0) Text('${tr('Maximum per transfer')}: ${widget.maxLabel}', style: const TextStyle(color: Colors.grey)),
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
          if (_err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_err!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          const SizedBox(height: 16),
          FilledButton(key: const Key('send_go'), onPressed: _busy ? null : _send, child: Text(_busy ? tr('Sending...') : tr('Review'))),
        ]),
      );
}
