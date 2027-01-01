import 'dart:ui' as ui show TextDirection;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart' show sendAPIRequest;
import '../feed/profile_basic_edit_screen.dart';
import 'verification_screen.dart';

/// The site's own account settings, as GET feed/settings/account describes it and as
/// users/settings.php?edit=account draws it: the first and last name, the username, and the current
/// password the site demands before it changes anything («تحتاج إلى إدخال كلمة مرورك الحالية لفحص
/// الأمان»). Nothing here sends the person to the website: the same route the site posts to is the
/// one this screen posts to, so the two can never disagree about what was saved.
///
/// The route answers with the email and the phone number as well now (proven live as 194), so both
/// are drawn and posted; `email_change_sends_verification` and `phone_hint` come from the same
/// answer rather than being assumed here.
///
/// Test seams: replace the two calls.
Future<Map<String, dynamic>> Function() accountDetailsRequest = () async =>
    Map<String, dynamic>.from(await sendAPIRequest('feed/settings/account'));

Future<Map<String, dynamic>> Function(Map<String, dynamic> body) accountSaveRequest =
    (body) async => Map<String, dynamic>.from(
        await sendAPIRequest('feed/settings/account', method: 'POST', body: body));

/// POST feed/settings/password {current, new, confirm}. Test seam.
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) passwordChangeRequest =
    (body) async => Map<String, dynamic>.from(
        await sendAPIRequest('feed/settings/password', method: 'POST', body: body));

String _s(dynamic v) => v == null ? '' : v.toString();

class AccountDetailsScreen extends StatefulWidget {
  const AccountDetailsScreen({super.key, this.onVerifiedTap});

  /// Test seam: the badge block's button. The default opens the site's verification screen.
  final VoidCallback? onVerifiedTap;

  @override
  State<AccountDetailsScreen> createState() => _AccountDetailsScreenState();
}

class _AccountDetailsScreenState extends State<AccountDetailsScreen> {
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _cur = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  /// True after the site's country refusal («Select valid country»): the country the site holds
  /// for this member is missing or unusable, and it is set on the profile's basic information, not
  /// on this form. The screen says so and offers that field instead of retrying the save.
  bool _countryMissing = false;
  String _phoneHint = '';
  bool _emailVerified = false;
  bool _phoneVerified = false;

  bool _loading = true;
  bool _failed = false;
  bool _saving = false;
  bool _savingPassword = false;
  String _passwordNotice = '';
  bool _passwordNoticeIsError = false;
  bool _nameEditable = true;
  bool _usernameEditable = true;
  int _nameMin = 3;
  int _nameMax = 50;
  bool _badgeResets = false;
  bool _verified = false;
  String _loadedEmail = '';
  String _loadedPhone = '';
  String _notice = '';
  bool _noticeIsError = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    _username.dispose();
    _password.dispose();
    _email.dispose();
    _phone.dispose();
    _cur.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final r = await accountDetailsRequest();
      final body = r['body'] is Map ? r['body'] as Map : const {};
      final d = body['data'] is Map ? body['data'] as Map : const {};
      if (!mounted) return;
      setState(() {
        _first.text = _s(d['firstname']);
        _last.text = _s(d['lastname']);
        _username.text = _s(d['username']);
        _nameEditable = d['name_editable'] != false;
        _usernameEditable = d['username_editable'] != false;
        _nameMin = int.tryParse(_s(d['name_min_length'])) ?? 3;
        _nameMax = int.tryParse(_s(d['name_max_length'])) ?? 50;
        _badgeResets = d['verified_badge_resets_on_change'] == true;
        _email.text = _s(d['email']);
        _phone.text = _s(d['phone']);
        _phoneHint = _s(d['phone_hint']);
        _loadedEmail = _s(d['email']);
        _loadedPhone = _s(d['phone']);
        _emailVerified = d['email_verified'] == true;
        _phoneVerified = d['phone_verified'] == true;
        _verified = d['verified'] == true || d['user_verified'] == true;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _save() async {
    final first = _first.text.trim();
    final last = _last.text.trim();
    final username = _username.text.trim();
    if (_nameEditable && (first.length < _nameMin || first.length > _nameMax)) {
      return setState(() {
        _notice = tr('The name has to be between {} and {} characters.',
            namedArgs: {'min': '$_nameMin', 'max': '$_nameMax'});
        _noticeIsError = true;
      });
    }
    if (_usernameEditable && !RegExp(r'^[A-Za-z0-9._]+$').hasMatch(username)) {
      return setState(() {
        _notice = tr('Letters, numbers and dots only.');
        _noticeIsError = true;
      });
    }
    if (_password.text.isEmpty) {
      return setState(() {
        _notice = tr('Enter your current password to save.');
        _noticeIsError = true;
      });
    }
    setState(() {
      _saving = true;
      _notice = '';
    });
    try {
      final payload = <String, dynamic>{
        'firstname': first,
        'lastname': last,
        'username': username,
        'password': _password.text,
        if (_email.text.trim() != _loadedEmail) 'email': _email.text.trim(),
        if (_phone.text.trim() != _loadedPhone) 'phone': _phone.text.trim(),
      };
      final r = await accountSaveRequest(payload);
      final body = r['body'] is Map ? r['body'] as Map : const {};
      final ok = body['status'] == 'success';
      final message = _s(body['message']);
      if (!mounted) return;
      /* the site refuses before writing anything when the country it holds is missing or unusable.
         That is a field elsewhere to fill, not this save failing: the site's sentence stands and
         the way to its country field is offered, and the save is never retried on its own. */
      final needsCountry = !ok &&
          (message.trim() == tr('Select valid country') ||
              message.toLowerCase().contains('country'));
      setState(() {
        _saving = false;
        /* the site's own sentence on a refusal, never a sentence of ours */
        _notice = ok ? tr('Saved') : (message.isEmpty ? tr('Could not save') : message);
        _noticeIsError = !ok;
        if (needsCountry) _countryMissing = true;
        if (ok) { _password.clear(); _countryMissing = false; }
      });
      if (ok) await _load();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _notice = tr('Could not save');
        _noticeIsError = true;
      });
    }
  }

  /// POST feed/settings/password {current, new, confirm}: the site's own route and its own
  /// sentences («كلمات المرور غير متطابقة»، «كلمة المرور الحالية غير صحيحة»).
  Future<void> _changePassword() async {
    if (_cur.text.isEmpty || _new.text.isEmpty || _confirm.text.isEmpty) {
      return setState(() {
        _passwordNotice = tr('Fill the three fields to change the password.');
        _passwordNoticeIsError = true;
      });
    }
    if (_new.text != _confirm.text) {
      return setState(() {
        _passwordNotice = tr('Passwords do not match.');
        _passwordNoticeIsError = true;
      });
    }
    setState(() {
      _savingPassword = true;
      _passwordNotice = '';
    });
    try {
      final r = await passwordChangeRequest({
        'current': _cur.text,
        'new': _new.text,
        'confirm': _confirm.text,
      });
      final body = r['body'] is Map ? r['body'] as Map : const {};
      final ok = body['status'] == 'success';
      final message = _s(body['message']);
      if (!mounted) return;
      setState(() {
        _savingPassword = false;
        _passwordNotice = ok ? (message.isEmpty ? tr('Saved') : message) : (message.isEmpty ? tr('Could not save') : message);
        _passwordNoticeIsError = !ok;
        if (ok) {
          _cur.clear();
          _new.clear();
          _confirm.clear();
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _savingPassword = false;
        _passwordNotice = tr('Could not save');
        _passwordNoticeIsError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Account settings'))),
      body: switch ((_loading, _failed)) {
        (true, _) => const Center(child: CircularProgressIndicator()),
        (_, true) => Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr('Could not load'), key: const Key('account_error')),
            TextButton(
                key: const Key('account_retry'),
                onPressed: _load,
                child: Text(tr('Retry'))),
          ])),
        _ => ListView(padding: const EdgeInsets.all(16), children: [
            Text(tr('Account information'),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            if (_nameEditable) ...[
              TextField(
                key: const Key('account_first'),
                controller: _first,
                decoration: InputDecoration(
                    labelText: tr('First name'),
                    border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('account_last'),
                controller: _last,
                decoration: InputDecoration(
                    labelText: tr('Last name'),
                    border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              key: const Key('account_username'),
              controller: _username,
              enabled: _usernameEditable,
              /* the site prefixes the field with its own address; in RTL that prefix reads after
                 the value, so the address is stated in the hint instead of glued to the text */
              decoration: InputDecoration(
                labelText: tr('Username'),
                helperText: tr('Your address on alsrori.com: letters, numbers and dots only.'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('account_email'),
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: tr('Email address'),
                helperText: _emailVerified
                    ? tr('Verified')
                    : tr('Not verified yet. A verification message is sent when it changes.'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('account_phone'),
              controller: _phone,
              /* a dialled number reads left to right even in an Arabic form, or the plus jumps
                 to the end of the digits */
              textDirection: ui.TextDirection.ltr,
              textAlign: TextAlign.right,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: tr('Phone number'),
                helperText: _phoneHint.isEmpty ? null : _phoneHint,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('account_password'),
              controller: _password,
              obscureText: true,
              decoration: InputDecoration(
                labelText: tr('Current password'),
                helperText:
                    tr('You need to enter your current password for the security check'),
                border: const OutlineInputBorder(),
              ),
            ),
            if (_badgeResets)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(tr('Changing the name resets the verified badge.'),
                    style: const TextStyle(fontSize: 12, color: Colors.orange)),
              ),
            if (_notice.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_notice,
                    key: const Key('account_notice'),
                    style: TextStyle(
                        color: _noticeIsError ? Colors.red : Colors.green)),
              ),
            if (_countryMissing)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const Key('account_country'),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const ProfileBasicEditScreen())),
                  icon: const Icon(Icons.public, size: 18),
                  label: Text(tr('Edit profile')),
                ),
              ),
            const SizedBox(height: 14),
            FilledButton(
              key: const Key('account_save'),
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(tr('Save changes')),
            ),
            const SizedBox(height: 26),
            Text(tr('Change password'),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            TextField(
              key: const Key('password_current'),
              controller: _cur,
              obscureText: true,
              decoration: InputDecoration(
                  labelText: tr('Current password'),
                  border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('password_new'),
              controller: _new,
              obscureText: true,
              decoration: InputDecoration(
                  labelText: tr('New password'),
                  border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('password_confirm'),
              controller: _confirm,
              obscureText: true,
              decoration: InputDecoration(
                  labelText: tr('Confirm password'),
                  border: const OutlineInputBorder()),
            ),
            if (_passwordNotice.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_passwordNotice,
                    key: const Key('password_notice'),
                    style: TextStyle(
                        color: _passwordNoticeIsError ? Colors.red : Colors.green)),
              ),
            const SizedBox(height: 10),
            OutlinedButton(
              key: const Key('password_save'),
              onPressed: _savingPassword ? null : _changePassword,
              child: _savingPassword
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(tr('Change password')),
            ),
            const SizedBox(height: 26),
            /* the site's own badge block, word for word */
            Text(tr('Verification'),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Theme.of(context).colorScheme.outlineVariant)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(_verified ? Icons.verified : Icons.verified_outlined,
                      color: _verified ? Colors.blue : Colors.grey),
                  const SizedBox(width: 8),
                  Text(tr('Verified badge'),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  const Spacer(),
                  Text(_verified ? tr('Verified') : tr('Not verified'),
                      key: const Key('account_badge_state'),
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                ]),
                const SizedBox(height: 6),
                Text(tr('Build trust and security in your account with the official badge.'),
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: OutlinedButton(
                    key: const Key('account_verify'),
                    onPressed: widget.onVerifiedTap ??
                        () => Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => const VerificationScreen())),
                    child: Text(tr('Verify')),
                  ),
                ),
              ]),
            ),
          ]),
      },
    );
  }
}
