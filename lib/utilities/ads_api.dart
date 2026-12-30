import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

import 'ads_countries.dart' show adsCountriesFetcher;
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
  if (formatted != null && '$formatted'.isNotEmpty) return cleanServerText(formatted);
  final raw = m[key];
  if (raw == null) return '';
  return cleanServerText(raw);
}

/// A money figure from the site: read as a number so the app formats it (`1,000.00 ج.م`),
/// falling back to the site's own cleaned words when there is no number to read.
String adsMoney(Map<String, dynamic> m, String key, {String symbol = '', String suffix = '_formatted'}) =>
    serverMoneyText(m[key], formatted: m['$key$suffix'], symbol: symbol);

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

  /// The answer's own top level. The site prints the wallet balance there
  /// (`data.wallet_balance_formatted`), not inside `pricing`, so it is read from here first.
  final Map<String, dynamic> envelope;
  const AdsPricing(this.raw, [this.envelope = const {}]);

  factory AdsPricing.from(Map<String, dynamic> data) {
    final p = data['pricing'];
    return AdsPricing(p is Map ? Map<String, dynamic>.from(p) : <String, dynamic>{}, data);
  }

  /// The balance: the site sends it inside markup (`<span dir="ltr">988,655.00</span>`) and the
  /// symbol on its own, so the number is read out and printed here as `988,655.00 ج.م`.
  String get walletFormatted {
    final top = envelope['wallet_balance'];
    final fromTop = top == null || '$top'.isEmpty ? null : top;
    return serverMoneyText(fromTop ?? raw['wallet_balance'],
        formatted: fromTop == null ? raw['wallet_balance_formatted'] : envelope['wallet_balance_formatted'],
        symbol: symbol);
  }

  /// The site's currency symbol as it prints it, for the figures it sends as bare numbers.
  String get symbol => cleanServerText(raw['currency_symbol'] ?? envelope['currency_symbol']);
  num? get walletBalance => serverNumber(raw['wallet_balance']) ?? serverNumber(envelope['wallet_balance']);
  bool get walletEnabled => adsBool(raw, 'wallet_enabled');
  bool get approvalRequired => adsBool(raw, 'approval_required');
  bool get holdEnabled => adsBool(raw, 'hold_enabled');
  String get minBudgetFormatted => adsMoney(raw, 'min_budget', symbol: symbol);
  num? get minBudget => serverNumber(raw['min_budget']);
  String get perClickFormatted => adsMoney(raw, 'per_click', symbol: symbol);
  String get perViewFormatted => adsMoney(raw, 'per_view', symbol: symbol);
  String get cpmClickFormatted => adsMoney(raw, 'cpm_click', symbol: symbol);
  String get cpmViewFormatted => adsMoney(raw, 'cpm_view', symbol: symbol);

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

  /// A day's spend with the site's currency symbol. The series sends `spend` as a bare number with
  /// no formatted string, so the symbol comes from `pricing.currency_symbol`.
  String spendWith(String symbol) => adsMoney(raw, 'spend', symbol: symbol);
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

  Map<String, dynamic> _obj(String key) {
    final v = raw[key];
    return v is Map ? Map<String, dynamic>.from(v) : const <String, dynamic>{};
  }

  /// `today` and `yesterday` are objects, not numbers:
  /// `{spend, impressions, clicks, ctr, spend_formatted}`.
  String get todaySpend => adsValue(_obj('today'), 'spend');
  /// The same figures with the currency printed, for the tiles.
  String todaySpendWith(String symbol) => adsMoney(_obj('today'), 'spend', symbol: symbol);
  String yesterdaySpendWith(String symbol) => adsMoney(_obj('yesterday'), 'spend', symbol: symbol);
  String get yesterdaySpend => adsValue(_obj('yesterday'), 'spend');
  String get todayImpressions => '${_obj('today')['impressions'] ?? 0}';
  String get todayClicks => '${_obj('today')['clicks'] ?? 0}';

  /// `best` is one campaign: `{campaign_id, title, bidding, units, spend, cost, is_click}`;
  /// `worst` is null when there is nothing to compare against yet.
  Map<String, dynamic> get best => _obj('best');
  Map<String, dynamic> get worst => _obj('worst');
  String get bestTitle => cleanServerText(best['title']);
  String get bestUnits => best['units'] == null ? '' : '${best['units']}';
  String get bestSpend => serverMoneyText(best['spend'], formatted: best['spend_formatted']);

  int get dataDays => (adsNum(raw, 'data_days') ?? 0).toInt();
  int get windowDays => (adsNum(raw, 'window_days') ?? 0).toInt();
  String get maxSpend => cleanServerText(raw['max_spend']);
  int get legacyCount => (adsNum(raw, 'legacy_count') ?? 0).toInt();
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

/// The site's own interest categories and city list, for the audience picker.
///
/// The contract (2026-12-23, section 7.5) publishes both: `GET app/ads/interests` answers
/// `{category_id, category_name}` and `GET app/ads/cities` answers `{city_id, country_id, name_ar,
/// name_en, aliases, key, matches}`. Both are open like `app/countries` (key + signature, no
/// session). The app keeps no copy of either list.
const String adsInterestsPath = 'app/ads/interests';
const String adsCitiesPath = 'app/ads/cities';

/// One entry of either list. [value] is exactly what goes up in `audience_interests`
/// (`category_id`) or `audience_cities` (`name_ar`, verbatim); [search] holds the other spellings
/// the city answer offers so the screen can filter locally without asking the site again.
class AdsOption {
  final String value;
  final String label;
  final String countryId;
  final String search;
  const AdsOption(this.value, this.label, {this.countryId = '', this.search = ''});
}

/// Replaceable in tests.
Future<List<AdsOption>> Function() adsInterestsFetcher = fetchAdsInterests;
Future<List<AdsOption>> Function() adsCitiesFetcher = fetchAdsCities;

Future<List<AdsOption>> fetchAdsInterests() async {
  final r = await adsCountriesFetcher(adsInterestsPath);
  return parseAdsInterests(adsData(r));
}

Future<List<AdsOption>> fetchAdsCities() async {
  final r = await adsCountriesFetcher(adsCitiesPath);
  return parseAdsCities(adsData(r));
}

List<AdsOption> parseAdsInterests(Map<String, dynamic> data) {
  final rows = data['data'] ?? data['interests'] ?? data['categories'] ?? data;
  final out = <AdsOption>[];
  for (final r in (rows is List ? rows : const [])) {
    if (r is! Map) continue;
    final id = '${r['category_id'] ?? r['id'] ?? ''}'.trim();
    final name = '${r['category_name'] ?? r['name'] ?? ''}'.trim();
    if (id.isNotEmpty) out.add(AdsOption(id, name.isEmpty ? id : name));
  }
  return out;
}

List<AdsOption> parseAdsCities(Map<String, dynamic> data) {
  final rows = data['data'] ?? data['cities'] ?? data;
  final out = <AdsOption>[];
  for (final r in (rows is List ? rows : const [])) {
    if (r is! Map) continue;
    /* the value is name_ar exactly as the server matches on it; nothing is translated here */
    final ar = '${r['name_ar'] ?? r['name'] ?? ''}'.trim();
    if (ar.isEmpty) continue;
    final en = '${r['name_en'] ?? ''}'.trim();
    final aliases = '${r['aliases'] ?? ''}'.trim();
    final key = '${r['key'] ?? ''}'.trim();
    final matches = '${r['matches'] ?? ''}'.trim();
    out.add(AdsOption(
      ar,
      ar,
      countryId: '${r['country_id'] ?? ''}'.trim(),
      search: [ar, en, aliases, key, matches].where((e) => e.isNotEmpty).join(' ').toLowerCase(),
    ));
  }
  return out;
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

/// What is still available to spend on a campaign.
///
/// `hold` is the money still held from the wallet for this campaign, not its budget. Campaigns
/// created before holds existed send `hold: 0`, and for those the available part is the budget
/// minus what they spent: that is the site's own rule for the old rows, and the only subtraction
/// this app makes.
String adsAvailable(Map<String, dynamic> campaign) {
  final hold = adsNum(campaign, 'hold') ?? 0;
  if (hold > 0) return adsValue(campaign, 'hold');
  final budget = adsNum(campaign, 'budget');
  final spend = adsNum(campaign, 'spend');
  if (budget == null || spend == null) return adsValue(campaign, 'remaining');
  return (budget - spend).toStringAsFixed(2);
}

/// One campaign as the create route takes it, built in one place so a test can compare the body the
/// form sends with a body the site has already accepted.
///
/// The rules the module enforces, each of them a way a campaign silently lands at the wrong time or
/// is refused:
/// - dates are the site's wall clock, `YYYY-MM-DD HH:MM:SS`, Africa/Cairo, never UTC, never ISO;
/// - `ads_image`/`ads_video` are the relative path the upload route answered, never a full URL;
/// - `audience_countries` is a list of string ids;
/// - `ads_allow_messages` is the string "1" or "0", not a boolean;
/// - the two budgets are numbers, not the text of a field.
class AdsDraft {
  final String title;
  final String description;
  final String objective;
  final String bidding;
  final String adsType;
  final String placement;
  final String url;
  final String postUrl;
  final String targetId;
  final String image;
  final String video;
  final DateTime? start;
  final DateTime? end;
  final num? budget;
  final num? dailyBudget;
  final List<String> countries;
  final String gender;
  final String relationship;
  final String cities;
  final String interests;
  /// learn | visit | buy | contact — the site answers `learn` for anything else.
  final String cta;
  final num ageMin;
  final num ageMax;
  final bool allowMessages;

  const AdsDraft({
    this.cta = 'learn',
    required this.title,
    this.description = '',
    required this.objective,
    required this.bidding,
    required this.adsType,
    required this.placement,
    this.url = '',
    this.postUrl = '',
    this.targetId = '',
    this.image = '',
    this.video = '',
    this.start,
    this.end,
    this.budget,
    this.dailyBudget,
    this.countries = const [],
    this.gender = 'all',
    this.relationship = 'all',
    this.cities = '',
    this.interests = '',
    this.ageMin = 0,
    this.ageMax = 0,
    this.allowMessages = true,
  });

  Map<String, dynamic> toJson() {
    final body = <String, dynamic>{
      'campaign_title': title,
      'campaign_start_date': adsSiteStamp(start),
      'campaign_end_date': adsSiteStamp(end, endOfDay: true),
      'campaign_budget': budget,
      'campaign_daily_budget': dailyBudget,
      'campaign_bidding': bidding,
      'campaign_objective': objective,
      'ads_type': adsType,
      'ads_placement': placement,
      'ads_title': title,
      'ads_description': description,
      'ads_image': image,
      'ads_video': video,
      'audience_countries': countries,
      'audience_gender': gender,
      'audience_relationship': relationship,
      'audience_age_min': ageMin,
      'audience_age_max': ageMax,
      'audience_cities': cities,
      'audience_interests': interests,
      'ads_cta': cta.isEmpty ? 'learn' : cta,
      'ads_allow_messages': allowMessages ? '1' : '0',
    };
    switch (adsType) {
      case 'url':
        body['ads_url'] = url;
        break;
      case 'post':
        body['ads_post_url'] = postUrl.isNotEmpty ? postUrl : targetId;
        break;
      case 'page':
        body['ads_page'] = targetId;
        break;
      case 'group':
        body['ads_group'] = targetId;
        break;
      case 'event':
        body['ads_event'] = targetId;
        break;
    }
    /* an empty file field is not "no file": the module reads the key, so it is left out instead.
       The same goes for the two free-text audience fields, which the reference body does not carry
       at all when nothing was typed. */
    body.removeWhere((k, v) =>
        const {'ads_image', 'ads_video', 'audience_cities', 'audience_interests'}.contains(k) &&
        '$v'.trim().isEmpty);
    return body;
  }
}

/// A date as the site's own clock prints it: `YYYY-MM-DD HH:MM:SS`, Africa/Cairo.
///
/// The date comes from a picker, so the day is the day a person chose; the time is the edge of that
/// day in the site's timezone. Converting from the phone's timezone is what moves a campaign by the
/// offset when the phone is not in Cairo.
String adsSiteStamp(DateTime? day, {bool endOfDay = false}) {
  if (day == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  final y = day.year.toString().padLeft(4, '0');
  /* The contract (2026-12-23) takes `YYYY-MM-DD`: the server runs set_datetime() and stores the
     start at 00:00:00 in its own clock, so sending a time as well only invited an offset. The
     parameter is kept so existing callers compile, but the date is what goes up. */
  return '$y-${two(day.month)}-${two(day.day)}';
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
