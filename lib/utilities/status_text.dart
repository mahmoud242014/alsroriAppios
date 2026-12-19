import 'package:easy_localization/easy_localization.dart';

/// The words the site prints for each status, in the app.
///
/// The site is the reference for the wording, and its vocabulary is narrow: a market order has
/// exactly six states, and the wallet's payment rows carry a number rather than a word. Anything
/// outside these lists is shown exactly as it arrived - a made-up label is worse than a visible
/// code, because it reads as a fact.

/// `orders.status`, the site's enum of six, printed as a badge on the order page.
String orderStatusText(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return s;
  /* two spellings that turn up for the same two states */
  final code = s.toLowerCase().replaceAll('-', '_');
  const words = <String, String>{
    'placed': 'Placed',
    'accepted': 'Accepted',
    'packed': 'Packed',
    'shipped': 'Shipped',
    'in_transit': 'Shipped',
    'delivered': 'Delivered',
    'canceled': 'Canceled',
    'cancelled': 'Canceled',
  };
  final key = words[code];
  return key == null ? s : tr(key);
}

/// `wallet_payments.status`: a number, and the site prints three words for it.
///
/// 0 is waiting, 1 is approved, anything else is refused - the site's own rule, written into its
/// template rather than read from the catalogue, so the app follows the same three.
String walletPaymentStatusText(dynamic raw) {
  final n = raw is num ? raw.toInt() : int.tryParse('$raw'.trim());
  if (n == null) {
    /* not a number: the site sent words, so show its words rather than guessing a state */
    return '$raw'.trim();
  }
  if (n == 0) return tr('Payment under review');
  if (n == 1) return tr('Payment approved');
  return tr('Payment refused');
}

/// `support_tickets.status`, the five the site prints on a ticket.
String ticketStatusText(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return s;
  const words = <String, String>{
    'opened': 'Ticket open',
    'in_progress': 'Ticket in progress',
    'pending': 'Ticket pending',
    'solved': 'Ticket solved',
    'closed': 'Ticket closed',
  };
  final key = words[s.toLowerCase()];
  return key == null ? s : tr(key);
}
