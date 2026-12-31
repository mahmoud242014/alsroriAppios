import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../utilities/packages_api.dart' show SubscribeOutcome;
import '../utilities/purchases_api.dart'
    show profilePlansRequest, profileSubscribeBody, profileSubscribeRequest;
import 'purchase_sheet.dart' show PurchaseAsk, purchaseRefusalText, runWalletPurchase;

/// One plan a creator sells, exactly as the site lists it. The app never decides a price: it shows
/// the formatted one the site sent and lets the wallet charge it.
class ProfilePlan {
  final String id;
  final String title;
  final String price;
  final String period;
  final String description;

  const ProfilePlan({
    required this.id,
    this.title = '',
    this.price = '',
    this.period = '',
    this.description = '',
  });
}

/// `GET feed/profile/plans?user_id=` as the site answers it.
class ProfilePlans {
  final bool monetizationEnabled;
  final bool subscribed;
  final List<ProfilePlan> plans;

  const ProfilePlans({this.monetizationEnabled = false, this.subscribed = false, this.plans = const []});

  /// The subscribe button exists only when the creator sells something and the viewer does not
  /// already have it.
  bool get eligible => monetizationEnabled && !subscribed && plans.isNotEmpty;

  static ProfilePlans read(dynamic body) {
    final map = body is Map ? Map<String, dynamic>.from(body) : const <String, dynamic>{};
    final data = map['data'] is Map ? Map<String, dynamic>.from(map['data'] as Map) : map;
    String s(dynamic v) => v == null ? '' : '$v'.trim();
    final plans = <ProfilePlan>[];
    for (final p in (data['plans'] as List? ?? const [])) {
      if (p is! Map) continue;
      final id = s(p['plan_id']);
      if (id.isEmpty) continue;
      plans.add(ProfilePlan(
        id: id,
        title: s(p['title']),
        price: s(p['price']),
        period: s(p['period']),
        description: s(p['description']),
      ));
    }
    return ProfilePlans(
      monetizationEnabled: data['monetization_enabled'] == true,
      subscribed: data['subscribed'] == true,
      plans: plans,
    );
  }
}

/// Reads the creator's plans. `null` means the route did not answer, which is not the same as a
/// creator who sells nothing: the caller shows no button either way, but only one is a failure.
Future<ProfilePlans?> loadProfilePlans(String userId) async {
  if (userId.isEmpty) return null;
  try {
    final r = await profilePlansRequest(userId);
    if (r['statusCode'] != 200) return null;
    return ProfilePlans.read(r['body']);
  } catch (_) {
    return null;
  }
}

/// The plans, then the wallet PIN for the one the viewer picks. True means the site took the
/// payment and the subscription is on.
Future<bool> showProfilePlansSheet(
  BuildContext context, {
  required String userId,
  required ProfilePlans plans,
}) async {
  final picked = await showModalBottomSheet<ProfilePlan>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text(tr('Choose a plan'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        ),
        Flexible(
          child: ListView(shrinkWrap: true, children: [
            for (final p in plans.plans)
              ListTile(
                key: ValueKey('plan_${p.id}'),
                title: Text(p.title.isEmpty ? tr('Subscription') : p.title),
                subtitle: p.description.isEmpty ? null : Text(p.description, maxLines: 2, overflow: TextOverflow.ellipsis),
                trailing: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(p.price, style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (p.period.isNotEmpty) Text(p.period, style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                ]),
                onTap: () => Navigator.pop(ctx, p),
              ),
          ]),
        ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (picked == null || !context.mounted) return false;

  final result = await runWalletPurchase(
    context,
    ask: PurchaseAsk(
      itemName: picked.title.isEmpty ? tr('Subscription') : picked.title,
      itemLabel: 'Subscription',
      priceFormatted: picked.price,
    ),
    send: (pin, eventId) =>
        profileSubscribeRequest(profileSubscribeBody(planId: picked.id, pin: pin, eventId: eventId)),
  );
  if (!context.mounted) return false;
  if (result.ok) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(result.outcome.replay
            ? tr('This subscription was already completed.')
            : '${tr('Subscribed to')} ${picked.title}')));
    return true;
  }
  if (!result.cancelled) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(purchaseRefusalText(result.outcome))));
  }
  return false;
}

/// Kept so a caller can read a refusal the same way everywhere.
typedef ProfileSubscribeOutcome = SubscribeOutcome;
