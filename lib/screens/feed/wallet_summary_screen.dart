import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

import '../../utilities/functions.dart';
import 'wallet_actions.dart' show WalletPinScreen;
import '../../utilities/pay_route.dart';

/// The wallet's own numbers, read from GET wallet/summary.
///
/// Read-only on purpose: it shows balances, the points value and the withdraw types the site
/// allows, each with the site's own minimum. Nothing here moves money. The withdraw form is a
/// separate step, and it reads its minimum from this answer rather than a number in the app.
Future<Map<String, dynamic>> Function(Map<String, String> query)? walletSummaryFetcher;
Future<Map<String, dynamic>> Function(Map<String, String> query)? walletPaymentsFetcher;

/// Whether this account already has a wallet PIN, read from GET feed/wallet's pin_set. Replaceable
/// in tests. Null means the read failed, and the row still opens the screen in "set" mode, because a
/// user who has one and is told "set" sees the site's own current-PIN field and can fill it.
Future<bool?> Function() walletPinStateReader = () async {
  try {
    final r = await sendAPIRequest('feed/wallet');
    final body = r['body'];
    final d = body is Map ? body['data'] : null;
    if (r['statusCode'] == 200 && d is Map && d.containsKey('pin_set')) {
      final v = d['pin_set'];
      return v == true || v == 1 || v == '1';
    }
  } catch (_) {
    /* falls through to null */
  }
  return null;
};

String _s(dynamic v) => v == null ? '' : v.toString();

double? _num(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse(_s(v).replaceAll(',', '').trim());
}

String _money(double? v) {
  if (v == null) return '';
  return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}

/// One balance line the site sent, or nothing when the account does not have it.
class WalletLine {
  final String label;
  final String value;
  const WalletLine(this.label, this.value);
}

/// What the withdraw form needs from the site, per type: whether it is open and its minimum.
class WithdrawType {
  final String type;
  final bool enabled;
  final double? min;
  const WithdrawType({required this.type, required this.enabled, required this.min});
}

class WalletSummary {
  final List<WalletLine> balances;
  final String points;
  final String pointsValue;
  final String currency;
  final List<WithdrawType> withdrawTypes;

  const WalletSummary({
    required this.balances,
    required this.points,
    required this.pointsValue,
    required this.currency,
    required this.withdrawTypes,
  });

  static WalletSummary from(Map<String, dynamic> response) {
    final body = response['body'] is Map ? Map<String, dynamic>.from(response['body'] as Map) : <String, dynamic>{};
    final currency = _s(body['currency']);
    final balances = <WalletLine>[
      for (final pair in const [
        ['wallet_balance', 'Wallet balance'],
        ['market_balance', 'Market balance'],
        ['funding_balance', 'Funding balance'],
        ['monetization_balance', 'Monetization balance'],
        ['affiliate_balance', 'Affiliate balance'],
      ])
        if (_num(body[pair[0]]) != null)
          WalletLine(pair[1], '${_money(_num(body[pair[0]]))}${currency.isEmpty ? '' : ' $currency'}'),
    ];
    final rawTypes = body['withdraw_types'];
    final types = <WithdrawType>[];
    if (rawTypes is Map) {
      rawTypes.forEach((k, v) {
        final m = v is Map ? v : const {};
        types.add(WithdrawType(
          type: '$k',
          enabled: m['enabled'] == true || m['enabled'] == 1 || m['enabled'] == '1',
          min: _num(m['min']),
        ));
      });
    } else if (rawTypes is List) {
      for (final v in rawTypes.whereType<Map>()) {
        types.add(WithdrawType(
          type: _s(v['type'] ?? v['key']),
          enabled: v['enabled'] == true || v['enabled'] == 1 || v['enabled'] == '1',
          min: _num(v['min']),
        ));
      }
    }
    return WalletSummary(
      balances: balances,
      points: _money(_num(body['points'])),
      pointsValue: _money(_num(body['points_value'])),
      currency: currency,
      withdrawTypes: types,
    );
  }
}

/// The wallet's numbers, with the site's own limits. Read-only.
class WalletSummaryScreen extends StatefulWidget {
  const WalletSummaryScreen({super.key});

  @override
  State<WalletSummaryScreen> createState() => _WalletSummaryScreenState();
}

class _WalletSummaryScreenState extends State<WalletSummaryScreen> {
  WalletSummary? _summary;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fetcher = walletSummaryFetcher;
      final response = fetcher != null
          ? await fetcher(const {})
          : await sendAPIRequest('wallet/summary');
      if (!mounted) return;
      if (response['statusCode'] != 200) throw Exception('status');
      setState(() {
        _summary = WalletSummary.from(response);
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = tr('Could not load. Try again later.');
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Wallet & points'))),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null || summary == null) {
          return Center(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(_error ?? tr('Could not load. Try again later.')),
              const SizedBox(height: 12),
              FilledButton.tonal(key: const ValueKey('wallet_retry'), onPressed: _load, child: Text(tr('Retry'))),
            ]),
          );
        }
        return ListView(padding: const EdgeInsets.all(16), children: [
          for (final line in summary.balances)
            ListTile(
              key: ValueKey('wallet_line_${line.label}'),
              title: Text(tr(line.label)),
              trailing: Text(line.value, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          if (summary.points.isNotEmpty)
            ListTile(
              key: const ValueKey('wallet_points'),
              title: Text(tr('Points')),
              subtitle: summary.pointsValue.isEmpty
                  ? null
                  : Text('${tr('Worth')} ${summary.pointsValue}${summary.currency.isEmpty ? '' : ' ${summary.currency}'}'),
              trailing: Text(summary.points, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          const Divider(),
          /* The PIN is a secret the app never stores or logs: this row only opens the screen the
             user types it into, so the setting exists in the app instead of "do it on the site". */
          ListTile(
            key: const ValueKey('wallet_pin_row'),
            leading: const Icon(Icons.lock_outline),
            title: Text(tr('Wallet PIN')),
            subtitle: Text(tr('Protects transfers and points conversion')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final has = await walletPinStateReader();
              if (!context.mounted) return;
              final ok = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(builder: (_) => WalletPinScreen(hasPin: has ?? false)));
              if (ok == true && mounted) _load();
            },
          ),
          if (kWalletTransferEnabled && summary.withdrawTypes.isNotEmpty) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(tr('Withdraw'), style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            for (final t in summary.withdrawTypes)
              ListTile(
                key: ValueKey('wallet_withdraw_${t.type}'),
                title: Text(t.type),
                subtitle: t.min == null
                    ? null
                    : Text('${tr('Minimum')} ${_money(t.min)}${summary.currency.isEmpty ? '' : ' ${summary.currency}'}'),
                trailing: Icon(
                  t.enabled ? Icons.check_circle_outline : Icons.block,
                  color: t.enabled ? Colors.green : Colors.grey,
                ),
              ),
          ],
        ]);
      }),
    );
  }
}
