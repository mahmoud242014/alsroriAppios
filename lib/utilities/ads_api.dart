import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

import 'functions.dart';

/// The ads module as the site's own API answers it (apis/php/modules/ads/).
///
/// Every number a screen shows comes out of these answers. Nothing here adds, subtracts or
/// re-prices anything: the site formats its money strings (`budget_formatted`, `spend_formatted`,
/// `hold_formatted`, `remaining_formatted`) and sends the ratios it already computed (`daily_pct`,
/// `ctr`, `series[].pct`). A screen that recomputed one of them would be a second source of truth
/// for the same campaign, and the two would drift.
///
/// Routes: GET ads/campaigns, GET ads/dashboard, GET ads/campaign, GET ads/campaign/days,
/// POST ads/create, POST ads/edit, POST ads/status, POST ads/delete.
/// Approval and refusal have no route here on purpose: the admin decides on the site.

/// GET with an optional query. Replaceable in tests.
Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> query) adsGet =
    (path, query) => sendAPIRequest(path, queryParameters: query.isEmpty ? null : query);

/// POST a JSON body. Replaceable in tests.
Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body) adsPost =
    (path, body) => sendAPIRequest(path, method: 'POST', body: body);

/// What went wrong, in the four shapes the module actually answers with. A campaign that is not
/// the viewer's own comes back 404 with «الحملة غير موجودة», the same answer as one that never
/// existed: it is shown as "not available", never as a network failure with a retry button.
enum AdsErrorKind { session, notFound, closed, validation, server, network }

class AdsException implements Exception {
  final AdsErrorKind kind;

  /// The site's own message. Shown as it arrived for validation errors, as the memo requires.
  final String message;

  AdsException(this.kind, this.message);

  bool get canRetry => kind == AdsErrorKind.network || kind == AdsErrorKind.server;

  @override
  String toString() => message;
}

String _messageOf(Map<String, dynamic> body) {
  final m = body['message'] ?? body['error'] ?? '';
  return m is String ? m : '$m';
}

/// Turns one answer from [adsGet]/[adsPost] into its `data` map, or throws [AdsException].
Map<String, dynamic> adsData(Map<String, dynamic> response) {
  final code = response['statusCode'];
  final body = response['body'];
  final map = body is Map ? Map<String, dynamic>.from(body) : <String, dynamic>{};
  if (code == 200 || code == 201) {
    final data = map['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is List) return {'list': data};
    return map;
  }
  final message = _messageOf(map);
  if (code == 401) {
    throw AdsException(AdsErrorKind.session, message.isEmpty ? tr('Your session ended. Sign in again.') : message);
  }
  if (code == 404) {
    throw AdsException(AdsErrorKind.notFound, message.isEmpty ? tr('This campaign is not available.') : message);
  }
  if (code == 403) {
    throw AdsException(AdsErrorKind.closed, message.isEmpty ? tr('Advertising is not open on your account yet.') : message);
  }
  if (code == 400) {
    throw AdsException(AdsErrorKind.validation, message);
  }
  throw AdsException(AdsErrorKind.server, message.isEmpty ? tr('The server did not answer. Try again.') : message);
}

/// One number out of a campaign, whatever the site sent: `budget_formatted` when it exists,
/// `budget` otherwise, and an empty string when neither does.
String adsValue(Map<String, dynamic> m, String key, {String suffix = '_formatted'}) {
  final formatted = m['$key$suffix'];
  if (formatted != null && '$formatted'.isNotEmpty) return '$formatted';
  final raw = m[key];
  if (raw == null) return '';
  return '$raw';
}

num? adsNum(Map<String, dynamic> m, String key) {
  final v = m[key];
  if (v is num) return v;
  if (v is String) return num.tryParse(v.replaceAll(',', ''));
  return null;
}

bool adsBool(Map<String, dynamic> m, String key) {
  final v = m[key];
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) return v == '1' || v.toLowerCase() == 'true';
  return false;
}

/// The site's five states, in the order a person cares about them.
const adsStatuses = ['active', 'paused', 'pending', 'declined', 'ended'];

String adsStatusOf(Map<String, dynamic> campaign) {
  final s = '${campaign['status'] ?? ''}';
  return adsStatuses.contains(s) ? s : (adsBool(campaign, 'active') ? 'active' : s);
}

String adsStatusLabel(String status) {
  switch (status) {
    case 'active':
      return tr('Active');
    case 'paused':
      return tr('Paused');
    case 'pending':
      return tr('Waiting for review');
    case 'declined':
      return tr('Declined');
    case 'ended':
      return tr('Ended');
    default:
      return status;
  }
}

Color adsStatusColor(BuildContext context, String status) {
  final scheme = Theme.of(context).colorScheme;
  switch (status) {
    case 'active':
      return scheme.primary;
    case 'paused':
      return scheme.tertiary;
    case 'pending':
      return scheme.secondary;
    case 'declined':
      return scheme.error;
    default:
      return scheme.outline;
  }
}

/// The prices, the wallet and the options the create form offers, all read from the site.
class AdsPricing {
  final Map<String, dynamic> raw;
  const AdsPricing(this.raw);

  factory AdsPricing.from(Map<String, dynamic> data) {
    final p = data['pricing'];
    return AdsPricing(p is Map ? Map<String, dynamic>.from(p) : <String, dynamic>{});
  }

  String get walletFormatted => adsValue(raw, 'wallet_balance');
  num? get walletBalance => adsNum(raw, 'wallet_balance');
  bool get walletEnabled => adsBool(raw, 'wallet_enabled');
  bool get approvalRequired => adsBool(raw, 'approval_required');
  bool get holdEnabled => adsBool(raw, 'hold_enabled');
  String get minBudgetFormatted => adsValue(raw, 'min_budget');
  num? get minBudget => adsNum(raw, 'min_budget');
  String get perClickFormatted => adsValue(raw, 'per_click');
  String get perViewFormatted => adsValue(raw, 'per_view');
  String get cpmClickFormatted => adsValue(raw, 'cpm_click');
  String get cpmViewFormatted => adsValue(raw, 'cpm_view');

  List<String> _list(String key) {
    final v = raw[key];
    if (v is List) return [for (final e in v) if (e != null) '$e'];
    return const [];
  }

  List<String> get placements => _list('placements');
  List<String> get objectives => _list('objectives');
  List<String> get genders => _list('genders');
  List<String> get relationships => _list('relationships');
}

/// GET ads/campaigns: every campaign of the viewer plus the pricing and wallet block.
class AdsCampaigns {
  final List<Map<String, dynamic>> campaigns;
  final AdsPricing pricing;
  const AdsCampaigns(this.campaigns, this.pricing);

  static AdsCampaigns parse(Map<String, dynamic> data) {
    final list = data['campaigns'];
    return AdsCampaigns(
      [for (final c in (list is List ? list : const [])) if (c is Map) Map<String, dynamic>.from(c)],
      AdsPricing.from(data),
    );
  }
}

Future<AdsCampaigns> fetchAdsCampaigns() async => AdsCampaigns.parse(adsData(await adsGet('ads/campaigns', const {})));

/// One day of a campaign or of the dashboard series.
class AdsDay {
  final Map<String, dynamic> raw;
  const AdsDay(this.raw);
  String get day => '${raw['day'] ?? ''}';
  String get label => '${raw['label'] ?? raw['day'] ?? ''}';
  String get impressions => '${raw['impressions'] ?? 0}';
  String get clicks => '${raw['clicks'] ?? 0}';
  String get spend => adsValue(raw, 'spend');
  /// The site's own share of the tallest day, 0..100. The chart draws this, never a ratio of its own.
  num get pct => adsNum(raw, 'pct') ?? 0;
}

List<AdsDay> adsDays(dynamic list) => [
      for (final d in (list is List ? list : const [])) if (d is Map) AdsDay(Map<String, dynamic>.from(d)),
    ];

/// GET ads/dashboard?days=N
class AdsDashboard {
  final List<Map<String, dynamic>> campaigns;
  final List<AdsDay> series;
  final Map<String, dynamic> raw;
  const AdsDashboard(this.campaigns, this.series, this.raw);

  static AdsDashboard parse(Map<String, dynamic> data) {
    final d = data['dashboard'];
    final dash = d is Map ? Map<String, dynamic>.from(d) : data;
    final list = dash['campaigns'];
    return AdsDashboard(
      [for (final c in (list is List ? list : const [])) if (c is Map) Map<String, dynamic>.from(c)],
      adsDays(dash['series']),
      dash,
    );
  }

  String get todaySpend => adsValue(raw, 'today', suffix: '');
  String get yesterdaySpend => adsValue(raw, 'yesterday', suffix: '');
  String get best => adsValue(raw, 'best', suffix: '');
  String get worst => adsValue(raw, 'worst', suffix: '');
  int get dataDays => (adsNum(raw, 'data_days') ?? 0).toInt();
  int get windowDays => (adsNum(raw, 'window_days') ?? 0).toInt();
  String get maxSpend => adsValue(raw, 'max_spend', suffix: '');
}

Future<AdsDashboard> fetchAdsDashboard({int days = 14}) async =>
    AdsDashboard.parse(adsData(await adsGet('ads/dashboard', {'days': '$days'})));

/// GET ads/campaign?campaign_id=&days=N
class AdsCampaignDetail {
  final Map<String, dynamic> campaign;
  final List<AdsDay> days;
  const AdsCampaignDetail(this.campaign, this.days);

  static AdsCampaignDetail parse(Map<String, dynamic> data) {
    final c = data['campaign'];
    return AdsCampaignDetail(
      c is Map ? Map<String, dynamic>.from(c) : Map<String, dynamic>.from(data),
      adsDays(data['days']),
    );
  }
}

Future<AdsCampaignDetail> fetchAdsCampaign(String id, {int days = 14}) async =>
    AdsCampaignDetail.parse(adsData(await adsGet('ads/campaign', {'campaign_id': id, 'days': '$days'})));

Future<List<AdsDay>> fetchAdsCampaignDays(String id, {int days = 14}) async =>
    adsDays(adsData(await adsGet('ads/campaign/days', {'campaign_id': id, 'days': '$days'}))['days']);

/// The answer of a write: the campaign, whether its budget was held, and the wallet after it.
class AdsWriteResult {
  final Map<String, dynamic> campaign;
  final bool held;
  final bool approvalRequired;
  final AdsPricing pricing;
  const AdsWriteResult(this.campaign, this.held, this.approvalRequired, this.pricing);

  static AdsWriteResult parse(Map<String, dynamic> data) {
    final c = data['campaign'];
    return AdsWriteResult(
      c is Map ? Map<String, dynamic>.from(c) : <String, dynamic>{},
      adsBool(data, 'held'),
      adsBool(data, 'approval_required'),
      AdsPricing.from(data),
    );
  }
}

/// POST ads/create. Dates go up as the site's own wall clock strings
/// (`YYYY-MM-DD HH:MM:SS`, Africa/Cairo), which is what the module parses; a UTC or device-local
/// string would move a campaign's start by the offset.
Future<AdsWriteResult> createAdsCampaign(Map<String, dynamic> body) async =>
    AdsWriteResult.parse(adsData(await adsPost('ads/create', body)));

/// POST ads/edit: the campaign id plus only the fields that changed.
Future<AdsWriteResult> editAdsCampaign(Map<String, dynamic> body) async =>
    AdsWriteResult.parse(adsData(await adsPost('ads/edit', body)));

/// POST ads/status {campaign_id, active}. Answers the wallet and the refunded amount.
Future<AdsWriteResult> setAdsCampaignActive(String id, bool active) async =>
    AdsWriteResult.parse(adsData(await adsPost('ads/status', {'campaign_id': id, 'active': active ? '1' : '0'})));

/// POST ads/delete: stops the campaign and returns the rest of its hold to the wallet.
Future<AdsWriteResult> deleteAdsCampaign(String id) async =>
    AdsWriteResult.parse(adsData(await adsPost('ads/delete', {'campaign_id': id})));

/// The refund the site reports on a stop or a delete, for the confirmation line.
String adsRefunded(Map<String, dynamic> data) {
  final v = data['refunded_formatted'];
  if (v != null && '$v'.isNotEmpty) return '$v';
  final raw = data['refunded'];
  return raw == null ? '' : '$raw';
}

/// The site's own wall-clock now, in Africa/Cairo, as `YYYY-MM-DD HH:MM:SS`.
///
/// The module parses that format and reads it in the site's timezone, so the app must send the
/// site's clock and not the phone's. Cairo is UTC+2 with no daylight saving since 2015.
String adsSiteNow({DateTime? now}) {
  final site = (now ?? DateTime.now().toUtc()).add(const Duration(hours: 2));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${site.year.toString().padLeft(4, '0')}-${two(site.month)}-${two(site.day)} '
      '${two(site.hour)}:${two(site.minute)}:${two(site.second)}';
}

/// A date-only string from a site `YYYY-MM-DD HH:MM:SS` value, for a field that shows a day.
String adsDateOnly(String value) {
  final v = value.trim();
  if (v.length >= 10) return v.substring(0, 10);
  return v;
}
