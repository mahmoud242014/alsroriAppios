import 'package:flutter/foundation.dart' show visibleForTesting;

import 'functions.dart' show sendAPIRequest;

/// The site's own module switches, read from `feed/modules` (everything lives under `data` and
/// every switch is a number: 1 on, 0 off, never a boolean).
///
/// A switch the site does not send is off. `offer_custom_fields_blocking` is the one the site
/// leaves out entirely when there are no required custom fields, so its absence is the good case,
/// not a missing answer.
class ModuleFlags {
  final Map raw;
  const ModuleFlags(this.raw);

  bool _one(String key) {
    final v = raw[key];
    if (v is num) return v == 1;
    return '${v ?? ''}'.trim() == '1';
  }

  bool get fundingEnabled => _one('funding_enabled');
  bool get paidFunding => _one('paid_funding_enabled');
  bool get canRaiseFunding => _one('can_raise_funding');

  bool get offersEnabled => _one('offers_enabled');
  bool get paidOffers => _one('paid_offers_enabled');
  bool get canCreateOffers => _one('can_create_offers');
  bool get offerCustomFieldsBlocking => _one('offer_custom_fields_blocking');

  /// The site's own rule for the campaign button.
  bool get mayStartCampaign => fundingEnabled && canRaiseFunding && !paidFunding;

  /// The site's own rule for the offer button: the module on, this account allowed, not a paid
  /// module, and nothing required from a custom field the app cannot fill.
  bool get mayCreateOffer => offersEnabled && canCreateOffers && !paidOffers && !offerCustomFieldsBlocking;

  /// The offer categories the site sends: id and name, in its own order.
  List<Map> get offerCategories {
    final list = raw['offer_categories'];
    if (list is! List) return const [];
    final out = <Map>[];
    for (final row in list) {
      if (row is! Map) continue;
      final id = '${row['id'] ?? row['category_id'] ?? ''}'.trim();
      final name = '${row['name'] ?? row['category_name'] ?? ''}'.trim();
      if (id.isNotEmpty && name.isNotEmpty) out.add({'id': id, 'name': name});
    }
    return out;
  }

  static ModuleFlags? parse(Map<String, dynamic> answer) {
    if (answer['statusCode'] != 200) return null;
    final body = answer['body'];
    if (body is! Map) return null;
    final data = body['data'];
    if (data is! Map) return null;
    return ModuleFlags(Map<String, dynamic>.from(data));
  }
}

/// Test seam: replaces the modules read.
@visibleForTesting
Future<ModuleFlags?> Function() moduleFlagsReader = () async {
  try {
    return ModuleFlags.parse(Map<String, dynamic>.from(await sendAPIRequest('feed/modules')));
  } catch (_) {
    return null;
  }
};
