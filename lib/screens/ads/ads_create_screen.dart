import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../utilities/ads_api.dart';
import '../../utilities/ads_countries.dart';
import '../../utilities/functions.dart';
import '../feed/ad_campaign_screens.dart' show adsWriteClosed, showUnavailable;

/// Test seams. Replaceable in tests.
Future<AdsCampaigns> Function() adsFormPricingLoader = fetchAdsCampaigns;
Future<List<AdsCountry>> Function() adsCountriesLoader = fetchAdsCountries;
Future<AdsWriteResult> Function(Map<String, dynamic> body) adsCreate = createAdsCampaign;
Future<AdsWriteResult> Function(Map<String, dynamic> body) adsEdit = editAdsCampaign;
Future<String?> Function(BuildContext, void Function(bool)) adsImageUpload = _pickAndUploadImage;
Future<String?> Function(BuildContext, void Function(bool)) adsVideoUpload = _pickAndUploadVideo;

/// A picture through the site's own upload handler: `type=photos`, `handle=x-image`, one file.
/// The answer's `data` is the stored path, which is what `ads_image` takes.
Future<String?> _pickAndUploadImage(BuildContext context, void Function(bool) busy) async {
  final x = await ImagePicker().pickImage(source: ImageSource.gallery);
  if (x == null) return null;
  return uploadImage(context: context, file: x, handle: 'x-image', multiple: false, setUploadingState: busy);
}

/// A video through the same handler: `type=video`, `handle=x-video`, one request, up to 100 MB.
/// The answer's `data` is the stored path, which is what `ads_video` takes.
Future<String?> _pickAndUploadVideo(BuildContext context, void Function(bool) busy) async {
  final x = await ImagePicker().pickVideo(source: ImageSource.gallery);
  if (x == null) return null;
  busy(true);
  try {
    final response = await sendAPIRequest(
      'data/upload',
      method: 'UPLOAD',
      body: <String, String>{
        'type': 'video',
        'handle': 'x-video',
        'multiple': 'false',
        'name': x.name,
        'guid': getGUID(),
      },
      files: [x.path],
    );
    final data = response['body'] is Map ? response['body']['data'] : null;
    if (response['statusCode'] == 200 && data is String && data.isNotEmpty) return data;
    final message = response['body'] is Map ? response['body']['message'] : null;
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${message ?? tr('The video did not upload')}')));
    }
    return null;
  } finally {
    busy(false);
  }
}

const _adsTypes = ['url', 'post', 'page', 'group', 'event'];
const _placements = ['newsfeed', 'sidebar', 'reels', 'stories', 'all'];
const _biddings = ['click', 'view'];

/// The four calls to action the site accepts (contract 2026-12-23). Any other value comes back as
/// `learn`, so the app offers exactly these and never invents one.
const _ctas = ['learn', 'visit', 'buy', 'contact'];

/// The relationship states the site accepts, narrowed to the five the owner asked for. The
/// contract also lists `relationship`, `complicated` and `separated`; a campaign already saved
/// with one of those keeps its value (it is added to the row when the form loads) instead of being
/// silently reset to «الكل».
const _relationships = ['all', 'single', 'married', 'divorced', 'widowed'];

String _relationshipLabel(String v) {
  switch (v) {
    case 'single':
      return tr('Single');
    case 'married':
      return tr('Married');
    case 'divorced':
      return tr('Divorced');
    case 'widowed':
      return tr('Widowed');
    case 'all':
    default:
      return tr('Everyone');
  }
}

String _ctaLabel(String v) {
  switch (v) {
    case 'visit':
      return tr('Visit the site');
    case 'buy':
      return tr('Buy now');
    case 'contact':
      return tr('Contact us');
    case 'learn':
    default:
      return tr('Find out more');
  }
}

String _adsTypeLabel(String t) {
  switch (t) {
    case 'url':
      return tr('A link');
    case 'post':
      return tr('A post');
    case 'page':
      return tr('A page');
    case 'group':
      return tr('A group');
    case 'event':
      return tr('An event');
    default:
      return t;
  }
}

String _placementLabel(String p) {
  switch (p) {
    case 'newsfeed':
      return tr('News feed');
    case 'sidebar':
      return tr('Sidebar');
    case 'reels':
      return tr('Reels');
    case 'stories':
      return tr('Stories');
    case 'all':
      return tr('All placements');
    default:
      return p;
  }
}

/// Create a campaign, or edit one, through the site's own routes and field names.
///
/// The create route takes the site's wall-clock strings (`YYYY-MM-DD HH:MM:SS`, Africa/Cairo) and
/// the upload path the media route returned; a full URL is refused by the module. The review step
/// shows the balance the site reported, the budget about to be held and what the app expects to be
/// left, marked as the app's own estimate: the final figures are the ones the site answers with.
class AdsCreateScreen extends StatefulWidget {
  /// When set, the same form edits that campaign (POST ads/edit with the changed fields only).
  final Map<String, dynamic>? campaign;
  const AdsCreateScreen({super.key, this.campaign});

  @override
  State<AdsCreateScreen> createState() => _AdsCreateScreenState();
}

class _AdsCreateScreenState extends State<AdsCreateScreen> {
  AdsPricing? _pricing;
  String? _loadError;

  String _objective = '';
  String _adsType = 'url';
  String _placement = 'all';
  String _bidding = 'click';
  String _cta = 'learn';
  String _gender = 'all';
  String _relationship = 'all';
  int _ageMin = 0;
  int _ageMax = 0;
  bool _allowMessages = true;

  final _title = TextEditingController();
  final _description = TextEditingController();
  final _url = TextEditingController();
  final _postUrl = TextEditingController();
  final _targetId = TextEditingController();
  final _budget = TextEditingController();
  final _dailyBudget = TextEditingController();
  final _cities = TextEditingController();
  final _interests = TextEditingController();
  /* The site's own city list and interest categories. Both arrive from the site (the contract's
     endpoints); until they are published the lists stay empty and the two text fields below are
     what the form shows. No copy of either list lives in the app. */
  List<AdsOption> _cityOptions = const [];
  List<AdsOption> _interestOptions = const [];
  final Set<String> _pickedCities = {};
  final Set<String> _pickedInterests = {};
  final _citySearch = TextEditingController();

  /// The city list narrowed by what was typed, matched against every spelling the site sends
  /// (`name_ar`, `name_en`, aliases, key, matches). Empty text means the whole list.
  List<AdsOption> _filteredCities() {
    final q = _citySearch.text.trim().toLowerCase();
    if (q.isEmpty) return _cityOptions;
    return [for (final o in _cityOptions) if (o.search.contains(q)) o];
  }

  DateTime? _start;
  DateTime? _end;
  String _image = '';
  String _video = '';
  bool _uploading = false;
  List<AdsCountry> _countries = const [];
  final Set<String> _pickedCountries = {};
  bool _saving = false;
  String? _error;

  bool get _editing => widget.campaign != null;

  @override
  void initState() {
    super.initState();
    final c = widget.campaign;
    if (c != null) {
      _objective = '${c['objective'] ?? ''}';
      _adsType = _adsTypes.contains('${c['ads_type']}') ? '${c['ads_type']}' : 'url';
      _placement = _placements.contains('${c['placement']}') ? '${c['placement']}' : 'all';
      _bidding = _biddings.contains('${c['bidding']}') ? '${c['bidding']}' : 'click';
      _cta = _ctas.contains('${c['cta']}') ? '${c['cta']}' : 'learn';
      final creative = c['creative'] is Map ? Map<String, dynamic>.from(c['creative'] as Map) : const <String, dynamic>{};
      final target = c['target'] is Map ? Map<String, dynamic>.from(c['target'] as Map) : const <String, dynamic>{};
      final audience = c['audience'] is Map ? Map<String, dynamic>.from(c['audience'] as Map) : const <String, dynamic>{};
      _title.text = '${creative['title'] ?? ''}';
      _description.text = '${creative['description'] ?? ''}';
      _image = '${creative['image'] ?? ''}';
      _video = '${creative['video'] ?? ''}';
      _url.text = '${target['url'] ?? ''}';
      _postUrl.text = '${target['post_url'] ?? ''}';
      _targetId.text = '${target[_adsType] ?? ''}';
      _budget.text = adsNum(c, 'budget')?.toString() ?? '';
      _dailyBudget.text = adsNum(c, 'daily_budget')?.toString() ?? '';
      _gender = '${audience['gender'] ?? 'all'}';
      _relationship = '${audience['relationship'] ?? ''}'.trim();
      if (_relationship.isEmpty) _relationship = 'all';
      _ageMin = (adsNum(audience, 'age_min') ?? 0).toInt();
      _ageMax = (adsNum(audience, 'age_max') ?? 0).toInt();
      _allowMessages = adsBool(target, 'allow_messages');
      _start = _parseSiteDate('${c['start_date'] ?? ''}');
      _end = _parseSiteDate('${c['end_date'] ?? ''}');
      final countries = audience['countries'];
      if (countries is List) {
        for (final c in countries) {
          if (c != null) _pickedCountries.add('$c');
        }
      }
      _cities.text = audience['cities'] is List ? (audience['cities'] as List).join(',') : '${audience['cities'] ?? ''}';
      _interests.text = audience['interests'] is List ? (audience['interests'] as List).join(',') : '${audience['interests'] ?? ''}';
      _pickedCities
        ..clear()
        ..addAll(_cities.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty));
      _pickedInterests
        ..clear()
        ..addAll(_interests.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty));
    }
    _load();
    _loadAudienceLists();
  }

  Future<void> _loadAudienceLists() async {
    try {
      final results = await Future.wait([adsCitiesFetcher(), adsInterestsFetcher()]);
      if (!mounted) return;
      setState(() {
        _cityOptions = results[0];
        _interestOptions = results[1];
      });
    } catch (_) {
      /* no lists: the text fields stay, and the form still sends what was typed */
    }
  }

  @override
  void dispose() {
    for (final c in [_title, _description, _url, _postUrl, _targetId, _budget, _dailyBudget, _cities, _interests, _citySearch]) {
      c.dispose();
    }
    super.dispose();
  }

  DateTime? _parseSiteDate(String v) {
    final s = v.trim();
    if (s.length < 10) return null;
    return DateTime.tryParse(s.replaceFirst(' ', 'T'));
  }

  Future<void> _load() async {
    try {
      final all = await adsFormPricingLoader();
      List<AdsCountry> countries = const [];
      try {
        countries = await adsCountriesLoader();
      } catch (_) {
        /* the picker stays empty and the form says so; nothing else on the screen depends on it */
      }
      if (!mounted) return;
      setState(() => _countries = countries);
      setState(() {
        _pricing = all.pricing;
        if (_objective.isEmpty) {
          final list = all.pricing.objectives;
          _objective = list.isNotEmpty ? list.first : 'reach';
        }
        if (_budget.text.isEmpty) {
          final min = all.pricing.minBudget;
          if (min != null) _budget.text = '$min';
        }
      });
    } on AdsException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    } catch (e) {
      if (mounted) setState(() => _loadError = '$e');
    }
  }

  Future<void> _pickCountries() async {
    final picked = await showDialog<Set<String>>(
      context: context,
      builder: (c) => _CountryPicker(countries: _countries, selected: _pickedCountries),
    );
    if (picked != null && mounted) {
      setState(() {
        _pickedCountries
          ..clear()
          ..addAll(picked);
      });
    }
  }

  Future<void> _pickDate(bool start) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: (start ? _start : _end) ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (d != null && mounted) setState(() => start ? _start = d : _end = d);
  }

  Future<void> _pickImage() async {
    final path = await adsImageUpload(context, (v) {
      if (mounted) setState(() => _uploading = v);
    });
    if (path != null && mounted) setState(() => _image = path);
  }


  AdsDraft _draft() => AdsDraft(
        cta: _cta,
        title: _title.text.trim(),
        description: _description.text.trim(),
        objective: _objective,
        bidding: _bidding,
        adsType: _adsType,
        placement: _placement,
        url: _url.text.trim(),
        postUrl: _postUrl.text.trim(),
        targetId: _targetId.text.trim(),
        image: _image,
        video: _video,
        start: _start,
        end: _end,
        budget: num.tryParse(_budget.text.trim()),
        dailyBudget: num.tryParse(_dailyBudget.text.trim()),
        countries: _pickedCountries.toList(),
        gender: _gender,
        relationship: _relationship,
        cities: _cityOptions.isEmpty ? _cities.text.trim() : _pickedCities.join(','),
        interests: _interestOptions.isEmpty ? _interests.text.trim() : _pickedInterests.join(','),
        ageMin: _ageMin,
        ageMax: _ageMax,
        allowMessages: _allowMessages,
      );

  Map<String, dynamic> _body() => _draft().toJson();

  String? _validate() {
    if (_title.text.trim().isEmpty) return tr('Give the campaign a title.');
    if (_budget.text.trim().isEmpty) return tr('Enter a budget.');
    final budget = num.tryParse(_budget.text.trim());
    final min = _pricing?.minBudget;
    if (budget == null) return tr('The budget must be a number.');
    if (min != null && budget < min) return '${tr('The smallest budget is')} ${_pricing?.minBudgetFormatted ?? min}';
    if (_start == null || _end == null) return tr('Choose the start and end dates.');
    if (!_end!.isAfter(_start!)) return tr('The end must come after the start.');
    if (_adsType == 'url' && _url.text.trim().isEmpty) return tr('Enter the link the ad opens.');
    if (_adsType != 'url' && _targetId.text.trim().isEmpty && _postUrl.text.trim().isEmpty) {
      return tr('Choose what the ad opens.');
    }
    if (_image.isEmpty && _video.isEmpty) return tr('Add an image or a video.');
    return null;
  }

  /// The app's own estimate for the review line, and only that: the site's answer after saving is
  /// the figure that counts, and it replaces this one.
  String? _estimateAfterHold() {
    final balance = _pricing?.walletBalance;
    final budget = num.tryParse(_budget.text.trim());
    if (balance == null || budget == null) return null;
    return (balance - budget).toStringAsFixed(2);
  }

  Future<void> _submit() async {
    final bad = _validate();
    if (bad != null) {
      setState(() => _error = bad);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const ValueKey('ads-review-dialog'),
        title: Text(_editing ? tr('Save the changes?') : tr('Create the campaign?')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${tr('Budget')}: ${_budget.text.trim()}'),
          const SizedBox(height: 4),
          Text('${tr('Ads balance now')}: ${_pricing?.walletFormatted ?? '-'}'),
          const SizedBox(height: 4),
          Text('${tr('Expected balance after the hold')}: ${_estimateAfterHold() ?? '-'}',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text(
            '${tr('The site holds the budget when the campaign is created and returns what is left when it stops.')} '
            '${_pricing?.approvalRequired == true ? tr('It waits for the site\'s review before it runs.') : ''}',
            style: const TextStyle(fontSize: 12),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          FilledButton(
            key: const ValueKey('ads-confirm'),
            onPressed: () => Navigator.pop(c, true),
            child: Text(_editing ? tr('Save') : tr('Create')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (await adsWriteClosed()) {
      if (mounted) await showUnavailable(context, 'ads_write');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final body = _body();
      final AdsWriteResult r;
      if (_editing) {
        final c = widget.campaign!;
        final changed = <String, dynamic>{'campaign_id': '${c['campaign_id']}'};
        final before = _originalBody(c);
        for (final e in body.entries) {
          if ('${before[e.key] ?? ''}' != '${e.value}') changed[e.key] = e.value;
        }
        r = await adsEdit(changed);
      } else {
        r = await adsCreate(body);
      }
      if (!mounted) return;
      final held = r.pricing.walletFormatted;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_editing
            ? tr('The campaign was saved')
            : (r.approvalRequired
                ? tr('The campaign was created and is waiting for review')
                : tr('The campaign was created'))),
      ));
      if (held.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${tr('Ads balance now')}: $held')));
      }
      Navigator.pop(context, true);
    } on AdsException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// The campaign as this form would send it, so an edit sends only what a person changed.
  Map<String, dynamic> _originalBody(Map<String, dynamic> c) {
    final creative = c['creative'] is Map ? Map<String, dynamic>.from(c['creative'] as Map) : const <String, dynamic>{};
    final target = c['target'] is Map ? Map<String, dynamic>.from(c['target'] as Map) : const <String, dynamic>{};
    final audience = c['audience'] is Map ? Map<String, dynamic>.from(c['audience'] as Map) : const <String, dynamic>{};
    String stamp(DateTime? d, {bool endOfDay = false}) {
      if (d == null) return '';
      final at = DateTime(d.year, d.month, d.day, endOfDay ? 23 : 0, endOfDay ? 59 : 0, endOfDay ? 59 : 0);
      return adsSiteNow(now: at.toUtc().subtract(const Duration(hours: 2)));
    }

    final b = <String, dynamic>{
      'campaign_title': '${c['title'] ?? ''}',
      'campaign_start_date': stamp(_parseSiteDate('${c['start_date'] ?? ''}')),
      'campaign_end_date': stamp(_parseSiteDate('${c['end_date'] ?? ''}'), endOfDay: true),
      'campaign_budget': adsNum(c, 'budget')?.toString() ?? '',
      'campaign_daily_budget': adsNum(c, 'daily_budget')?.toString() ?? '',
      'campaign_bidding': '${c['bidding'] ?? ''}',
      'ads_cta': _cta,
      'campaign_objective': '${c['objective'] ?? ''}',
      'ads_type': '${c['ads_type'] ?? ''}',
      'ads_placement': '${c['placement'] ?? ''}',
      'ads_title': '${creative['title'] ?? ''}',
      'ads_description': '${creative['description'] ?? ''}',
      'audience_countries': _pickedCountries.toList(),
      'audience_gender': '${audience['gender'] ?? ''}',
      'audience_relationship': '${audience['relationship'] ?? ''}'.trim().isEmpty
          ? 'all'
          : '${audience['relationship']}',
      'audience_age_min': '${(adsNum(audience, 'age_min') ?? 0).toInt()}',
      'audience_age_max': '${(adsNum(audience, 'age_max') ?? 0).toInt()}',
      'audience_cities': audience['cities'] is List ? (audience['cities'] as List).join(',') : '${audience['cities'] ?? ''}',
      'audience_interests': audience['interests'] is List ? (audience['interests'] as List).join(',') : '${audience['interests'] ?? ''}',
      'ads_allow_messages': adsBool(target, 'allow_messages') ? '1' : '0',
    };
    if ('${creative['image'] ?? ''}'.isNotEmpty) b['ads_image'] = '${creative['image']}';
    if ('${creative['video'] ?? ''}'.isNotEmpty) b['ads_video'] = '${creative['video']}';
    if ('${target['url'] ?? ''}'.isNotEmpty) b['ads_url'] = '${target['url']}';
    if ('${target['post_url'] ?? ''}'.isNotEmpty) b['ads_post_url'] = '${target['post_url']}';
    return b;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? tr('Edit the campaign') : tr('New campaign'))),
      body: _loadError != null && _pricing == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_loadError!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _load, child: Text(tr('Try again'))),
                ]),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                _section(tr('What the campaign is for')),
                _chips(
                  key: 'ads-objective',
                  values: _pricing?.objectives.isNotEmpty == true ? _pricing!.objectives : const ['reach', 'traffic', 'engagement'],
                  selected: _objective,
                  label: (v) => v,
                  onPick: (v) => setState(() => _objective = v),
                ),
                const SizedBox(height: 8),
                _chips(
                  key: 'ads-bidding',
                  values: _biddings,
                  selected: _bidding,
                  label: (v) => v == 'click'
                      ? '${tr('Per click')} ${_pricing?.perClickFormatted ?? ''}'
                      : '${tr('Per view')} ${_pricing?.perViewFormatted ?? ''}',
                  onPick: (v) => setState(() => _bidding = v),
                ),
                const SizedBox(height: 8),
                _chips(
                  key: 'ads-cta',
                  values: _ctas,
                  selected: _cta,
                  label: _ctaLabel,
                  onPick: (v) => setState(() => _cta = v),
                ),
                const SizedBox(height: 16),
                _section(tr('What the ad shows')),
                _chips(
                  key: 'ads-type',
                  values: _adsTypes,
                  selected: _adsType,
                  label: _adsTypeLabel,
                  onPick: (v) => setState(() => _adsType = v),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('ads-title-field'),
                  controller: _title,
                  decoration: InputDecoration(labelText: tr('Ad title'), border: const OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('ads-description-field'),
                  controller: _description,
                  maxLines: 3,
                  decoration: InputDecoration(labelText: tr('Ad text'), border: const OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                if (_adsType == 'url')
                  TextField(
                    key: const ValueKey('ads-url-field'),
                    controller: _url,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(labelText: tr('The link it opens'), border: const OutlineInputBorder()),
                  )
                else if (_adsType == 'post')
                  TextField(
                    key: const ValueKey('ads-post-field'),
                    controller: _postUrl,
                    decoration: InputDecoration(labelText: tr('The post (link or number)'), border: const OutlineInputBorder()),
                  )
                else
                  TextField(
                    key: const ValueKey('ads-target-field'),
                    controller: _targetId,
                    decoration: InputDecoration(labelText: tr('Its number on the site'), border: const OutlineInputBorder()),
                  ),
                const SizedBox(height: 8),
                Row(children: [
                  OutlinedButton.icon(
                    key: const ValueKey('ads-pick-image'),
                    onPressed: _uploading ? null : _pickImage,
                    icon: const Icon(Icons.image_outlined),
                    label: Text(_image.isEmpty ? tr('Add an image') : tr('Change the image')),
                  ),
                  const SizedBox(width: 8),
                  if (_uploading) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  if (_image.isNotEmpty)
                    Expanded(child: Text(_image, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  OutlinedButton.icon(
                    key: const ValueKey('ads-pick-video'),
                    onPressed: _uploading
                        ? null
                        : () async {
                            final path = await adsVideoUpload(context, (v) {
                              if (mounted) setState(() => _uploading = v);
                            });
                            if (path != null && mounted) setState(() => _video = path);
                          },
                    icon: const Icon(Icons.videocam_outlined),
                    label: Text(_video.isEmpty ? tr('Add a video') : tr('Change the video')),
                  ),
                  const SizedBox(width: 8),
                  if (_video.isNotEmpty)
                    Expanded(child: Text(_video, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant))),
                ]),
                const SizedBox(height: 16),
                _section(tr('Budget and duration')),
                Row(children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('ads-budget-field'),
                      controller: _budget,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                          labelText: tr('Total budget'), helperText: '${tr('Smallest')} ${_pricing?.minBudgetFormatted ?? ''}',
                          border: const OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('ads-daily-budget-field'),
                      controller: _dailyBudget,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: tr('Daily limit'), border: const OutlineInputBorder()),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('ads-start-date'),
                      onPressed: () => _pickDate(true),
                      child: Text(_start == null ? tr('Start date') : adsDateOnly(adsSiteNow(now: _start!.toUtc().subtract(const Duration(hours: 2))))),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('ads-end-date'),
                      onPressed: () => _pickDate(false),
                      child: Text(_end == null ? tr('End date') : adsDateOnly(adsSiteNow(now: _end!.toUtc().subtract(const Duration(hours: 2))))),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                _chips(
                  key: 'ads-placement',
                  values: _placements,
                  selected: _placement,
                  label: _placementLabel,
                  onPick: (v) => setState(() => _placement = v),
                ),
                const SizedBox(height: 16),
                _section(tr('Who sees it')),
                _chips(
                  key: 'ads-gender',
                  values: _pricing?.genders.isNotEmpty == true ? _pricing!.genders : const ['all', 'male', 'female'],
                  selected: _gender,
                  label: (v) => v == 'all' ? tr('Everyone') : (v == 'male' ? tr('Men') : tr('Women')),
                  onPick: (v) => setState(() => _gender = v),
                ),
                const SizedBox(height: 8),
                _chips(
                  key: 'ads-relationship',
                  values: _relationships.contains(_relationship)
                      ? _relationships
                      : [..._relationships, _relationship],
                  selected: _relationship,
                  label: _relationshipLabel,
                  onPick: (v) => setState(() => _relationship = v),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Text('${tr('Age')}: ${_ageMin == 0 ? tr('Any') : _ageMin} - ${_ageMax == 0 ? tr('Any') : _ageMax}'),
                  Expanded(
                    child: RangeSlider(
                      key: const ValueKey('ads-age'),
                      values: RangeValues(_ageMin.toDouble(), _ageMax == 0 ? 99 : _ageMax.toDouble()),
                      min: 13,
                      max: 99,
                      divisions: 86,
                      labels: RangeLabels('$_ageMin', '${_ageMax == 0 ? 99 : _ageMax}'),
                      onChanged: (v) => setState(() {
                        _ageMin = v.start.round();
                        _ageMax = v.end.round() >= 99 ? 0 : v.end.round();
                      }),
                    ),
                  ),
                ]),
                SwitchListTile(
                  key: const ValueKey('ads-allow-messages'),
                  value: _allowMessages,
                  onChanged: (v) => setState(() => _allowMessages = v),
                  title: Text(tr('Allow messages from the ad')),
                ),
                Row(children: [
                  OutlinedButton.icon(
                    key: const ValueKey('ads-pick-countries'),
                    onPressed: _countries.isEmpty ? null : _pickCountries,
                    icon: const Icon(Icons.public),
                    label: Text(_pickedCountries.isEmpty
                        ? tr('All countries')
                        : '${_pickedCountries.length} ${tr('countries')}'),
                  ),
                ]),
                if (_countries.isEmpty)
                  Text(tr('The country list could not be read. The campaign will run in all countries.'),
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                const SizedBox(height: 12),
                /* Cities and interests: the site's own lists once its endpoints answer. Until then
                   the two text fields are what the form shows, and an empty one means everyone. */
                if (_cityOptions.isEmpty)
                  TextField(
                    key: const ValueKey('ads-cities-field'),
                    controller: _cities,
                    decoration: InputDecoration(
                      labelText: tr('Cities, separated by commas'),
                      helperText: tr('Arabic city names, for example: Cairo, Giza'),
                      border: const OutlineInputBorder(),
                    ),
                  )
                else
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    TextField(
                      key: const ValueKey('ads-city-search'),
                      controller: _citySearch,
                      decoration: InputDecoration(
                        labelText: tr('Search a city'),
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 6),
                    _multiChips(
                      key: 'ads-cities',
                      options: _filteredCities(),
                      picked: _pickedCities,
                      label: tr('Cities'),
                      emptyNote: tr('All cities'),
                    ),
                  ]),
                const SizedBox(height: 8),
                if (_interestOptions.isEmpty)
                  TextField(
                    key: const ValueKey('ads-interests-field'),
                    controller: _interests,
                    decoration: InputDecoration(
                      labelText: tr('Interests (category numbers), separated by commas'),
                      helperText: tr('For example: 3,7 — empty means everyone'),
                      border: const OutlineInputBorder(),
                    ),
                  )
                else
                  _multiChips(
                    key: 'ads-interests',
                    options: _interestOptions,
                    picked: _pickedInterests,
                    label: tr('Interests'),
                    emptyNote: tr('All interests'),
                  ),
                const SizedBox(height: 20),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(_error!, key: const ValueKey('ads-form-error'), style: TextStyle(color: scheme.error)),
                  ),
                FilledButton(
                  key: const ValueKey('ads-review'),
                  onPressed: _saving ? null : _submit,
                  child: Text(_editing ? tr('Save the campaign') : tr('Review and create')),
                ),
                const SizedBox(height: 8),
                Text(
                  tr('The site holds the budget when the campaign is created. Approval happens on the site, not here.'),
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
    );
  }

  /// A multi-select over the site's own list: tapping toggles one entry, and nothing picked means
  /// the campaign is not narrowed by this at all.
  Widget _multiChips({
    required String key,
    required List<AdsOption> options,
    required Set<String> picked,
    required String label,
    required String emptyNote,
  }) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Wrap(
          key: ValueKey(key),
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final o in options)
              FilterChip(
                key: ValueKey('$key-${o.value}'),
                label: Text(o.label),
                selected: picked.contains(o.value),
                onSelected: (on) => setState(() {
                  if (on) {
                    picked.add(o.value);
                  } else {
                    picked.remove(o.value);
                  }
                }),
              ),
          ],
        ),
        if (picked.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(emptyNote, style: const TextStyle(fontSize: 11)),
          ),
      ]);

  Widget _section(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
      );

  Widget _chips({
    required String key,
    required List<String> values,
    required String selected,
    required String Function(String) label,
    required void Function(String) onPick,
  }) =>
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final v in values)
          ChoiceChip(
            key: ValueKey('$key-$v'),
            selected: selected == v,
            label: Text(label(v)),
            onSelected: (_) => onPick(v),
          ),
      ]);
}


/// The site's own country list, searchable, with the ones already picked kept in place.
class _CountryPicker extends StatefulWidget {
  final List<AdsCountry> countries;
  final Set<String> selected;
  const _CountryPicker({required this.countries, required this.selected});

  @override
  State<_CountryPicker> createState() => _CountryPickerState();
}

class _CountryPickerState extends State<_CountryPicker> {
  late final Set<String> _chosen = {...widget.selected};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final shown = _query.isEmpty
        ? widget.countries
        : [for (final c in widget.countries) if (c.label(arabic).toLowerCase().contains(_query.toLowerCase())) c];
    return AlertDialog(
      title: Text(tr('Countries')),
      content: SizedBox(
        width: 360,
        height: 420,
        child: Column(children: [
          TextField(
            key: const ValueKey('ads-country-search'),
            decoration: InputDecoration(hintText: tr('Search'), prefixIcon: const Icon(Icons.search)),
            onChanged: (v) => setState(() => _query = v),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: shown.length,
              itemBuilder: (c, i) {
                final country = shown[i];
                final on = _chosen.contains(country.id);
                return CheckboxListTile(
                  key: ValueKey('ads-country-${country.id}'),
                  dense: true,
                  value: on,
                  title: Text(country.label(arabic)),
                  onChanged: (v) => setState(() => v == true ? _chosen.add(country.id) : _chosen.remove(country.id)),
                );
              },
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(
          key: const ValueKey('ads-countries-all'),
          onPressed: () => setState(_chosen.clear),
          child: Text(tr('All countries')),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
        FilledButton(
          key: const ValueKey('ads-countries-done'),
          onPressed: () => Navigator.pop(context, _chosen),
          child: Text(tr('Done')),
        ),
      ],
    );
  }
}
