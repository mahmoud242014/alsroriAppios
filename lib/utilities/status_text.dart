import 'package:easy_localization/easy_localization.dart';

/// A status the site sent as a code, in the app's words.
///
/// The site hands back codes (pending, placed, shipped, approved ...) and printing one straight
/// into a row put English words inside an Arabic screen. A status the app does not know is shown
/// in the site's own words when they are Arabic, and otherwise left as it arrived - never dropped,
/// because a wrong label is worse than an untranslated one.
String statusText(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return s;
  if (RegExp(r'[\u0600-\u06FF]').hasMatch(s)) return s;
  final code = s.toLowerCase().replaceAll('-', '_');
  const words = <String, String>{
    /* orders */
    'pending': 'Pending',
    'processing': 'Processing',
    'placed': 'Placed',
    'shipped': 'Shipped',
    'in_transit': 'In transit',
    'intransit': 'In transit',
    'delivered': 'Delivered',
    'completed': 'Completed',
    'canceled': 'Canceled',
    'cancelled': 'Canceled',
    'refunded': 'Refunded',
    'disputed': 'Disputed',
    /* payments and payouts */
    'approved': 'Approved',
    'declined': 'Declined',
    'failed': 'Failed',
    'rejected': 'Rejected',
    'paid': 'Paid',
  };
  final key = words[code] ?? words[code.replaceAll(' ', '_')];
  return key == null ? s : tr(key);
}
