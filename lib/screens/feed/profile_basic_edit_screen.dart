import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import '../settings/account_security_screen.dart' show AccountSecurityScreen;

/// Basic profile fields and custom fields (contract: GET feed/profile/fields, write through
/// POST feed/profile/edit with section "basic" or "other"; partial bodies, the site's own
/// validation messages). Username is shown here, not edited: it needs the current password, and the
/// account screen has that form, so this row opens it instead of sending anyone to the website.
/// Names are offered only when the server marks them editable
/// (the site ignores names when it shows usernames). selectbox values are option indexes
/// ("none" clears), multipleselectbox values are arrays of indexes.
/// Nothing here is token-tested yet.

/// Test seam: the fields read.
Future<Map<String, dynamic>> Function() profileFieldsReader = () => sendAPIRequest('feed/profile/fields');

/// Test seam: the countries read (the contract points country options at GET /app/countries).
Future<Map<String, dynamic>> Function() profileCountriesReader = () => sendAPIRequest('app/countries');

/// Test seam: the write. (body) -> response like sendAPIRequest.
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) profileFieldsWriter =
    (body) => sendAPIRequest('feed/profile/edit', method: 'POST', body: body);

const _relationshipOptions = ['single', 'relationship', 'married', 'complicated', 'separated', 'divorced', 'widowed'];

class ProfileBasicEditScreen extends StatefulWidget {
  const ProfileBasicEditScreen({super.key});

  @override
  State<ProfileBasicEditScreen> createState() => _ProfileBasicEditScreenState();
}

class _ProfileBasicEditScreenState extends State<ProfileBasicEditScreen> {
  bool _loading = true;
  bool _failed = false;
  Map<String, dynamic> _basic = {};
  List<Map<String, dynamic>> _custom = [];
  List<Map<String, dynamic>> _countries = [];
  String _username = '';

  final _firstname = TextEditingController();
  final _lastname = TextEditingController();
  final _website = TextEditingController();
  String? _gender;
  String? _country;
  String _relationship = 'none';
  int? _byear, _bmonth, _bday;
  final Map<String, TextEditingController> _fc = {}; // fld_<id> text controllers
  final Map<String, String> _fsel = {}; // fld_<id> selectbox value (index or 'none')
  final Map<String, Set<String>> _fmulti = {}; // fld_<id> selected indexes

  bool _savingBasic = false;
  bool _savingOther = false;
  bool _savedBasic = false;
  bool _savedOther = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _firstname.dispose();
    _lastname.dispose();
    _website.dispose();
    for (final c in _fc.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await profileFieldsReader();
      if (!mounted) return;
      final d = r['statusCode'] == 200 && r['body'] is Map ? r['body']['data'] : null;
      if (d is! Map || d['basic'] is! Map) {
        setState(() { _loading = false; _failed = true; });
        return;
      }
      final b = Map<String, dynamic>.from(d['basic'] as Map);
      final cf = [for (final x in (d['custom_fields'] as List? ?? [])) if (x is Map) Map<String, dynamic>.from(x)];
      _username = (d['username'] is Map ? d['username']['value'] : null)?.toString() ?? '';
      _firstname.text = (b['firstname'] is Map ? b['firstname']['value'] : null)?.toString() ?? '';
      _lastname.text = (b['lastname'] is Map ? b['lastname']['value'] : null)?.toString() ?? '';
      _website.text = (b['website'] is Map ? b['website']['value'] : null)?.toString() ?? '';
      if (b['gender'] is Map) _gender = b['gender']['value']?.toString();
      if (b['country'] is Map) _country = b['country']['value']?.toString();
      if (b['relationship'] is Map) _relationship = (b['relationship']['value'] ?? 'none').toString();
      if (b['birthdate'] is Map) {
        final bd = b['birthdate'] as Map;
        _byear = int.tryParse('${bd['year']}');
        _bmonth = int.tryParse('${bd['month']}');
        _bday = int.tryParse('${bd['day']}');
        if (_byear == 0) _byear = null;
        if (_bmonth == 0) _bmonth = null;
        if (_bday == 0) _bday = null;
      }
      for (final f in cf) {
        final k = '${f['key']}';
        if (f['type'] == 'selectbox') {
          _fsel[k] = (f['value'] ?? 'none').toString();
        } else if (f['type'] == 'multipleselectbox') {
          _fmulti[k] = {for (final v in (f['value'] as List? ?? [])) v.toString()};
        } else {
          _fc[k] = TextEditingController(text: (f['value'] ?? '').toString());
        }
      }
      setState(() {
        _basic = b;
        _custom = cf;
        _loading = false;
      });
      if (b['country'] is Map) _loadCountries();
    } catch (_) {
      if (mounted) setState(() { _loading = false; _failed = true; });
    }
  }

  Future<void> _loadCountries() async {
    try {
      final r = await profileCountriesReader();
      if (!mounted) return;
      final l = r['statusCode'] == 200 && r['body'] is Map ? r['body']['data'] : null;
      if (l is List) {
        setState(() => _countries = [for (final x in l) if (x is Map) Map<String, dynamic>.from(x)]);
      }
    } catch (_) {}
  }

  Map<String, dynamic> _basicFields() {
    final b = _basic;
    final out = <String, dynamic>{};
    if (b['firstname'] is Map && b['firstname']['editable'] == true) out['firstname'] = _firstname.text.trim();
    if (b['lastname'] is Map && b['lastname']['editable'] == true) out['lastname'] = _lastname.text.trim();
    if (b['gender'] is Map && (b['gender']['enabled'] == true || b['gender']['enabled'] == 1)) {
      if (_gender != null && _gender!.isNotEmpty) out['gender'] = _gender;
    }
    if (b['country'] is Map && _country != null && _country!.isNotEmpty) out['country'] = _country;
    if (b['birthdate'] is Map && _byear != null && _bmonth != null && _bday != null) {
      out['birth_year'] = '$_byear';
      out['birth_month'] = '$_bmonth';
      out['birth_day'] = '$_bday';
    }
    if (b['relationship'] is Map) out['relationship'] = _relationship;
    if (b['website'] is Map) out['website'] = _website.text.trim();
    return out;
  }

  Map<String, dynamic> _otherFields() {
    final out = <String, dynamic>{};
    for (final f in _custom) {
      final k = '${f['key']}';
      if (f['type'] == 'selectbox') {
        out[k] = _fsel[k] ?? 'none';
      } else if (f['type'] == 'multipleselectbox') {
        out[k] = (_fmulti[k] ?? {}).toList()..sort();
      } else {
        out[k] = _fc[k]?.text ?? '';
      }
    }
    return out;
  }

  Future<void> _save(String section) async {
    final isBasic = section == 'basic';
    if (isBasic ? _savingBasic : _savingOther) return;
    setState(() {
      if (isBasic) { _savingBasic = true; _savedBasic = false; } else { _savingOther = true; _savedOther = false; }
    });
    String? error;
    bool unknown = false;
    try {
      final r = await profileFieldsWriter({
        'section': section,
        'fields': isBasic ? _basicFields() : _otherFields(),
      });
      final code = r['statusCode'];
      final body = r['body'];
      if (code == 200 && body is Map && body['status'] == 'success') {
        error = null;
      } else if ((code == 400 || code == 403) && body is Map && '${body['message'] ?? ''}'.isNotEmpty) {
        /* the site refused with its own validation message: nothing saved, edits stay */
        error = '${body['message']}';
      } else {
        /* unknown outcome: the edit may have landed - never auto-resend */
        unknown = true;
      }
    } catch (_) {
      unknown = true;
    }
    if (!mounted) return;
    setState(() {
      if (isBasic) { _savingBasic = false; _savedBasic = error == null && !unknown; } else { _savingOther = false; _savedOther = error == null && !unknown; }
    });
    if (error != null || unknown) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(error ?? tr('Not confirmed. Check your profile before trying again.')),
          action: SnackBarAction(label: tr('Retry'), onPressed: () => _save(section)),
        ));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return Scaffold(appBar: AppBar(title: Text(tr('Basic info'))), body: const Center(child: CircularProgressIndicator()));
    if (_failed) {
      return Scaffold(
        appBar: AppBar(title: Text(tr('Basic info'))),
        body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('Could not load')),
          TextButton(
            key: const ValueKey('pf-retry'),
            onPressed: () => setState(() { _loading = true; _failed = false; _load(); }),
            child: Text(tr('Retry')),
          ),
        ])),
      );
    }
    final b = _basic;
    final namesEditable = (b['firstname'] is Map && b['firstname']['editable'] == true) || (b['lastname'] is Map && b['lastname']['editable'] == true);
    final genderOn = b['gender'] is Map && (b['gender']['enabled'] == true || b['gender']['enabled'] == 1);
    final genders = [for (final g in (b['gender'] is Map ? b['gender']['options'] as List? ?? [] : [])) if (g is Map) g];
    final bd = b['birthdate'] is Map ? b['birthdate'] as Map : null;
    final yearMin = int.tryParse('${bd?['year_min']}') ?? 1905;
    final yearMax = int.tryParse('${bd?['year_max']}') ?? 2015;
    final relOpts = [for (final o in (b['relationship'] is Map ? b['relationship']['options'] as List? ?? const [] : const [])) o.toString()];

    Widget saveRow(String section, bool saving, bool saved) => Align(
          alignment: AlignmentDirectional.centerEnd,
          child: FilledButton(
            key: ValueKey('pf-save-$section'),
            onPressed: saving ? null : () => _save(section),
            child: saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(saved ? tr('Saved') : tr('Save')),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: Text(tr('Basic info'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (_username.isNotEmpty)
          ListTile(
            key: const ValueKey('pf-username'),
            contentPadding: EdgeInsets.zero,
            title: Text('@$_username'),
            subtitle: Text(tr('Change it in Account and security, with your password')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const AccountSecurityScreen())),
          ),
        if (namesEditable) ...[
          if (b['firstname'] is Map && b['firstname']['editable'] == true)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TextField(
                key: const ValueKey('pf-firstname'),
                controller: _firstname,
                maxLength: int.tryParse('${b['firstname']['max']}') ,
                decoration: InputDecoration(labelText: tr('First name'), border: const OutlineInputBorder()),
                onChanged: (_) => setState(() => _savedBasic = false),
              ),
            ),
          if (b['lastname'] is Map && b['lastname']['editable'] == true)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TextField(
                key: const ValueKey('pf-lastname'),
                controller: _lastname,
                maxLength: int.tryParse('${b['lastname']['max']}'),
                decoration: InputDecoration(labelText: tr('Last name'), border: const OutlineInputBorder()),
                onChanged: (_) => setState(() => _savedBasic = false),
              ),
            ),
        ],
        if (genderOn)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: DropdownButtonFormField<String>(
              key: const ValueKey('pf-gender'),
              initialValue: _gender,
              decoration: InputDecoration(labelText: tr('Gender'), border: const OutlineInputBorder()),
              items: [for (final g in genders) DropdownMenuItem(value: '${g['id']}', child: Text(tr(cleanServerText('${g['name'] ?? ''}')))),
              ],
              onChanged: (v) => setState(() { _gender = v; _savedBasic = false; }),
            ),
          ),
        if (b['country'] is Map && _countries.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: DropdownButtonFormField<String>(
              key: const ValueKey('pf-country'),
              initialValue: _country,
              decoration: InputDecoration(labelText: tr('Country'), border: const OutlineInputBorder()),
              items: [for (final c in _countries) DropdownMenuItem(value: '${c['country_id'] ?? c['id']}', child: Text(cleanServerText('${c['country_name'] ?? c['name'] ?? ''}')))],
              onChanged: (v) => setState(() { _country = v; _savedBasic = false; }),
            ),
          ),
        if (bd != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  key: const ValueKey('pf-byear'),
                  initialValue: _byear,
                  decoration: InputDecoration(labelText: tr('Year'), border: const OutlineInputBorder()),
                  items: [for (var y = yearMax; y >= yearMin; y--) DropdownMenuItem(value: y, child: Text('$y'))],
                  onChanged: (v) => setState(() { _byear = v; _savedBasic = false; }),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<int>(
                  key: const ValueKey('pf-bmonth'),
                  initialValue: _bmonth,
                  decoration: InputDecoration(labelText: tr('Month'), border: const OutlineInputBorder()),
                  items: [for (var m = 1; m <= 12; m++) DropdownMenuItem(value: m, child: Text('$m'))],
                  onChanged: (v) => setState(() { _bmonth = v; _savedBasic = false; }),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<int>(
                  key: const ValueKey('pf-bday'),
                  initialValue: _bday,
                  decoration: InputDecoration(labelText: tr('Day'), border: const OutlineInputBorder()),
                  items: [for (var d2 = 1; d2 <= 31; d2++) DropdownMenuItem(value: d2, child: Text('$d2'))],
                  onChanged: (v) => setState(() { _bday = v; _savedBasic = false; }),
                ),
              ),
            ]),
          ),
        if (b['relationship'] is Map)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: DropdownButtonFormField<String>(
              key: const ValueKey('pf-relationship'),
              initialValue: _relationship,
              decoration: InputDecoration(labelText: tr('Relationship'), border: const OutlineInputBorder()),
              items: [
                DropdownMenuItem(value: 'none', child: Text(tr('None'))),
                for (final o in (relOpts.isEmpty ? _relationshipOptions : relOpts)) DropdownMenuItem(value: o, child: Text(tr(o))),
              ],
              onChanged: (v) => setState(() { _relationship = v ?? 'none'; _savedBasic = false; }),
            ),
          ),
        if (b['website'] is Map)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextField(
              key: const ValueKey('pf-website'),
              controller: _website,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(labelText: tr('Website'), border: const OutlineInputBorder()),
              onChanged: (_) => setState(() => _savedBasic = false),
            ),
          ),
        saveRow('basic', _savingBasic, _savedBasic),
        if (_custom.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text(tr('Other info'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final f in _custom) _customField(f),
          saveRow('other', _savingOther, _savedOther),
        ],
        const SizedBox(height: 24),
      ]),
    );
  }

  Widget _customField(Map<String, dynamic> f) {
    final k = '${f['key']}';
    final label = '${f['label'] ?? k}' + (f['mandatory'] == true || f['mandatory'] == 1 ? ' *' : '');
    final opts = [for (final o in (f['options'] as List? ?? [])) o.toString()];
    switch (f['type']) {
      case 'selectbox':
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: DropdownButtonFormField<String>(
            key: ValueKey('pf-$k'),
            initialValue: _fsel[k] ?? 'none',
            decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
            items: [
              DropdownMenuItem(value: 'none', child: Text(tr('None'))),
              for (var i = 0; i < opts.length; i++) DropdownMenuItem(value: '$i', child: Text(opts[i])),
            ],
            onChanged: (v) => setState(() { _fsel[k] = v ?? 'none'; _savedOther = false; }),
          ),
        );
      case 'multipleselectbox':
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: InputDecorator(
            decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
            child: Wrap(spacing: 6, children: [
              for (var i = 0; i < opts.length; i++)
                FilterChip(
                  key: ValueKey('pf-$k-$i'),
                  label: Text(opts[i]),
                  selected: _fmulti[k]?.contains('$i') ?? false,
                  onSelected: (on) => setState(() {
                    final s = _fmulti[k] ??= {};
                    on ? s.add('$i') : s.remove('$i');
                    _savedOther = false;
                  }),
                ),
            ]),
          ),
        );
      case 'textarea':
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            key: ValueKey('pf-$k'),
            controller: _fc[k],
            maxLines: 3,
            maxLength: int.tryParse('${f['length']}'),
            decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
            onChanged: (_) => setState(() => _savedOther = false),
          ),
        );
      default: // textbox
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            key: ValueKey('pf-$k'),
            controller: _fc[k],
            maxLength: int.tryParse('${f['length']}'),
            decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
            onChanged: (_) => setState(() => _savedOther = false),
          ),
        );
    }
  }
}
