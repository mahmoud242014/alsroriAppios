import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';

/// `GET feed/settings/accounts`: which sign-in providers the site offers, which of them this
/// account already has, and whether switching between accounts is on.
///
/// Linking a Google account has no route yet, so the button is drawn and disabled rather than
/// hidden: the viewer can see what the site will offer without a tap that cannot work.
Future<Map<String, dynamic>> Function() accountsSettingsRequest =
    () async => await sendAPIRequest('feed/settings/accounts');

String _s(dynamic v) => v == null ? '' : '$v'.trim();

bool _b(dynamic v) => v == true || '${v ?? ''}' == '1' || '${v ?? ''}'.toLowerCase() == 'true';

/// The providers the site names, in the order the site's own page lists them.
const _providerNames = <String, String>{
  'facebook': 'Facebook',
  'google': 'Google',
  'twitter': 'X',
  'linkedin': 'LinkedIn',
  'apple': 'Apple',
  'vkontakte': 'VK',
  'discord': 'Discord',
};

class AccountsSettingsScreen extends StatefulWidget {
  const AccountsSettingsScreen({super.key});

  @override
  State<AccountsSettingsScreen> createState() => _AccountsSettingsScreenState();
}

class _AccountsSettingsScreenState extends State<AccountsSettingsScreen> {
  bool _loading = true, _failed = false;
  bool _switchAccounts = false, _socialLogin = false;
  Map<String, bool> _providers = const {};
  List<Map> _accounts = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final r = await accountsSettingsRequest();
      if (r['statusCode'] != 200) {
        if (mounted) setState(() {
          _loading = false;
          _failed = true;
        });
        return;
      }
      final body = r['body'];
      final root = body is Map ? Map<String, dynamic>.from(body) : const <String, dynamic>{};
      final d = root['data'] is Map ? Map<String, dynamic>.from(root['data'] as Map) : root;
      final providers = <String, bool>{};
      final raw = d['providers'];
      if (raw is Map) {
        for (final e in raw.entries) {
          providers['${e.key}'] = _b(e.value);
        }
      }
      if (!mounted) return;
      setState(() {
        _switchAccounts = _b(d['switch_accounts_enabled']);
        _socialLogin = _b(d['social_login_enabled']);
        _providers = providers;
        _accounts = [for (final a in (d['accounts'] as List? ?? const [])) if (a is Map) Map.from(a)];
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  /// The account row for a provider, when this viewer already has one.
  Map? _linked(String provider) {
    for (final a in _accounts) {
      final name = _s(a['provider'] ?? a['type'] ?? a['provider_name']).toLowerCase();
      if (name == provider) return a;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Linked accounts'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(tr('Could not load. Try again later.'), key: const Key('accounts_error')),
                  TextButton(onPressed: _load, child: Text(tr('Retry'))),
                ]))
              : ListView(padding: const EdgeInsets.all(16), children: [
                  if (!_socialLogin)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(tr('Social login is closed on this site right now.'),
                          key: const Key('accounts_social_off'), style: const TextStyle(color: Colors.grey)),
                    ),
                  for (final e in _providerNames.entries)
                    if (_providers[e.key] == true) ...[
                      ListTile(
                        key: Key('account_provider_${e.key}'),
                        leading: Icon(_icon(e.key)),
                        title: Text(e.value),
                        subtitle: Text(_linked(e.key) == null
                            ? tr('Not linked')
                            : '${tr('Linked')}${_s(_linked(e.key)!['name']).isEmpty ? '' : ': ${_s(_linked(e.key)!['name'])}'}'),
                        trailing: _linked(e.key) != null
                            ? const Icon(Icons.check_circle, color: Colors.green, size: 20)
                            : TextButton(
                                /* no route yet: drawn, disabled, and it says why */
                                key: Key('account_link_${e.key}'),
                                onPressed: null,
                                child: Text(tr('Link')),
                              ),
                      ),
                    ],
                  if (_accounts.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(tr('Accounts on this device'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    for (final a in _accounts)
                      ListTile(
                        dense: true,
                        leading: Icon(_b(a['is_current']) ? Icons.person : Icons.person_outline),
                        title: Text(_s(a['name'] ?? a['user_name'] ?? a['email'])),
                        trailing: _b(a['is_current']) ? Text(tr('Current')) : null,
                      ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    _switchAccounts
                        ? tr('You can switch between accounts from the accounts row in settings.')
                        : tr('Switching accounts is closed on this site right now.'),
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ]),
    );
  }

  IconData _icon(String provider) {
    switch (provider) {
      case 'google':
        return Icons.g_mobiledata;
      case 'apple':
        return Icons.apple;
      case 'facebook':
        return Icons.facebook;
      case 'twitter':
        return Icons.alternate_email;
      case 'linkedin':
        return Icons.work_outline;
      case 'discord':
        return Icons.forum_outlined;
      default:
        return Icons.link;
    }
  }
}
