import 'package:easy_localization/easy_localization.dart';
import '../../utilities/ads_api.dart';
import '../../utilities/ads_countries.dart' show AdsCountry, fetchAdsCountries;
import 'package:flutter/material.dart';
import 'dart:io';

import 'package:image_picker/image_picker.dart';

import '../../utilities/chunk_upload.dart';
import '../../utilities/functions.dart';
import '../../utilities/money_text.dart';
import 'ad_preview.dart';
import 'money_gifts.dart' show MoneyStatus, moneyStatusFetcher;

/// Test hook: --dart-define=FX_COVER=<source> skips the picker (web fixture only).
const _fxAdImage = String.fromEnvironment('FX_COVER');

/// Test seam: a source set here stands in for the gallery pick, so the create flow (and the
/// confirmation that guards its send) can be driven in a test without a picker. Empty in builds.
String? adImageSourceOverride;
const _fxAdVideo = String.fromEnvironment('FX_AD_VIDEO');

/// The pages, groups and events the viewer administers (GET feed/ads/targets). Replaceable in tests.
Future<Map<String, dynamic>> Function(String path) adsTargetsFetcher = (path) => sendAPIRequest(path);

/// The viewer's own posts for the post target picker (GET feed/ads/my_posts). Replaceable in tests.
Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> query) adsMyPostsFetcher =
    (path, query) => sendAPIRequest(path, queryParameters: query);

/// Picks and uploads one ad video through the site's chunked upload. Replaceable in tests.
Future<String?> Function(BuildContext context, void Function(bool) busy) adVideoPicker = _defaultAdVideoPicker;

Future<String?> _defaultAdVideoPicker(BuildContext context, void Function(bool) busy) async {
  if (_fxAdVideo.isNotEmpty) return _fxAdVideo;
  final f = await ImagePicker().pickVideo(source: ImageSource.gallery);
  if (f == null) return null;
  busy(true);
  try {
    /* the same ads route the picture uses: it is the one the site keeps for a campaign's creative,
       and it answers the stored path in one object instead of the general route's plain text */
    final r = await adUploadRequest('ads/upload', File(f.path), 'video');
    final body = r['body'];
    final data = body is Map ? (body['data'] is Map ? body['data'] as Map : body) : null;
    final file = data is Map ? '${data['file'] ?? ''}'.trim() : '';
    if (r['statusCode'] == 200 && file.isNotEmpty) return file;
    final message = body is Map ? '${body['message'] ?? body['error'] ?? ''}'.trim() : '';
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message.isNotEmpty ? message : tr('Video upload failed'))));
    }
    return null;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('Video upload failed'))));
    }
    return null;
  } finally {
    busy(false);
  }
}

/// The ad picture upload. Replaceable in tests: the default posts one file to `ads/upload`.
@visibleForTesting
Future<Map<String, dynamic>> Function(String path, File file, String type) adUploadRequest =
    (path, file, type) => sendAPIRequest(path,
        method: 'UPLOAD', rawBody: true, body: {'type': type}, files: [file.path]);

const adTargetTypes = ['url', 'post', 'page', 'group', 'event'];

typedef AdsPost = Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body);

Future<Map<String, dynamic>> defaultAdsPost(String path, Map<String, dynamic> body) =>
    sendAPIRequest(path, method: 'POST', body: body);

/// Capability flags from GET feed/wallet. Money actions are allowed only when the server says an
/// action is true. A missing, malformed, non-boolean or stale flag keeps the action unavailable until a
/// refresh says otherwise. The server enforces its own gate regardless.
Map<String, dynamic>? walletCaps;
DateTime? walletCapsAt;
const walletCapsTtl = Duration(minutes: 5);
void setWalletCaps(dynamic caps) {
  walletCaps = caps is Map ? Map<String, dynamic>.from(caps) : null;
  walletCapsAt = DateTime.now();
}

bool _capsStale() => walletCapsAt != null && DateTime.now().difference(walletCapsAt!) > walletCapsTtl;
bool capBlocked(String key) => walletCaps == null || _capsStale() || walletCaps![key] != true;

/// Replaceable in tests.
Future<Map<String, dynamic>> Function(String path) capsFetcher = (path) => sendAPIRequest(path);

/// Refreshes the flags when they are unknown or stale, then answers like [capBlocked].
/// Campaign create/edit/status/delete are closed only when GET feed/money/status says
/// ads_app_enabled is not 1 (read fresh). An unreadable answer counts as closed.
/// The older check against GET feed/wallet capabilities.ads_write is gone: the site never sent it.
Future<bool> adsWriteClosed() async {
  try {
    return !MoneyStatus.fromBody(await moneyStatusFetcher('feed/money/status')).ads;
  } catch (_) {
    return true;
  }
}

Future<bool> capBlockedRefreshing(String key) async {
  if (walletCaps == null || _capsStale()) {
    try {
      final r = await capsFetcher('feed/wallet');
      if (r['statusCode'] == 200) {
        final d = r['body']['data'];
        setWalletCaps(d is Map ? d['capabilities'] : null);
      }
    } catch (_) {}
  }
  return capBlocked(key);
}
/// What the user wanted to do, per capability flag. The flag is a runtime server flag; the text only
/// explains which action is closed. It never opens anything: the gate itself is capBlocked.
String unavailableReason(String? flag) {
  switch (flag) {
    case 'transfer':
      return tr('Sending money is temporarily unavailable in the app.');
    case 'convert':
      return tr('Converting a balance to your wallet is temporarily unavailable in the app.');
    case 'withdraw':
      return tr('Withdrawing earnings is temporarily unavailable in the app.');
    case 'points_withdraw':
      return tr('Withdrawing points is temporarily unavailable in the app.');
    case 'topup_bank':
      return tr('Wallet recharge is temporarily unavailable in the app.');
    case 'ads_write':
      return tr('Creating or changing ad campaigns is temporarily unavailable in the app.');
    case 'pin_reset':
      return tr('Wallet PIN reset is temporarily unavailable in the app.');
    default:
      return '';
  }
}

Future<void> showUnavailable(BuildContext context, [String? flag]) async {
  final m = walletCaps?['unavailable_message']?.toString();
  final reason = unavailableReason(flag);
  final general = m != null && m.isNotEmpty ? m : tr('Temporarily unavailable in the app while payment safeguards are reviewed. Your balance and history are unaffected.');
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      key: const ValueKey('unavailable-dialog'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (reason.isNotEmpty) Text(reason, key: const ValueKey('unavailable-reason'), style: const TextStyle(fontWeight: FontWeight.w600)),
          if (reason.isNotEmpty) const SizedBox(height: 8),
          Text(general),
        ],
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('OK')))],
    ),
  );
}

String adsErrorText(Map<String, dynamic> r) {
  final b = r['body'];
  final m = (b is Map ? (b['message'] ?? b['error']) : null)?.toString();
  return (m == null || m.isEmpty) ? tr('Could not save. Try again later.') : m;
}

String _fmtDate(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Create or edit an ad campaign through feed/ads/campaign(/edit), which runs the
/// site's own campaign rules. The server checks the wallet balance, the minimum
/// budget and the approval setting. A target is picked from the viewer's own
/// pages, groups, events or posts (feed/ads/targets, feed/ads/my_posts), or a
/// link is pasted. Nothing is charged by saving:
/// the site bills the wallet per view or click once the campaign runs.
class CampaignFormScreen extends StatefulWidget {
  final Map? campaign;
  final Map? info; // cost_per_*_formatted, wallet_balance_formatted from feed/ads/campaigns
  final AdsPost? post;
  const CampaignFormScreen({super.key, this.campaign, this.info, this.post});
  @override
  State<CampaignFormScreen> createState() => _CampaignFormScreenState();
}

class _CampaignFormScreenState extends State<CampaignFormScreen> {
  final _c = <String, TextEditingController>{};
  String _bidding = 'click', _placement = 'all', _type = 'url', _gender = 'all', _rel = 'all';
  /* the rest of the contract's targeting: an objective, a daily cap, a call to action, whether the
     ad may open a chat, the countries, the ages, the cities and the interests */
  String _objective = 'traffic';
  final Set<String> _countryIds = <String>{};
  /* The site's own lists. A free-typed city or interest is stored happily and then never matches
     an audience, so the campaign runs to nobody: the field can only hold a value from the list. */
  final Set<String> _cityNames = <String>{};
  final Set<String> _interestIds = <String>{};
  List<AdsOption>? _cityList;
  List<AdsOption>? _interestList;
  List<AdsCountry>? _countryList;
  int _ageMin = 0, _ageMax = 0;
  DateTime? _start, _end;
  String _image = '', _video = '', _target = '';
  Map<String, List<Map>>? _targets; // pages / groups / events the viewer administers
  bool _targetsLoading = false;
  String? _targetsError;
  List<Map>? _myPosts; // the viewer's own posts, for the post target picker
  bool _myPostsLoading = false;
  String? _myPostsError;
  bool _allowMessages = true;
  bool _busy = false, _uploading = false;
  String? _error, _reach;

  bool get _edit => widget.campaign != null;
  AdsPost get _post => widget.post ?? defaultAdsPost;
  TextEditingController _t(String k) => _c.putIfAbsent(k, () => TextEditingController());

  @override
  void initState() {
    super.initState();
    final c = widget.campaign;
    if (c != null) {
      /* the site answers the campaign title as clean text now, so it is not decoded again here */
      _t('title').text = c['campaign_title']?.toString() ?? '';
      _t('budget').text = '${c['campaign_budget'] ?? ''}';
      _t('ads_title').text = decodeHtmlEntities(c['ads_title']?.toString() ?? '');
      _t('desc').text = decodeHtmlEntities(c['ads_description']?.toString() ?? '');
      _bidding = c['campaign_bidding']?.toString() == 'view' ? 'view' : 'click';
      final p = c['ads_placement']?.toString() ?? 'all';
      _placement = const ['newsfeed', 'sidebar', 'reels', 'stories', 'all'].contains(p) ? p : 'all';
      final ty = c['ads_type']?.toString() ?? 'url';
      _type = adTargetTypes.contains(ty) ? ty : 'url';
      final tid = (_type == 'page' ? c['ads_page'] : _type == 'group' ? c['ads_group'] : _type == 'event' ? c['ads_event'] : null)?.toString() ?? '';
      _target = int.tryParse(tid) != null ? tid : '';
      _video = c['ads_video']?.toString() ?? '';
      if (_type == 'page' || _type == 'group' || _type == 'event') WidgetsBinding.instance.addPostFrameCallback((_) => _loadTargets());
      if (_type == 'post') WidgetsBinding.instance.addPostFrameCallback((_) => _loadMyPosts());
      _gender = c['audience_gender']?.toString() ?? 'all';
      _rel = c['audience_relationship']?.toString() ?? 'all';
      final ob = c['campaign_objective']?.toString() ?? 'traffic';
      _objective = const ['awareness', 'traffic', 'engagement', 'video_views', 'messages'].contains(ob) ? ob : 'traffic';
      final daily = c['campaign_daily_budget'];
      if (daily != null && '$daily'.isNotEmpty && '$daily' != '0') _t('daily').text = '$daily';
      _t('cta').text = (c['ads_cta'] ?? '').toString();
      _cityNames
        ..clear()
        ..addAll('${c['audience_cities'] ?? ''}'
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty));
      _interestIds
        ..clear()
        ..addAll('${c['audience_interests'] ?? ''}'
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty));
      _allowMessages = '${c['ads_allow_messages'] ?? '1'}' != '0';
      _ageMin = int.tryParse('${c['audience_age_min'] ?? 0}') ?? 0;
      _ageMax = int.tryParse('${c['audience_age_max'] ?? 0}') ?? 0;
      final ctry = c['audience_countries'];
      if (ctry is List) _countryIds.addAll(ctry.map((e) => '$e'));
      _start = DateTime.tryParse('${c['campaign_start_date']}');
      _end = DateTime.tryParse('${c['campaign_end_date']}');
      _image = c['ads_image']?.toString() ?? '';
      _t('url').text = (_type == 'post' ? c['ads_post_url'] : c['ads_url'])?.toString() ?? '';
      _allowMessages = c['ads_allow_messages']?.toString() != '0';
    }
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate(bool start) async {
    final now = DateTime.now();
    final d = await showDatePicker(
        context: context, initialDate: (start ? _start : _end) ?? now, firstDate: DateTime(now.year - 1), lastDate: DateTime(now.year + 5));
    if (d != null && mounted) setState(() => start ? _start = d : _end = d);
  }

  /// The ad's picture goes up the ads route, not the general one: `ads/upload` is the endpoint the
  /// site keeps for a campaign's creative, it answers `{file, url, type}` in one object, and the
  /// general `data/upload` refuses an ad picture and asks for a guid and a handle instead.
  Future<void> _pickImage() async {
    final fx = adImageSourceOverride ?? _fxAdImage;
    if (fx.isNotEmpty) return setState(() => _image = fx);
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (x == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final r = await adUploadRequest('ads/upload', File(x.path), 'photo');
      final body = r['body'];
      final data = body is Map ? (body['data'] is Map ? body['data'] as Map : body) : null;
      final file = data is Map ? '${data['file'] ?? ''}'.trim() : '';
      if (r['statusCode'] == 200 && file.isNotEmpty) {
        if (mounted) setState(() => _image = file);
      } else if (mounted) {
        final message = body is Map ? '${body['message'] ?? body['error'] ?? ''}'.trim() : '';
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message.isNotEmpty ? message : tr('Image upload failed'))));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr('Image upload failed'))));
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _loadTargets() async {
    if (_targetsLoading) return;
    setState(() {
      _targetsLoading = true;
      _targetsError = null;
    });
    Map<String, List<Map>>? got;
    String? err;
    try {
      final r = await adsTargetsFetcher('feed/ads/targets');
      final d = r['statusCode'] == 200 && r['body'] is Map ? r['body']['data'] : null;
      if (d is Map) {
        got = {for (final k in const ['pages', 'groups', 'events']) k: [for (final e in (d[k] is List ? d[k] as List : const [])) if (e is Map) e]};
      } else {
        err = tr('Could not load. Try again later.');
      }
    } catch (_) {
      err = tr('Could not load. Try again later.');
    }
    if (!mounted) return;
    setState(() {
      _targetsLoading = false;
      _targets = got ?? _targets;
      _targetsError = err;
    });
  }

  Future<void> _loadMyPosts() async {
    if (_myPostsLoading) return;
    setState(() {
      _myPostsLoading = true;
      _myPostsError = null;
    });
    List<Map>? got;
    String? err;
    try {
      final r = await adsMyPostsFetcher('feed/ads/my_posts', {'offset': '0'});
      final d = r['statusCode'] == 200 && r['body'] is Map ? r['body']['data'] : null;
      if (d is List) {
        got = [for (final e in d) if (e is Map) e];
      } else {
        err = tr('Could not load. Try again later.');
      }
    } catch (_) {
      err = tr('Could not load. Try again later.');
    }
    if (!mounted) return;
    setState(() {
      _myPostsLoading = false;
      _myPosts = got ?? _myPosts;
      _myPostsError = err;
    });
  }

  String get _targetKind => _type == 'page' ? 'pages' : _type == 'group' ? 'groups' : 'events';
  String _targetId(Map e) => '${e[_type == 'page' ? 'page_id' : _type == 'group' ? 'group_id' : 'event_id']}';
  String _targetName(Map e) => decodeHtmlEntities('${e[_type == 'page' ? 'page_title' : _type == 'group' ? 'group_title' : 'event_title'] ?? e[_type == 'page' ? 'page_name' : _type == 'group' ? 'group_name' : 'event_title'] ?? ''}');

  Future<void> _pickVideo() async {
    final v = await adVideoPicker(context, (b) {
      if (mounted) setState(() => _uploading = b);
    });
    if (v != null && mounted) setState(() => _video = v);
  }

  Map<String, dynamic> _body() {
    _ageMin = int.tryParse(_t('age-min').text.trim()) ?? _ageMin;
    _ageMax = int.tryParse(_t('age-max').text.trim()) ?? _ageMax;
    return _bodyMap();
  }

  Map<String, dynamic> _bodyMap() => {
        if (_edit) 'id': widget.campaign!['campaign_id'].toString(),
        'campaign_title': _t('title').text.trim(),
        /* the contract (29 Dec) takes Y-m-d for both dates: the server stores its own clock's
           midnight and end of day, so a time sent from the phone is at best ignored */
        'campaign_start_date': _start == null ? '' : adsSiteStamp(_start),
        'campaign_end_date': _end == null ? '' : adsSiteStamp(_end!, endOfDay: true),
        /* a number, not a string: the budget is charged from the wallet on the server */
        'campaign_budget': num.tryParse(_t('budget').text.trim()) ?? _t('budget').text.trim(),
        'campaign_bidding': _bidding,
        'audience_gender': _gender,
        'audience_relationship': _rel,
        'ads_title': _t('ads_title').text.trim(),
        'ads_description': _t('desc').text.trim(),
        'ads_type': _type,
        'ads_url': _type == 'url' ? _t('url').text.trim() : '',
        'ads_post_url': _type == 'post' ? _t('url').text.trim() : '',
        if (_type == 'page') 'ads_page': _target,
        if (_type == 'group') 'ads_group': _target,
        if (_type == 'event') 'ads_event': _target,
        'ads_placement': _placement,
        'ads_image': _image,
        'ads_video': _video,
        'ads_allow_messages': _allowMessages ? '1' : '0',
        'campaign_objective': _objective,
        'campaign_daily_budget': num.tryParse(_t('daily').text.trim()) ?? 0,
        'ads_cta': _t('cta').text.trim(),
        'audience_countries': _countryIds.toList(),
        'audience_age_min': _ageMin,
        'audience_age_max': _ageMax,
        'audience_cities': _cityNames.join(','),
        'audience_interests': _interestIds.join(','),
      };

  Future<void> _reachCheck() async {
    final r = await _post('feed/ads/reach', _body());
    if (!mounted) return;
    final d = r['body'] is Map ? (r['body']['data']) : null;
    setState(() => _reach = (r['statusCode'] == 200 && d is Map) ? '${d['reach']}' : tr('Could not load. Try again later.'));
  }

  Future<void> _submit() async {
    if (await adsWriteClosed()) {
      if (!mounted) return;
      await showUnavailable(context, 'ads_write');
      return;
    }
    if (_busy || _uploading) return;
    final b = _body();
    final budget = double.tryParse(b['campaign_budget'].toString());
    if (b['campaign_title'].toString().isEmpty || _start == null || _end == null || budget == null || budget <= 0) {
      return setState(() => _error = tr('Fill in the title, both dates and a budget'));
    }
    if ((_type == 'page' || _type == 'group' || _type == 'event') && int.tryParse(_target) == null) {
      return setState(() => _error = tr(_type == 'page' ? 'Choose one of your pages.' : _type == 'group' ? 'Choose one of your groups.' : 'Choose one of your events.'));
    }
    if (_type == 'post' && _t('url').text.trim().isEmpty) {
      return setState(() => _error = tr('Choose one of your posts or paste its link.'));
    }
    if (_type != 'post' && _image.isEmpty && _video.isEmpty) {
      return setState(() => _error = tr('Add an image or a video for your ad.'));
    }
    final info = widget.info ?? const {};
    final unit = _bidding == 'view' ? info['cost_per_view_formatted'] : info['cost_per_click_formatted'];
    final plc = {'all': tr('Everywhere'), 'newsfeed': tr('News feed'), 'sidebar': tr('Sidebar'), 'reels': tr('Reels'), 'stories': tr('Stories')};
    final gen = {'all': tr('All'), 'male': tr('Male'), 'female': tr('Female')};
    final rel = {'all': tr('All'), 'single': tr('Single'), 'relationship': tr('In a relationship'), 'married': tr('Married')};
    final url = _t('url').text.trim();
    Map? picked;
    if (_type == 'post') {
      for (final e in _myPosts ?? const <Map>[]) {
        if ('${e['url']}' == url) picked = e;
      }
    }
    String target;
    if (_type == 'url') {
      target = url;
    } else if (_type == 'post') {
      target = '${tr('One of my posts')}: $url';
    } else {
      final nm = [for (final e in _targets?[_targetKind] ?? const <Map>[]) if (_targetId(e) == _target) _targetName(e)];
      target = '${tr(_type == 'page' ? 'One of my pages' : _type == 'group' ? 'One of my groups' : 'One of my events')}: ${nm.isEmpty ? _target : nm.first}';
    }
    final notice = [
      if (unit != null) '${_bidding == 'view' ? tr('Cost per view') : tr('Cost per click')}: $unit',
      _edit
          ? tr('Saving restarts this campaign if it was stopped. It may need approval again before it runs.')
          : (info['approval_required'] == true
              ? tr('This campaign is sent for approval first. It does not run or get charged until it is approved.')
              : tr('This campaign starts running immediately. Views or clicks are charged to your wallet balance until the budget is used.')),
    ].join('\n\n');
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => AdPreviewScreen(
        d: AdPreviewData(
          title: b['ads_title'].toString(),
          description: b['ads_description'].toString(),
          image: _image,
          video: _video,
          placement: plc[_placement] ?? _placement,
          targetLabel: target,
          audience: '${gen[_gender] ?? _gender} / ${rel[_rel] ?? _rel}',
          budget: _money(info['wallet_balance_formatted']?.toString() ?? unit?.toString() ?? '', budget),
          bidding: _bidding == 'view' ? tr('View') : tr('Click'),
          dates: '${_fmtDate(_start!)} - ${_fmtDate(_end!)}',
          notice: notice,
          isPost: _type == 'post',
          edit: _edit,
          post: picked,
        ),
      ),
    ));
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      final r = await _post(_edit ? 'feed/ads/campaign/edit' : 'feed/ads/campaign', b);
      if (r['statusCode'] != 200) error = adsErrorText(r);
    } catch (_) {
      error = tr('Could not save. Try again later.');
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  Widget _tf(String k, String label, {TextInputType? type, int lines = 1}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(key: ValueKey('ad-$k'), controller: _t(k), keyboardType: type, minLines: lines, maxLines: lines, decoration: InputDecoration(labelText: tr(label), border: const OutlineInputBorder())),
      );

  Widget _dd(String k, String label, String value, Map<String, String> items, void Function(String) on) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: DropdownButtonFormField<String>(
          key: ValueKey('ad-$k'),
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr(label), border: const OutlineInputBorder()),
          items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => on(v ?? value)),
        ),
      );

  /// The countries an ad may be shown in, from the site's own list (GET app/countries).
  Widget _countriesButton() => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: OutlinedButton.icon(
          key: const ValueKey('ad-countries'),
          onPressed: _pickCountries,
          icon: const Icon(Icons.public),
          label: Text(_countryIds.isEmpty
              ? tr('All countries')
              : '${tr('Countries')}: ${_countryIds.length}'),
        ),
      );

  Widget _optionsButton({
    required String key,
    required IconData icon,
    required String empty,
    required String label,
    required int count,
    required VoidCallback onTap,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: OutlinedButton.icon(
          key: ValueKey(key),
          onPressed: onTap,
          icon: Icon(icon),
          label: Text(count == 0 ? empty : '$label: $count'),
        ),
      );

  /// Reads one of the site's lists once, and keeps it for the rest of the form.
  Future<List<AdsOption>> _options(List<AdsOption>? cached,
      Future<List<AdsOption>> Function() fetch) async {
    if (cached != null) return cached;
    try {
      return await fetch();
    } catch (_) {
      return const <AdsOption>[];
    }
  }

  Future<void> _pickCities() async {
    final list = await _options(_cityList, adsCitiesFetcher);
    if (!mounted) return;
    setState(() => _cityList = list);
    /* a city belongs to one country: when countries are picked, only their cities are offered,
       so the pair the form sends is one the site can actually match */
    final inScope = _countryIds.isEmpty
        ? list
        : list.where((o) => _countryIds.contains(o.countryId)).toList();
    final picked = await _pickOptions(
      dialogKey: 'ad-cities-dialog',
      title: tr('Cities'),
      list: inScope,
      selected: _cityNames,
      emptyText: tr('Could not read the city list.'),
      searchHint: tr('Search cities'),
    );
    if (picked != null && mounted) {
      setState(() => _cityNames
        ..clear()
        ..addAll(picked));
    }
  }

  Future<void> _pickInterests() async {
    final list = await _options(_interestList, adsInterestsFetcher);
    if (!mounted) return;
    setState(() => _interestList = list);
    final picked = await _pickOptions(
      dialogKey: 'ad-interests-dialog',
      title: tr('Interests'),
      list: list,
      selected: _interestIds,
      emptyText: tr('Could not read the interest list.'),
      searchHint: tr('Search interests'),
    );
    if (picked != null && mounted) {
      setState(() => _interestIds
        ..clear()
        ..addAll(picked));
    }
  }

  Future<Set<String>?> _pickOptions({
    required String dialogKey,
    required String title,
    required List<AdsOption> list,
    required Set<String> selected,
    required String emptyText,
    required String searchHint,
  }) {
    final picked = Set<String>.from(selected);
    var query = '';
    return showDialog<Set<String>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setSheet) {
          final shown = query.isEmpty
              ? list
              : list
                  .where((o) =>
                      o.label.contains(query) ||
                      o.search.contains(query) ||
                      o.value.contains(query))
                  .toList();
          return AlertDialog(
            key: ValueKey(dialogKey),
            title: Text(title),
            content: SizedBox(
              width: double.maxFinite,
              height: 420,
              child: Column(children: [
                if (list.isNotEmpty)
                  TextField(
                    key: ValueKey('$dialogKey-search'),
                    decoration: InputDecoration(hintText: searchHint),
                    onChanged: (v) => setSheet(() => query = v.trim()),
                  ),
                const SizedBox(height: 6),
                Expanded(
                  child: list.isEmpty
                      ? Text(emptyText)
                      : shown.isEmpty
                          ? Text(tr('Nothing matches this search.'))
                          : ListView.builder(
                              itemCount: shown.length,
                              itemBuilder: (_, i) {
                                final o = shown[i];
                                return CheckboxListTile(
                                  key: ValueKey('$dialogKey-${o.value}'),
                                  value: picked.contains(o.value),
                                  title: Text(o.label),
                                  onChanged: (v) => setSheet(() {
                                    if (v == true) {
                                      picked.add(o.value);
                                    } else {
                                      picked.remove(o.value);
                                    }
                                  }),
                                );
                              },
                            ),
                ),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
              FilledButton(onPressed: () => Navigator.pop(c, picked), child: Text(tr('OK'))),
            ],
          );
        },
      ),
    );
  }

  Future<void> _pickCountries() async {
    if (_countryList == null) {
      try {
        _countryList = await fetchAdsCountries();
      } catch (_) {
        _countryList = const [];
      }
      if (!mounted) return;
      setState(() {});
    }
    final list = _countryList ?? const <AdsCountry>[];
    final arabic = context.locale.languageCode.startsWith('ar');
    final picked = Set<String>.from(_countryIds);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const ValueKey('ad-countries-dialog'),
        title: Text(tr('Countries')),
        content: SizedBox(
          width: double.maxFinite,
          height: 380,
          child: list.isEmpty
              ? Text(tr('Could not read the country list.'))
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final co = list[i];
                    return CheckboxListTile(
                      key: ValueKey('ad-country-${co.id}'),
                      value: picked.contains(co.id),
                      title: Text(co.label(arabic)),
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          picked.add(co.id);
                        } else {
                          picked.remove(co.id);
                        }
                      }),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('OK'))),
        ],
      ),
    );
    if (ok == true && mounted) setState(() {
      _countryIds
        ..clear()
        ..addAll(picked);
    });
  }

  Widget _targetPicker() {
    if (_targetsLoading) return const Padding(padding: EdgeInsets.only(bottom: 10), child: LinearProgressIndicator(key: ValueKey('ad-target-loading')));
    if (_targetsError != null || _targets == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Expanded(child: Text(_targetsError ?? tr('Could not load. Try again later.'), key: const ValueKey('ad-target-error'))),
          TextButton(key: const ValueKey('ad-target-retry'), onPressed: _loadTargets, child: Text(tr('Retry'))),
        ]),
      );
    }
    final items = _targets![_targetKind] ?? const <Map>[];
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(tr(_type == 'page' ? 'You do not manage any pages.' : _type == 'group' ? 'You do not manage any groups.' : 'You do not manage any events.'), key: const ValueKey('ad-target-empty')),
      );
    }
    final ids = [for (final e in items) _targetId(e)];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DropdownButtonFormField<String>(
        key: ValueKey('ad-target-$_type'),
        initialValue: ids.contains(_target) ? _target : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr(_type == 'page' ? 'Page' : _type == 'group' ? 'Group' : 'Event'), border: const OutlineInputBorder()),
        items: [for (final e in items) DropdownMenuItem(value: _targetId(e), child: Text(_targetName(e), overflow: TextOverflow.ellipsis))],
        onChanged: (v) => setState(() => _target = v ?? ''),
      ),
    );
  }

  /// The viewer's own posts (GET feed/ads/my_posts): picking one fills the
  /// post link below; the link field stays for a link the picker cannot list.
  Widget _myPostsPicker() {
    if (_myPostsLoading) return const Padding(padding: EdgeInsets.only(bottom: 10), child: LinearProgressIndicator(key: ValueKey('ad-myposts-loading')));
    if (_myPostsError != null || _myPosts == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Expanded(child: Text(_myPostsError ?? tr('Could not load. Try again later.'), key: const ValueKey('ad-myposts-error'))),
          TextButton(key: const ValueKey('ad-myposts-retry'), onPressed: _loadMyPosts, child: Text(tr('Retry'))),
        ]),
      );
    }
    final items = [for (final e in _myPosts!) if ('${e['url'] ?? ''}'.isNotEmpty) e];
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(tr('You have no posts yet.'), key: const ValueKey('ad-myposts-empty')),
      );
    }
    final current = _t('url').text.trim();
    return Padding(
      key: const ValueKey('ad-myposts'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(tr('One of my posts'), style: const TextStyle(fontWeight: FontWeight.w700))),
        for (final e in items)
          AdPostCard(
            key: ValueKey('ad-mypost-${e['post_id'] ?? e['url']}'),
            post: e,
            selected: '${e['url']}' == current,
            onTap: () => setState(() => _t('url').text = '${e['url']}'),
          ),
      ]),
    );
  }

  Widget _dateBtn(String key, String label, DateTime? d, bool start) => Expanded(
        child: OutlinedButton(
          key: ValueKey(key),
          onPressed: () => _pickDate(start),
          child: Text(d == null ? tr(label) : '${tr(label)}: ${_fmtDate(d)}', overflow: TextOverflow.ellipsis),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final info = widget.info ?? const {};
    return Scaffold(
      appBar: AppBar(title: Text(_edit ? tr('Edit campaign') : tr('New campaign'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (info['wallet_balance_formatted'] != null)
          Padding(padding: const EdgeInsets.only(bottom: 12), child: Text('${tr('Wallet balance')}: ${info['wallet_balance_formatted']}', style: const TextStyle(fontWeight: FontWeight.w700))),
        _tf('title', 'Campaign title'),
        Row(children: [_dateBtn('ad-start', 'Start', _start, true), const SizedBox(width: 8), _dateBtn('ad-end', 'End', _end, false)]),
        const SizedBox(height: 10),
        _tf('budget', 'Budget', type: const TextInputType.numberWithOptions(decimal: true)),
        _dd('bidding', 'Pay per', _bidding, {'click': tr('Click'), 'view': tr('View')}, (v) => _bidding = v),
        _dd('objective', 'Goal', _objective, {
          'awareness': tr('Awareness'),
          'traffic': tr('Traffic'),
          'engagement': tr('Engagement'),
          'video_views': tr('Video views'),
          'messages': tr('Messages'),
        }, (v) => _objective = v),
        _tf('daily', 'Daily budget (optional)', type: const TextInputType.numberWithOptions(decimal: true)),
        _dd('placement', 'Where to show', _placement,
            {'all': tr('Everywhere'), 'newsfeed': tr('News feed'), 'sidebar': tr('Sidebar'), 'reels': tr('Reels'), 'stories': tr('Stories')}, (v) => _placement = v),
        _dd('type', 'Ad target', _type, {'url': tr('Website link'), 'post': tr('One of my posts'), 'page': tr('One of my pages'), 'group': tr('One of my groups'), 'event': tr('One of my events')}, (v) {
          _type = v;
          _target = '';
          if ((v == 'page' || v == 'group' || v == 'event') && _targets == null) WidgetsBinding.instance.addPostFrameCallback((_) => _loadTargets());
          if (v == 'post' && _myPosts == null) WidgetsBinding.instance.addPostFrameCallback((_) => _loadMyPosts());
        }),
        if (_type == 'url') _tf('url', 'Link', type: TextInputType.url),
        if (_type == 'post') ...[
          _myPostsPicker(),
          _tf('url', 'Post link', type: TextInputType.url),
        ],
        if (_type == 'page' || _type == 'group' || _type == 'event') _targetPicker(),
        _tf('ads_title', 'Ad title'),
        _tf('desc', 'Ad description', lines: 3),
        _tf('cta', 'Call to action (optional)'),
        OutlinedButton.icon(
          key: const ValueKey('ad-image'),
          onPressed: _uploading ? null : _pickImage,
          icon: _uploading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.photo),
          label: Text(_image.isEmpty ? tr('Add an image') : tr('Image added')),
        ),
        if (_type != 'post') ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey('ad-video'),
            onPressed: _uploading ? null : _pickVideo,
            icon: const Icon(Icons.videocam_outlined),
            label: Text(_video.isEmpty ? tr('Add a video') : tr('Video added')),
          ),
          if (_placement == 'reels' || _placement == 'stories')
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr('Reels and Stories ads can use a video. Add a video, an image, or both.'), key: const ValueKey('ad-video-hint'), style: Theme.of(context).textTheme.bodySmall)),
        ],
        const SizedBox(height: 10),
        _dd('gender', 'Audience gender', _gender, {'all': tr('All'), 'male': tr('Male'), 'female': tr('Female')}, (v) => _gender = v),
        _dd('rel', 'Audience relationship', _rel, {
          'all': tr('All'),
          'single': tr('Single'),
          'relationship': tr('In a relationship'),
          'married': tr('Married'),
          'complicated': tr('Complicated'),
          'separated': tr('Separated'),
          'divorced': tr('Divorced'),
          'widowed': tr('Widowed'),
        }, (v) => _rel = v),
        _countriesButton(),
        Row(children: [
          Expanded(child: _tf('age-min', 'Age from', type: TextInputType.number)),
          const SizedBox(width: 8),
          Expanded(child: _tf('age-max', 'Age to', type: TextInputType.number)),
        ]),
        _optionsButton(
          key: 'ad-cities',
          icon: Icons.location_city,
          empty: tr('All cities'),
          label: tr('Cities'),
          count: _cityNames.length,
          onTap: _pickCities,
        ),
        _optionsButton(
          key: 'ad-interests',
          icon: Icons.interests_outlined,
          empty: tr('All interests'),
          label: tr('Interests'),
          count: _interestIds.length,
          onTap: _pickInterests,
        ),
        SwitchListTile(
          key: const ValueKey('ad-allow-messages'),
          contentPadding: EdgeInsets.zero,
          value: _allowMessages,
          onChanged: (v) => setState(() => _allowMessages = v),
          title: Text(tr('Allow people to message from the ad')),
        ),
        Row(children: [
          /* the Arabic label is wider than the row at phone width: the button gives way, the
             reach figure never does */
          Flexible(
            child: TextButton(
                key: const ValueKey('ad-reach'),
                onPressed: _reachCheck,
                child: Text(tr('Check potential reach'), overflow: TextOverflow.ellipsis)),
          ),
          if (_reach != null) Text(_reach!, key: const ValueKey('ad-reach-value'), style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
      ]),
      /* the error and the submit button sit outside the list: the form is long, and a button that
         has to be scrolled to is a button people miss, and a refusal that is scrolled off is a
         refusal nobody reads */
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_error!,
                  key: const ValueKey('ad-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          FilledButton(
            key: const ValueKey('ad-submit'),
            onPressed: (_busy || _uploading) ? null : _submit,
            child: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(_edit ? tr('Save') : tr('Create campaign')),
          ),
        ]),
      ),
    );
  }
}

/// Stop, resume or delete one of the viewer's own campaigns after an explicit confirmation.
/// Returns true when the server accepted the change.
Future<bool> campaignAction(BuildContext context, Map c, String action, {AdsPost? post}) async {
  if (await adsWriteClosed()) {
    if (!context.mounted) return false;
    await showUnavailable(context, 'ads_write');
    return false;
  }
  final send = post ?? defaultAdsPost;
  final id = c['campaign_id'].toString();
  final msg = {
    'stop': tr('Stop this campaign?'),
    'resume': tr('Resume this campaign? Views or clicks will be charged to your wallet balance again.'),
    'delete': tr('Delete this campaign? This cannot be undone.'),
  }[action]!;
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      key: const ValueKey('ad-action-confirm'),
      content: Text(msg),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
        FilledButton(key: const ValueKey('ad-action-yes'), onPressed: () => Navigator.pop(context, true), child: Text(tr('Confirm'))),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  final r = await send(action == 'delete' ? 'feed/ads/campaign/delete' : 'feed/ads/campaign/status', {'id': id, if (action != 'delete') 'active': action == 'resume' ? '1' : '0'});
  if (!context.mounted) return false;
  if (r['statusCode'] != 200) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(adsErrorText(r))));
    return false;
  }
  return true;
}


/// Budget in the site's own currency symbol, taken from an already formatted amount, in the site's
/// order: the amount, a non-breaking space, then the symbol.
String _money(String sample, double v) => moneyText(sample, v);
