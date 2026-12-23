import 'package:easy_localization/easy_localization.dart' show tr;

import 'functions.dart' show sendAPIRequest, isTrue;

/// The site's subscription packages, as its own routes describe them.
///
/// Three routes, from the site agent's contract:
/// * `GET feed/packages` — the plans, the current subscription and the wallet facts.
/// * `POST feed/packages/subscribe` `{package_id, wallet_pin, event_id}` — charges the wallet.
/// * `GET feed/packages/status` — the same subscription facts on their own.
///
/// The money rules live on the site: this file never decides a price, never computes an expiry and
/// never decides that a payment went through. It reads what came back.

/// Test seams: the three calls, replaceable without a site.
Future<Map<String, dynamic>> Function() packagesRequest =
    () async => await sendAPIRequest('feed/packages');
Future<Map<String, dynamic>> Function() packagesStatusRequest =
    () async => await sendAPIRequest('feed/packages/status');
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) packageSubscribeRequest =
    (body) async => await sendAPIRequest('feed/packages/subscribe', method: 'POST', body: body);

/// `POST feed/packages/request/cancel` `{request_id}` — withdraws a request that is still waiting.
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) packageCancelRequest =
    (body) async => await sendAPIRequest('feed/packages/request/cancel', method: 'POST', body: body);

String _s(dynamic v) => v == null ? '' : '$v'.trim();

num _n(dynamic v) => v is num ? v : num.tryParse('$v') ?? 0;

Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : const <String, dynamic>{};

/// One plan, exactly as the site lists it. `features` is kept as the site sent it: the screen
/// reads it, it never keeps its own copy of what a plan includes.
class PackagePlan {
  final String id;
  final String name;
  final num price;
  final String priceFormatted;
  final String color;
  final String icon;
  final String description;
  final String period;
  final int periodNum;
  final String periodLabel;
  final Map<String, dynamic> features;

  /// `request` on the plan: null, or the request this package already has. Only this package's
  /// button is disabled by it; the other plans stay as they are.
  final String requestStatus;

  const PackagePlan({
    required this.id,
    this.name = '',
    this.price = 0,
    this.priceFormatted = '',
    this.color = '',
    this.icon = '',
    this.description = '',
    this.period = '',
    this.periodNum = 0,
    this.periodLabel = '',
    this.features = const {},
    this.requestStatus = '',
  });

  /// This package has a request of its own: nothing can be sent for it until it is decided.
  bool get hasPendingRequest => requestStatus.isNotEmpty;

  static PackagePlan? from(dynamic row) {
    if (row is! Map) return null;
    final id = _s(row['package_id']);
    if (id.isEmpty) return null;
    return PackagePlan(
      id: id,
      name: _s(row['name']),
      price: _n(row['price']),
      priceFormatted: _s(row['price_formatted']),
      color: _s(row['color']),
      icon: _s(row['icon']),
      description: _s(row['description']),
      period: _s(row['period']),
      periodNum: _n(row['period_num']).toInt(),
      periodLabel: _s(row['period_label']),
      features: _m(row['features']),
      requestStatus: row['request'] is Map ? _s((row['request'] as Map)['status']) : '',
    );
  }
}

/// The subscription the account is on right now, when it is on one.
class CurrentSubscription {
  final String packageId;
  final String name;
  final String expiresAt;
  final int daysLeft;

  const CurrentSubscription({this.packageId = '', this.name = '', this.expiresAt = '', this.daysLeft = 0});

  static CurrentSubscription? from(dynamic row) {
    if (row is! Map) return null;
    final id = _s(row['package_id']);
    final name = _s(row['name']);
    if (id.isEmpty && name.isEmpty) return null;
    return CurrentSubscription(
      packageId: id,
      name: name,
      expiresAt: _s(row['expires_at']),
      daysLeft: _n(row['days_left']).toInt(),
    );
  }
}

/// A subscription the account asked for that the administration has not decided yet.
///
/// The site decides whether a request waits and the administration decides how long it runs: this
/// file only carries what the site said about the request, and never treats it as a subscription.
class PendingRequest {
  final String requestId;
  final String status;
  final String packageId;
  final String packageName;
  final num price;
  final String priceFormatted;
  final String requestedAt;

  /// Why the administration refused the request, when it did. Empty on a waiting one.
  final String rejectReason;

  const PendingRequest({
    this.requestId = '',
    this.status = '',
    this.packageId = '',
    this.packageName = '',
    this.price = 0,
    this.priceFormatted = '',
    this.requestedAt = '',
    this.rejectReason = '',
  });

  bool get isEmpty => requestId.isEmpty && packageId.isEmpty && packageName.isEmpty && requestedAt.isEmpty;

  bool get pending => status.isEmpty || status == 'pending';

  /// The site's own fields, as its contract names them.
  static PendingRequest? from(dynamic row) {
    if (row is! Map) return null;
    final request = PendingRequest(
      requestId: _s(row['request_id']),
      status: _s(row['status']),
      packageId: _s(row['package_id']),
      packageName: _s(row['package_name']),
      price: _n(row['price']),
      priceFormatted: _s(row['price_formatted']),
      requestedAt: _s(row['requested_at']),
      rejectReason: _s(row['reject_reason']),
    );
    return request.isEmpty ? null : request;
  }
}

/// What `GET feed/packages` answered, read once.
class PackagesView {
  final bool enabled;
  final bool walletPaymentEnabled;
  final bool walletEnabled;
  final bool pinSet;
  final String balance;
  final String balanceFormatted;
  final CurrentSubscription? current;
  final PendingRequest? pendingRequest;
  final List<PackagePlan> packages;

  const PackagesView({
    this.enabled = false,
    this.walletPaymentEnabled = false,
    this.walletEnabled = false,
    this.pinSet = false,
    this.balance = '',
    this.balanceFormatted = '',
    this.current,
    this.pendingRequest,
    this.packages = const [],
  });

  /// A plan that can be bought from this screen: packages are on, the wallet route is on, and the
  /// site sent at least one plan.
  bool get canBuy => enabled && walletPaymentEnabled && walletEnabled && packages.isNotEmpty && !subscribed;

  bool get subscribed => current != null;

  /// A request is waiting for the administration: nothing else may be sent until it is decided.
  bool get pending => pendingRequest != null;

  /// The same view, completed by what the status route knows: the subscription that is on, the
  /// request that is waiting, and the balance after either. The plans stay as the list sent them.
  PackagesView withStatus(PackagesStatus status) => PackagesView(
        enabled: enabled,
        walletPaymentEnabled: walletPaymentEnabled,
        walletEnabled: walletEnabled,
        pinSet: pinSet,
        balance: status.balance.isNotEmpty ? status.balance : balance,
        balanceFormatted:
            status.balanceFormatted.isNotEmpty ? status.balanceFormatted : balanceFormatted,
        current: current ?? status.current,
        pendingRequest: pendingRequest ?? status.pendingRequest,
        packages: packages,
      );

  static PackagesView parse(Map<String, dynamic> response) {
    final body = response['body'];
    final data = body is Map ? _m(body['data']) : const <String, dynamic>{};
    final rows = data['packages'] is List ? data['packages'] as List : const [];
    return PackagesView(
      enabled: isTrue(data['packages_enabled']),
      walletPaymentEnabled: isTrue(data['wallet_payment_enabled']),
      walletEnabled: isTrue(data['wallet_enabled']),
      pinSet: isTrue(data['pin_set']),
      balance: _s(data['balance']),
      balanceFormatted: _s(data['balance_formatted']),
      current: CurrentSubscription.from(data['current']),
      pendingRequest: PendingRequest.from(data['pending_request']),
      /* the site's own order (package_order); hidden packages never arrive */
      packages: [for (final row in rows) PackagePlan.from(row)].whereType<PackagePlan>().toList(),
    );
  }
}

/// The site's refusal codes for a subscribe call, each with the sentence the screen shows.
///
/// The message always ends in `||CODE`; the code is what the screen acts on, the sentence is what
/// the person reads.
const Map<String, String> packageErrorText = {
  'INVALID_EVENT_ID': 'Could not start the payment. Try again.',
  'INVALID_PACKAGE': 'This plan is not available.',
  'PACKAGE_NOT_FOUND': 'This plan is no longer available.',
  'ALREADY_SUBSCRIBED': 'You are already subscribed to this plan.',
  'PENDING_REQUEST_EXISTS': 'You already have a request waiting for approval.',
  'NO_PIN': 'Set your wallet PIN first',
  'PIN_FORMAT': 'Enter your 8-digit wallet PIN.',
  'PIN_WRONG': 'The wallet PIN is wrong.',
  'PIN_THROTTLED': 'Too many wrong tries. Try again later.',
  'INSUFFICIENT_BALANCE': 'Your wallet balance is not enough for this plan.',
  'EVENT_PENDING': 'This payment is still being processed.',
  'DEMO_ACCOUNT': 'This account cannot subscribe.',
  'PACKAGES_DISABLED': 'Subscriptions are closed right now.',
  'WALLET_DISABLED': 'The wallet is closed right now.',
  'WALLET_PACKAGE_DISABLED': 'Paying a subscription from the wallet is closed right now.',
};

/// Splits the site's `sentence||CODE` answer. A message with no code is kept whole and the code is
/// empty, so an unknown refusal is shown as the site wrote it instead of being guessed at.
({String message, String code}) splitRefusal(String raw) {
  final at = raw.lastIndexOf('||');
  if (at < 0) return (message: raw.trim(), code: '');
  final code = raw.substring(at + 2).trim();
  if (!RegExp(r'^[A-Z_]+$').hasMatch(code)) return (message: raw.trim(), code: '');
  return (message: raw.substring(0, at).trim(), code: code);
}

/// One subscribe answer, success or refusal, read the same way for both.
class SubscribeOutcome {
  final bool ok;
  final bool replay;
  final String code;
  final String message;
  final String packageName;
  final String amountFormatted;
  final String balanceFormatted;
  final String expiresAt;

  /// The request this call created: the site now answers with a request the administration decides.
  final PendingRequest? request;

  const SubscribeOutcome({
    this.ok = false,
    this.replay = false,
    this.code = '',
    this.message = '',
    this.packageName = '',
    this.amountFormatted = '',
    this.balanceFormatted = '',
    this.expiresAt = '',
    this.request,
  });

  /// The call went through and the subscription is waiting for the administration.
  bool get isRequest => ok && request != null;

  /// The refusal needs the PIN sheet again.
  bool get asksForPinAgain => code == 'PIN_WRONG' || code == 'PIN_FORMAT';

  /// The refusal needs the wallet PIN to be created first.
  bool get needsPinSetup => code == 'NO_PIN';

  /// The refusal needs more money in the wallet.
  bool get needsBalance => code == 'INSUFFICIENT_BALANCE';

  static SubscribeOutcome read(Map<String, dynamic> response) {
    final status = response['statusCode'];
    final body = response['body'];
    final map = body is Map ? _m(body) : const <String, dynamic>{};
    final data = _m(map['data']);
    final said = splitRefusal(_s(map['message'] ?? map['error']));
    if (status == 200 && '${map['status']}' == 'success') {
      final request = PendingRequest.from(data['request']);
      return SubscribeOutcome(
        ok: true,
        replay: map['replay'] == true,
        packageName: request?.packageName ?? _s(data['package_name']),
        amountFormatted: request?.priceFormatted ?? _s(data['amount_formatted']),
        balanceFormatted: _s(data['balance_formatted']),
        expiresAt: _s(data['expires_at']),
        request: request,
      );
    }
    final known = packageErrorText[said.code];
    return SubscribeOutcome(
      code: said.code,
      message: said.message.isNotEmpty ? said.message : (known ?? ''),
    );
  }
}

/// The plan's own features as lines a person reads, built from the site's `features` map.
///
/// A feature the site switched off (`*_enabled: false`) is not shown at all, a false flag is not
/// shown, and a number is shown with its label. Nothing here is a copy of a plan's contents: it is
/// the server's own map, spelled out.
List<String> featureLines(Map<String, dynamic> features) {
  final off = <String>{
    for (final e in features.entries)
      if (e.key.endsWith('_enabled') && !isTrue(e.value)) e.key,
  };
  final out = <String>[];
  for (final e in features.entries) {
    final label = _featureLabel(e.key);
    if (label == null) continue;
    if (off.contains('${e.key}_enabled')) continue;
    final v = e.value;
    if (v == null) continue;
    if (v is bool) {
      if (v) out.add(label);
      continue;
    }
    if (v is num) {
      if (v != 0) out.add('$label: $v');
      continue;
    }
    if (v is String) {
      final s = v.trim();
      if (s.isEmpty || s == '0' || s == 'false') continue;
      out.add('$label: $s');
      continue;
    }
    if (v is List) {
      if (v.isNotEmpty) out.add('$label: ${v.length}');
      continue;
    }
    if (v is Map) {
      if (v.isNotEmpty) out.add('$label: ${v.length}');
    }
  }
  return out;
}

String? _featureLabel(String key) {
  switch (key) {
    case 'allowed_products':
      return tr('Products allowed');
    case 'boost_posts':
      return tr('Post boosts');
    case 'boost_pages':
      return tr('Page boosts');
    case 'boost_groups':
      return tr('Group boosts');
    case 'boost_events':
      return tr('Event boosts');
    case 'verification_badge_enabled':
      return tr('Verification badge');
    case 'free_points':
      return tr('Free points');
    case 'ads_free':
      return tr('Free ads');
    case 'allowed_videos_categories':
      return tr('Video categories');
    case 'allowed_blogs_categories':
      return tr('Blog categories');
    default:
      /* an `*_enabled` flag is read next to its own feature, not on its own */
      return null;
  }
}

/// What the wallet would hold after paying for a plan, written the way the site writes money.
///
/// The site's own string is the template: its digits are replaced with the new amount, keeping the
/// same number of decimals and whatever currency text sits around them. When the template cannot
/// be read the plain number is used, so the confirm line is never a guess dressed as the site's.
String balanceAfterText({required String balanceFormatted, required num balance, required num price}) {
  final left = balance - price;
  final shown = left < 0 ? 0 : left;
  final digits = RegExp(r'\d[\d,]*\.?\d*');
  final match = digits.firstMatch(balanceFormatted);
  if (match == null) return shown.toStringAsFixed(2);
  final original = match.group(0)!;
  final dot = original.indexOf('.');
  final decimals = dot < 0 ? 0 : original.length - dot - 1;
  final formatted = shown.toStringAsFixed(decimals);
  return balanceFormatted.replaceRange(match.start, match.end, formatted);
}

/// The site's `expires_at` as a date a person reads, without deciding anything about it.
///
/// The site sends `yyyy-MM-dd HH:mm:ss`; in a right-to-left line that raw string reads as a time
/// followed by a scrambled date, so only its calendar day is printed. A string this cannot read is
/// shown exactly as the site sent it.
String packageDateText(String raw) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(raw.trim());
  if (m == null) return raw.trim();
  return '${m.group(3)}/${m.group(2)}/${m.group(1)}';
}

/// What `GET feed/packages/status` answers about a subscription, read the same way as the list.
///
/// The status route is the app's second look: when the list says nothing is on and nothing is
/// waiting, this can still say a request is pending, and the screen shows it.
class PackagesStatus {
  final bool subscribed;
  final CurrentSubscription? current;
  final PendingRequest? pendingRequest;

  /// The last request that is finished, so a refusal can be shown for what it was.
  final PendingRequest? lastRequest;

  const PackagesStatus({
    this.subscribed = false,
    this.current,
    this.pendingRequest,
    this.lastRequest,
    this.balance = '',
    this.balanceFormatted = '',
  });

  /// The balance the status route reports, so a view completed by it shows the same money.
  final String balance;
  final String balanceFormatted;

  static PackagesStatus parse(Map<String, dynamic> response) {
    final body = response['body'];
    final data = body is Map ? _m(body['data']) : const <String, dynamic>{};
    final plan = _m(data['package']);
    /* the subscription's own dates arrive at the top of this answer, next to `package` */
    final current = CurrentSubscription.from({
      ...plan,
      if (data['expires_at'] != null) 'expires_at': data['expires_at'],
      if (data['days_left'] != null) 'days_left': data['days_left'],
    });
    return PackagesStatus(
      subscribed: isTrue(data['subscribed']),
      current: current,
      balance: _s(data['balance']),
      balanceFormatted: _s(data['balance_formatted']),
      pendingRequest: PendingRequest.from(data['pending_request']),
      lastRequest: PendingRequest.from(data['last_request']),
    );
  }
}


/// What a cancel call answered: the request's own state afterwards, or the site's refusal.
class CancelOutcome {
  final bool ok;
  final String code;
  final String message;
  final String requestStatus;

  const CancelOutcome({this.ok = false, this.code = '', this.message = '', this.requestStatus = ''});

  static CancelOutcome read(Map<String, dynamic> response) {
    final status = response['statusCode'];
    final body = response['body'];
    final map = body is Map ? _m(body) : const <String, dynamic>{};
    final data = _m(map['data']);
    final said = splitRefusal(_s(map['message'] ?? map['error']));
    if (status == 200 && '${map['status']}' == 'success') {
      final request = _m(data['request']);
      return CancelOutcome(ok: true, requestStatus: _s(request['status'] ?? data['status']));
    }
    const known = {
      'INVALID_REQUEST': 'This request cannot be read.',
  'REQUEST_NOT_FOUND': 'This request is no longer there.',
      'REQUEST_NOT_PENDING': 'This request is not waiting any more.',
    };
    return CancelOutcome(
      code: said.code,
      message: said.message.isNotEmpty ? said.message : (known[said.code] ?? ''),
    );
  }
}
