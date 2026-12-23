import 'dart:io' show Platform;

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_provider.dart';
import '../../utilities/functions.dart' show getGUID;
import '../../utilities/packages_api.dart';
import '../../widgets/gift_pin_prompt.dart' show showGiftPinPrompt;
import '../feed/wallet_summary_screen.dart' show WalletSummaryScreen;

/// Whether this build may sell a subscription at all.
///
/// The owner's decision: Android buys, and the money comes out of the wallet after its PIN; iOS
/// shows the plans and the content without a buy button and without a price that can be paid, and
/// says where subscribing is possible. A seam rather than a bare `Platform.isAndroid`, so the iOS
/// shape can be rendered in a test that does not run on iOS.
bool Function() packagePurchaseAllowed = () => !kIsWeb && Platform.isAndroid;

/// `POST feed/packages/request/cancel` `{request_id}` — withdrawing a request that is still
/// waiting. The call itself lives in packages_api.dart; the screen only decides when to make it.

/// The site's own packages page, carried over: the plans it lists, the wallet it charges, and the
/// subscription the account is on.
@RoutePage()
class PackagesScreen extends ConsumerStatefulWidget {
  static const routeName = '/packages';
  const PackagesScreen({super.key});

  @override
  ConsumerState<PackagesScreen> createState() => _PackagesScreenState();
}

class _PackagesScreenState extends ConsumerState<PackagesScreen> {
  PackagesView? _view;
  bool _loading = true;
  bool _failed = false;
  bool _busy = false;
  String _error = '';
  PendingRequest? _refused;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final answer = await packagesRequest();
      var view = PackagesView.parse(answer);
      /* the status route is the second look: it carries the subscription that is on and the
         request that is waiting, which the list does not always send */
      if (!view.subscribed || !view.pending) {
        try {
          final status = PackagesStatus.parse(await packagesStatusRequest());
          view = view.withStatus(status);
          final last = status.lastRequest;
          if (last != null && last.rejectReason.isNotEmpty) _refused = last;
        } catch (_) {
          /* the list stands on its own: a status route that does not answer changes nothing */
        }
      }
      if (!mounted) return;
      setState(() {
        _view = view;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _subscribe(PackagePlan plan) async {
    if (_busy) return;
    final view = _view;
    if (view == null) return;

    /* the PIN first, exactly as the wallet's own money routes do, then what it will cost */
    final pin = await showGiftPinPrompt(
      context,
      title: '${tr('Wallet PIN for')} ${plan.name}',
      submitLabel: tr('Subscribe'),
      explainer: tr('Enter your wallet PIN to pay for this subscription from your wallet.'),
    );
    if (pin == null || pin.isEmpty || !mounted) return;

    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const ValueKey('package_confirm'),
        title: Text(tr('Confirm the subscription')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${tr('Plan')}: ${plan.name}'),
          const SizedBox(height: 6),
          Text('${tr('Price')}: ${plan.priceFormatted}'),
          const SizedBox(height: 6),
          Text('${tr('Balance now')}: ${view.balanceFormatted}'),
          const SizedBox(height: 6),
          Text('${tr('Balance after')}: '
              '${balanceAfterText(balanceFormatted: view.balanceFormatted, balance: num.tryParse(view.balance) ?? 0, price: plan.price)}'),
        ]),
        actions: [
          TextButton(key: const ValueKey('package_confirm_no'), onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          FilledButton(key: const ValueKey('package_confirm_yes'), onPressed: () => Navigator.pop(c, true), child: Text(tr('Subscribe'))),
        ],
      ),
    );
    if (sure != true || !mounted) return;

    setState(() {
      _busy = true;
      _error = '';
    });
    /* one key per attempt: the same key on a retry of this same attempt cannot charge twice */
    final eventId = getGUID();
    SubscribeOutcome outcome;
    try {
      final answer = await packageSubscribeRequest({
        'package_id': plan.id,
        'wallet_pin': pin,
        'event_id': eventId,
      });
      outcome = SubscribeOutcome.read(answer);
    } catch (_) {
      outcome = const SubscribeOutcome(code: '', message: '');
    }
    if (!mounted) return;
    setState(() => _busy = false);

    if (outcome.ok) {
      final name = outcome.packageName.isEmpty ? plan.name : outcome.packageName;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(outcome.isRequest
              ? (outcome.replay
                  ? tr('This request was already sent.')
                  : '${tr('Your request was sent and is waiting for the administration to approve it')}: $name')
              : (outcome.replay
                  ? tr('This subscription was already completed.')
                  : '${tr('Subscribed to')} $name'))));
      await _load();
      /* the account's own state carries the subscription, so it is re-read rather than patched */
      ref.invalidate(appProvider);
      return;
    }

    if (outcome.needsPinSetup) {
      _say(tr('Set your wallet PIN first'));
      return;
    }
    if (outcome.asksForPinAgain) {
      _say(outcome.message.isEmpty ? tr('The wallet PIN is wrong.') : outcome.message);
      if (mounted) await _subscribe(plan);
      return;
    }
    if (outcome.needsBalance) {
      /* the site's own sentence when it sent one: it knows the price and the balance */
      _say(
          outcome.message.isNotEmpty
              ? outcome.message
              : tr('Your wallet balance is not enough for this plan.'),
          action: true);
      return;
    }
    _say(outcome.message.isEmpty ? tr('The subscription did not go through.') : outcome.message);
  }

  void _say(String text, {bool action = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(text),
      action: action
          ? SnackBarAction(
              label: tr('Top up your wallet'),
              onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const WalletSummaryScreen())),
            )
          : null,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Pro packages'))),
      body: SafeArea(child: _body()),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_failed) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('Could not load. Try again later.'), key: const ValueKey('packages_error')),
          TextButton(key: const ValueKey('packages_retry'), onPressed: _load, child: Text(tr('Retry'))),
        ]),
      );
    }
    final view = _view;
    if (view == null || !view.enabled) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(tr('No plans are available at the moment.'),
              key: const ValueKey('packages_empty'), textAlign: TextAlign.center),
        ),
      );
    }
    final canBuy = view.canBuy && packagePurchaseAllowed() && !view.subscribed;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        if (view.subscribed) _currentCard(view),
        if (view.subscribed) const SizedBox(height: 16),
        if (view.pending) _pendingCard(view.pendingRequest!),
        if (view.pending) const SizedBox(height: 16),
        if (!view.pending && _refused != null) _refusedCard(_refused!),
        if (!view.pending && _refused != null) const SizedBox(height: 16),
        for (final plan in view.packages) ...[
          /* a plan with its own request keeps its button off; the other plans stay as they are */
          _planCard(view, plan, canBuy && !plan.hasPendingRequest),
          const SizedBox(height: 12),
        ],
        if (!packagePurchaseAllowed())
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(tr('Subscribing is available on Android or on the website.'),
                key: const ValueKey('packages_ios_note'),
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
        if (_error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error, style: const TextStyle(color: Colors.red)),
          ),
      ]),
    );
  }

  Widget _currentCard(PackagesView view) {
    final current = view.current!;
    return Card(
      key: const ValueKey('packages_current'),
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Your current plan'), style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(current.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          if (current.expiresAt.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('${tr('Ends')}: ${packageDateText(current.expiresAt)}'),
          ],
          if (current.daysLeft > 0) ...[
            const SizedBox(height: 4),
            Text('${tr('Days left')}: ${current.daysLeft}'),
          ],
        ]),
      ),
    );
  }

  /// A request the administration has not decided yet: the plan, its price, when it was asked for,
  /// and nothing to press. The site owns the decision and its duration.
  Future<void> _cancelRequest(PendingRequest request) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const ValueKey('package_cancel_confirm'),
        title: Text(tr('Cancel the request')),
        content: Text(tr('Cancel this request?')),
        actions: [
          TextButton(key: const ValueKey('package_cancel_no'), onPressed: () => Navigator.pop(c, false), child: Text(tr('Keep it'))),
          FilledButton(key: const ValueKey('package_cancel_yes'), onPressed: () => Navigator.pop(c, true), child: Text(tr('Cancel the request'))),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    CancelOutcome outcome;
    try {
      outcome = CancelOutcome.read(await packageCancelRequest({'request_id': request.requestId}));
    } catch (_) {
      outcome = const CancelOutcome();
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (!outcome.ok) {
      /* the site said it is not waiting any more: read the state again rather than argue */
      _say(outcome.message.isEmpty ? tr('Could not cancel the request') : outcome.message);
      if (outcome.code == 'REQUEST_NOT_PENDING' || outcome.code == 'REQUEST_NOT_FOUND') await _load();
      return;
    }
    await _load();
  }

  Widget _pendingCard(PendingRequest request) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      key: const ValueKey('packages_pending'),
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.hourglass_top, color: scheme.onSecondaryContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(tr('Your request is waiting for the administration to approve it'),
                  style: TextStyle(fontWeight: FontWeight.w700, color: scheme.onSecondaryContainer)),
            ),
          ]),
          if (request.packageName.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('${tr('Plan')}: ${request.packageName}'),
          ],
          if (request.priceFormatted.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('${tr('Price')}: ${request.priceFormatted}'),
          ],
          if (request.requestedAt.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('${tr('Requested on')}: ${packageDateText(request.requestedAt)}'),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              key: const ValueKey('package_cancel_request'),
              onPressed: _busy ? null : () => _cancelRequest(request),
              child: Text(tr('Cancel the request')),
            ),
          ),
        ]),
      ),
    );
  }

  /// The last request the administration refused, in its own words.
  Widget _refusedCard(PendingRequest request) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      key: const ValueKey('packages_refused'),
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Your last request was refused'),
              style: TextStyle(fontWeight: FontWeight.w700, color: scheme.onErrorContainer)),
          if (request.packageName.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('${tr('Plan')}: ${request.packageName}',
                style: TextStyle(color: scheme.onErrorContainer)),
          ],
          const SizedBox(height: 6),
          Text(request.rejectReason, style: TextStyle(color: scheme.onErrorContainer)),
        ]),
      ),
    );
  }

  Widget _planCard(PackagesView view, PackagePlan plan, bool canBuy) {
    final scheme = Theme.of(context).colorScheme;
    final accent = _parseColor(plan.color) ?? scheme.primary;
    final features = featureLines(plan.features);
    return Card(
      key: ValueKey('package_${plan.id}'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(plan.name,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: accent)),
            ),
            if (plan.priceFormatted.isNotEmpty)
              Text(plan.priceFormatted, style: const TextStyle(fontWeight: FontWeight.w700)),
          ]),
          if (plan.periodLabel.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(plan.periodLabel, style: TextStyle(color: scheme.onSurfaceVariant)),
          ],
          if (plan.description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(plan.description),
          ],
          if (features.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final line in features)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(children: [
                  Icon(Icons.check, size: 16, color: accent),
                  const SizedBox(width: 6),
                  Expanded(child: Text(line)),
                ]),
              ),
          ],
          if (canBuy) ...[
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton(
                key: ValueKey('package_subscribe_${plan.id}'),
                onPressed: _busy ? null : () => _subscribe(plan),
                child: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(tr('Subscribe')),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

/// The site sends a colour as its own hex string; a value it did not send is not invented.
Color? _parseColor(String value) {
  final hex = value.trim().replaceAll('#', '');
  if (hex.length != 6 && hex.length != 8) return null;
  final parsed = int.tryParse(hex, radix: 16);
  if (parsed == null) return null;
  return Color(hex.length == 6 ? 0xFF000000 | parsed : parsed);
}
