import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';

/// The site's own monetisation settings, read and saved through one route:
/// `GET feed/settings/monetization` and `POST feed/settings/monetization`.
///
/// The site keeps the value of every field the app does not send, so the save carries only what
/// the viewer changed. The app never decides who may monetise: `can_monetize_content` and
/// `verification_required` are the site's answers and are shown as they are.
Future<Map<String, dynamic>> Function() monetizationRequest =
    () async => await sendAPIRequest('feed/settings/monetization');
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) monetizationSaveRequest =
    (body) async => await sendAPIRequest('feed/settings/monetization', method: 'POST', body: body);

String _s(dynamic v) => v == null ? '' : '$v'.trim();

bool _b(dynamic v) => v == true || '${v ?? ''}' == '1' || '${v ?? ''}'.toLowerCase() == 'true';

class MonetizationSettingsScreen extends StatefulWidget {
  const MonetizationSettingsScreen({super.key});

  @override
  State<MonetizationSettingsScreen> createState() => _MonetizationSettingsScreenState();
}

class _MonetizationSettingsScreenState extends State<MonetizationSettingsScreen> {
  bool _loading = true, _failed = false, _saving = false;
  String _error = '';

  bool _canMonetize = false, _enabled = false, _discountEnabled = false;
  bool _verificationRequired = false, _userVerified = false, _withdrawEnabled = false;
  String _balance = '', _minWithdrawal = '';
  List<Map> _plans = const [];

  final _percent = TextEditingController(), _chat = TextEditingController(), _call = TextEditingController();

  /// What the form opened with, so an untouched field is never re-sent.
  final _was = <String, String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _percent.dispose();
    _chat.dispose();
    _call.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final r = await monetizationRequest();
      final body = r['body'];
      final root = body is Map ? Map<String, dynamic>.from(body) : const <String, dynamic>{};
      final d = root['data'] is Map ? Map<String, dynamic>.from(root['data'] as Map) : root;
      if (r['statusCode'] != 200) {
        if (mounted) setState(() {
          _loading = false;
          _failed = true;
        });
        return;
      }
      if (!mounted) return;
      setState(() {
        _canMonetize = _b(d['can_monetize_content']);
        _enabled = _b(d['monetization_enabled']);
        _discountEnabled = _b(d['discount_enabled']);
        _verificationRequired = _b(d['verification_required']);
        _userVerified = _b(d['user_verified']);
        _withdrawEnabled = _b(d['withdraw_enabled']);
        _balance = _s(d['balance']);
        _minWithdrawal = _s(d['min_withdrawal']);
        _plans = [for (final p in (d['plans'] as List? ?? const [])) if (p is Map) Map.from(p)];
        _percent.text = _s(d['discount_percent']);
        _chat.text = _s(d['chat_price']);
        _call.text = _s(d['call_price']);
        _was
          ..['enabled'] = _enabled ? '1' : '0'
          ..['discount_enabled'] = _discountEnabled ? '1' : '0'
          ..['discount_percent'] = _percent.text
          ..['chat_price'] = _chat.text
          ..['call_price'] = _call.text;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Map<String, dynamic> _changedBody() {
    final body = <String, dynamic>{};
    if ((_enabled ? '1' : '0') != _was['enabled']) body['enabled'] = _enabled ? '1' : '0';
    if ((_discountEnabled ? '1' : '0') != _was['discount_enabled']) {
      body['discount_enabled'] = _discountEnabled ? '1' : '0';
    }
    if (_percent.text.trim() != _was['discount_percent']) body['discount_percent'] = _percent.text.trim();
    if (_chat.text.trim() != _was['chat_price']) body['chat_price'] = _chat.text.trim();
    if (_call.text.trim() != _was['call_price']) body['call_price'] = _call.text.trim();
    return body;
  }

  Future<void> _save() async {
    if (_saving) return;
    final body = _changedBody();
    if (body.isEmpty) {
      setState(() => _error = tr('Nothing changed'));
      return;
    }
    if (body.containsKey('discount_percent')) {
      final p = int.tryParse('${body['discount_percent']}');
      if (p == null || p < 1 || p > 99) {
        setState(() => _error = tr('The discount percentage has to be between 1 and 99'));
        return;
      }
    }
    setState(() {
      _saving = true;
      _error = '';
    });
    String error = '';
    try {
      final r = await monetizationSaveRequest(body);
      if (r['statusCode'] != 200) {
        final b = r['body'];
        error = (b is Map ? (b['message'] ?? b['error']) : null)?.toString() ?? tr('Could not save');
      }
    } catch (_) {
      error = tr('Could not save');
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (error.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Saved'))));
      await _load();
      return;
    }
    setState(() => _error = error);
  }

  @override
  Widget build(BuildContext context) {
    final blocked = _verificationRequired && !_userVerified;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Monetization'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(tr('Could not load. Try again later.'), key: const Key('monetization_error')),
                  TextButton(onPressed: _load, child: Text(tr('Retry'))),
                ]))
              : ListView(padding: const EdgeInsets.all(16), children: [
                  if (!_canMonetize)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(tr('Your account cannot monetize content on this site.'),
                          key: const Key('monetization_not_allowed')),
                    ),
                  if (blocked)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(tr('You need to verify your account before you can monetize.'),
                          key: const Key('monetization_needs_verification'),
                          style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ),
                  SwitchListTile(
                    key: const Key('monetization_enabled'),
                    value: _enabled,
                    onChanged: _canMonetize && !blocked ? (v) => setState(() => _enabled = v) : null,
                    title: Text(tr('Monetize my content')),
                    subtitle: Text(tr('Paid posts, subscriptions and paid messages')),
                  ),
                  SwitchListTile(
                    key: const Key('monetization_discount'),
                    value: _discountEnabled,
                    onChanged: _canMonetize && !blocked ? (v) => setState(() => _discountEnabled = v) : null,
                    title: Text(tr('Discount for subscribers')),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('monetization_percent'),
                    controller: _percent,
                    enabled: _canMonetize && !blocked,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                        labelText: tr('Discount percent (1-99)'), border: const OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('monetization_chat'),
                    controller: _chat,
                    enabled: _canMonetize && !blocked,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr('Price of a paid message'), border: const OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('monetization_call'),
                    controller: _call,
                    enabled: _canMonetize && !blocked,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr('Price of a paid call'), border: const OutlineInputBorder()),
                  ),
                  const SizedBox(height: 16),
                  if (_balance.isNotEmpty || _minWithdrawal.isNotEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          if (_balance.isNotEmpty) Text('${tr('Balance')}: $_balance'),
                          if (_minWithdrawal.isNotEmpty) Text('${tr('Minimum withdrawal')}: $_minWithdrawal'),
                          if (!_withdrawEnabled) Text(tr('Withdrawals are closed on this site right now.'),
                              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                        ]),
                      ),
                    ),
                  if (_plans.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(tr('Your plans'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    for (final p in _plans)
                      ListTile(
                        dense: true,
                        title: Text(_s(p['title'] ?? p['name'])),
                        trailing: Text(_s(p['price'])),
                      ),
                  ],
                  if (_error.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(_error, key: const Key('monetization_save_error'),
                          style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ),
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const Key('monetization_save'),
                    onPressed: (_saving || !_canMonetize || blocked) ? null : _save,
                    child: _saving
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(tr('Save')),
                  ),
                ]),
    );
  }
}
