import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import '../feed/account_overview_screens.dart' show loadSettings;

/// The account's own identity: username, email, phone, password and two-factor.
///
/// Read: GET feed/settings, the same call every other settings screen uses. Write: POST
/// feed/settings/account with a section and the current password, because the site will not change
/// any of these without it. One endpoint for all five so the app carries no rules of its own: the
/// site decides what is valid and says why in its own words.
///
/// A 404 means the site has not opened the route yet, and the screen says so instead of pretending
/// the row is editable. Nothing here is ever re-sent on an unknown answer.

/// Test seam: the settings read. Returns the data map of GET feed/settings like loadSettings.
Future<Map?> Function() accountReader = loadSettings;

/// Test seam: GET feed/settings/account, the route that documents the two-factor block (type,
/// requirements, QR and the code field). feed/settings carries only the older flat three fields.
Future<Map<String, dynamic>?> Function() accountDetailReader = () async {
  try {
    final r = await sendAPIRequest(kAccountEndpoint);
    if (r['statusCode'] != 200) return null;
    final b = r['body'];
    if (b is! Map) return null;
    final d = b['data'];
    return d is Map ? Map<String, dynamic>.from(d) : null;
  } catch (_) {
    return null;
  }
};

/// Test seam: the write. (endpoint, body) -> response like sendAPIRequest.
Future<Map<String, dynamic>> Function(String endpoint, Map<String, dynamic> body) accountWriter =
    (endpoint, body) => sendAPIRequest(endpoint, method: 'POST', body: body);

const kAccountEndpoint = 'feed/settings/account';

/// The site's own password route. GET feed/settings/account documents it, fields and all:
/// `{"password": {"endpoint": "POST /feed/settings/password", "fields": ["current","new","confirm"]}}`.
/// The account route never took a password change, and asking it to was one of the 400s.
const kPasswordEndpoint = 'feed/settings/password';

class AccountSecurityScreen extends StatefulWidget {
  const AccountSecurityScreen({super.key});

  @override
  State<AccountSecurityScreen> createState() => _AccountSecurityScreenState();
}

class _AccountSecurityScreenState extends State<AccountSecurityScreen> {
  bool _loading = true;
  String? _loadError;
  Map<String, dynamic> _account = const {};
  Map<String, dynamic> _security = const {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final d = await accountReader();
      if (!mounted) return;
      if (d == null || d['_unavailable'] != null) {
        setState(() {
          _loading = false;
          _loadError = tr('This service is not available right now.');
        });
        return;
      }
      /* the two-factor block lives on feed/settings/account, not on feed/settings: read it there.
         If that read fails, the three flat fields feed/settings does carry still describe the same
         state, so the row shows the truth rather than disappearing. */
      final detail = await accountDetailReader();
      if (!mounted) return;
      final security = Map<String, dynamic>.from((d['security'] as Map?) ?? const {});
      final block = detail?['two_factor'];
      if (block is Map) {
        security['two_factor'] = Map<String, dynamic>.from(block);
      } else if (security['two_factor'] == null && security['two_factor_available'] != null) {
        security['two_factor'] = <String, dynamic>{
          'available': security['two_factor_available'],
          'type': security['two_factor_type'],
          'enabled': security['two_factor_enabled'],
          'requires': const <String>[],
        };
      }
      /* feed/settings names the person but does not carry their email or phone; the account route
         does. Merged here so the rows show the site's own values instead of blanks. */
      final account = Map<String, dynamic>.from((d['account'] as Map?) ?? const {});
      if (detail != null) {
        for (final pair in const [
          ['user_email', 'email'],
          ['user_phone', 'phone'],
          ['user_name', 'username'],
        ]) {
          final current = '${account[pair[0]] ?? ''}'.trim();
          final fallback = '${detail[pair[1]] ?? ''}'.trim();
          if (current.isEmpty && fallback.isNotEmpty) account[pair[0]] = fallback;
        }
      }
      setState(() {
        _account = account;
        _security = security;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = tr('Could not load. Try again later.');
        });
      }
    }
  }

  Future<bool> _send(Map<String, dynamic> body) => _sendTo(kAccountEndpoint, body);

  Future<bool> _sendTo(String endpoint, Map<String, dynamic> body) async {
    setState(() => _saving = true);
    try {
      final r = await accountWriter(endpoint, body);
      if (!mounted) return false;
      final code = r['statusCode'];
      final b = r['body'];
      final message = b is Map ? (b['message'] ?? b['error'])?.toString() : null;
      if (code == 200 && b is Map && b['status'] == 'success') {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(tr('Saved'))));
        await _load();
        return true;
      }
      setState(() => _saving = false);
      if (code == 404) {
        _tell(tr('This service is not available right now.'));
      } else if (message != null && message.isNotEmpty) {
        /* the site's own words: a wrong password and a taken username read differently */
        _tell(message);
      } else {
        _tell(tr('Not confirmed. Check before trying again.'));
      }
      return false;
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        _tell(tr('Not confirmed. Check before trying again.'));
      }
      return false;
    }
  }

  void _tell(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _editUsername() async {
    final v = await _askText(title: tr('Username'), key: 'acct_username');
    if (v == null) return;
    final pw = await _askPassword(key: 'acct_username_password');
    if (pw == null) return;
    /* the site's field names, proven against the live route: `user_name` is not one of them, and a
       body carrying only unknown keys answers 400 «لا يوجد ما يتم تحديثه» */
    await _send({'username': v, 'password': pw});
  }

  Future<void> _editEmail() async {
    final v = await _askText(title: tr('Email'), key: 'acct_email', keyboard: TextInputType.emailAddress);
    if (v == null) return;
    final pw = await _askPassword(key: 'acct_email_password');
    if (pw == null) return;
    await _send({'email': v, 'password': pw});
  }

  Future<void> _editPhone() async {
    final v = await _askText(title: tr('Phone'), key: 'acct_phone', keyboard: TextInputType.phone);
    if (v == null) return;
    final pw = await _askPassword(key: 'acct_phone_password');
    if (pw == null) return;
    await _send({'phone': v, 'password': pw});
  }

  Future<void> _editPassword() async {
    final pw = await _askPassword(key: 'acct_password_current', title: tr('Current password'));
    if (pw == null) return;
    final next = await _askPassword(key: 'acct_password_new', title: tr('New password'));
    if (next == null) return;
    await _sendTo(kPasswordEndpoint, {'current': pw, 'new': next, 'confirm': next});
  }

  Future<String?> _askText({required String title, required String key, TextInputType? keyboard}) =>
      showDialog<String>(
        context: context,
        builder: (_) => _Prompt(title: title, fieldKey: key, keyboard: keyboard),
      );

  Future<String?> _askPassword({required String key, String? title}) => showDialog<String>(
        context: context,
        builder: (_) => _Prompt(title: title ?? tr('Your current password'), fieldKey: key, obscure: true),
      );

  /* ---- two-factor -----------------------------------------------------------------------
     The site decides every part of it: `available` (whether the feature exists for this site),
     `type` (a site setting, not the person's choice), `requires` (what must be finished first),
     and the endpoint/fields to post. The app reads that block and carries no rules of its own.
     After a change it re-reads the account: the POST's own reply still carried the old `enabled`. */

  static bool _flag(dynamic v) => v == true || v == 1 || v == '1';

  Map<String, dynamic> get _twoFactorBlock => _security['two_factor'] is Map
      ? Map<String, dynamic>.from(_security['two_factor'] as Map)
      : const <String, dynamic>{};

  String _requireLabel(String r) => switch (r) {
        'email_verified' => tr('Confirm your email address'),
        'phone' => tr('Add a phone number'),
        'phone_verified' => tr('Confirm your phone number'),
        _ => r,
      };

  String _missingSentence(List<String> requires) =>
      '${tr('To turn it on, finish these first:')} ${requires.map(_requireLabel).join('، ')}';

  String _twoFactorSubtitle(bool enabled, String type, List<String> requires) {
    if (requires.isNotEmpty) return _missingSentence(requires);
    if (enabled) return tr('On');
    return switch (type) {
      'google' => tr('By code from Google Authenticator'),
      'sms' => tr('By code sent to your phone'),
      'email' => tr('By code sent to your email'),
      _ => tr('Off'),
    };
  }

  Future<void> _toggleTwoFactor(
      bool on, String type, List<String> requires, String qrUrl) async {
    /* a missing requirement is the site's own list, said in the person's words, and nothing is
       posted: the row stays where the server says it is */
    if (on && requires.isNotEmpty) {
      _tell(_missingSentence(requires));
      return;
    }
    if (on && type == 'google') {
      final code = await showDialog<String>(
        context: context,
        builder: (_) => _TwoFactorPrompt(qrUrl: qrUrl),
      );
      if (code == null || code.trim().isEmpty) return;
      await _sendTo(kAccountEndpoint, {'two_factor_enabled': true, 'gcode': code.trim()});
      return;
    }
    await _sendTo(kAccountEndpoint, {'two_factor_enabled': on});
  }

  @override
  Widget build(BuildContext context) {
    final tf = _twoFactorBlock;
    final tfAvailable = _flag(tf['available']);
    final tfEnabled = _flag(tf['enabled']);
    final tfType = '${tf['type'] ?? ''}';
    final tfRequires = tf['requires'] is List
        ? List<String>.from((tf['requires'] as List).map((e) => '$e'))
        : const <String>[];
    final tfQr = '${tf['qr_url'] ?? ''}';
    return Scaffold(
      appBar: AppBar(title: Text(tr('Account and security'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_loadError!),
                  TextButton(key: const Key('acct_retry'), onPressed: _load, child: Text(tr('Retry'))),
                ]))
              : ListView(children: [
                  ListTile(
                    key: const Key('acct_row_username'),
                    leading: const Icon(Icons.alternate_email),
                    title: Text(tr('Username')),
                    subtitle: Text(cleanServerText(_account['user_name'])),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _saving ? null : _editUsername,
                  ),
                  ListTile(
                    key: const Key('acct_row_email'),
                    leading: const Icon(Icons.mail_outline),
                    title: Text(tr('Email')),
                    subtitle: Text(cleanServerText(_account['user_email'])),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _saving ? null : _editEmail,
                  ),
                  ListTile(
                    key: const Key('acct_row_phone'),
                    leading: const Icon(Icons.phone_outlined),
                    title: Text(tr('Phone')),
                    /* a phone number reads left to right even in an Arabic screen: without this the
                       leading + lands at the wrong end and it reads 201000000227+ */
                    subtitle: Directionality(
                      textDirection: ui.TextDirection.ltr,
                      child: Text(cleanServerText(_account['user_phone']),
                          textAlign: TextAlign.end),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _saving ? null : _editPhone,
                  ),
                  ListTile(
                    key: const Key('acct_row_password'),
                    leading: const Icon(Icons.lock_outline),
                    title: Text(tr('Password')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _saving ? null : _editPassword,
                  ),
                  /* hidden outright when the site says the feature is off there: a row that
                     cannot do anything is worse than no row */
                  if (tfAvailable)
                    SwitchListTile(
                      key: const Key('acct_two_factor'),
                      secondary: const Icon(Icons.verified_user_outlined),
                      title: Text(tr('Two-factor authentication')),
                      subtitle: Text(_twoFactorSubtitle(tfEnabled, tfType, tfRequires)),
                      value: tfEnabled,
                      onChanged:
                          _saving ? null : (v) => _toggleTwoFactor(v, tfType, tfRequires, tfQr),
                    ),
                ]),
    );
  }
}

/// One field in a dialog. It owns its controller so the field outlives the dialog's closing
/// animation: a controller disposed the moment showDialog returns is still being painted.
class _Prompt extends StatefulWidget {
  final String title;
  final String fieldKey;
  final bool obscure;
  final TextInputType? keyboard;
  const _Prompt({required this.title, required this.fieldKey, this.obscure = false, this.keyboard});

  @override
  State<_Prompt> createState() => _PromptState();
}

class _PromptState extends State<_Prompt> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: Key(widget.fieldKey),
        controller: _c,
        autofocus: true,
        obscureText: widget.obscure,
        keyboardType: widget.keyboard,
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
        FilledButton(
          key: Key('${widget.fieldKey}_ok'),
          onPressed: () {
            final v = widget.obscure ? _c.text : _c.text.trim();
            if (v.isEmpty) return;
            Navigator.pop(context, v);
          },
          child: Text(tr('Save')),
        ),
      ],
    );
  }
}

/// Asks for the six-digit code Google Authenticator shows, with the site's own QR beside it so the
/// account can be added without leaving the app. Nothing is sent from here: the caller posts.
class _TwoFactorPrompt extends StatefulWidget {
  final String qrUrl;
  const _TwoFactorPrompt({required this.qrUrl});

  @override
  State<_TwoFactorPrompt> createState() => _TwoFactorPromptState();
}

class _TwoFactorPromptState extends State<_TwoFactorPrompt> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final qr = widget.qrUrl.trim();
    return AlertDialog(
      title: Text(tr('Turn on two-factor authentication')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (qr.isNotEmpty) ...[
          Center(
            child: Image.network(
              qr,
              key: const Key('acct_two_factor_qr'),
              height: 160,
              width: 160,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
          const SizedBox(height: 8),
          Text(tr('Scan this code in Google Authenticator')),
          const SizedBox(height: 12),
        ],
        Text(tr('Enter the 6-digit code')),
        TextField(
          key: const Key('acct_two_factor_code'),
          controller: _c,
          autofocus: true,
          keyboardType: TextInputType.number,
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
        FilledButton(
          key: const Key('acct_two_factor_ok'),
          onPressed: () => Navigator.pop(context, _c.text),
          child: Text(tr('Turn on')),
        ),
      ],
    );
  }
}
