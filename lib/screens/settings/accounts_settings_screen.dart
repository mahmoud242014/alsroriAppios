import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import '../../utilities/google_auth.dart' show GoogleSignInProblem, googleIdToken;

/// `GET feed/settings/accounts`: the providers the site offers, which of them this account already
/// has, and what the site allows for each one (`can_link`, `can_unlink`).
///
/// Linking posts the Google ID token to `feed/settings/accounts/google`; unlinking goes to
/// `feed/settings/accounts/<provider>/unlink`. The app decides nothing itself: the site's flags
/// turn the buttons on, and its own words are shown when it refuses.
/// The three routes in one place. The site is still confirming whether they sit under `feed/` or
/// under `auth/`, so the prefix is a single constant: changing it is this line, not a search.
const String accountsPathPrefix = 'feed/settings/accounts';
const String accountsSettingsPath = accountsPathPrefix;
String accountsLinkPath(String provider) => '$accountsPathPrefix/$provider';
String accountsUnlinkPath(String provider) => '$accountsPathPrefix/$provider/unlink';

Future<Map<String, dynamic>> Function() accountsSettingsRequest =
    () async => await sendAPIRequest(accountsSettingsPath);
Future<Map<String, dynamic>> Function(String provider, Map<String, dynamic> body) accountsLinkRequest =
    (provider, body) async =>
        await sendAPIRequest(accountsLinkPath(provider), method: 'POST', body: body);
Future<Map<String, dynamic>> Function(String provider) accountsUnlinkRequest =
    (provider) async =>
        await sendAPIRequest(accountsUnlinkPath(provider), method: 'POST', body: const {});

String _s(dynamic v) => v == null ? '' : '$v'.trim();

bool _b(dynamic v) => v == true || '${v ?? ''}' == '1' || '${v ?? ''}'.toLowerCase() == 'true';

/// One provider exactly as the site describes it.
class LinkedProvider {
  final String provider;
  final String label;
  final bool enabled;
  final bool connected;
  final String accountId;
  final bool canLink;
  final bool canUnlink;

  const LinkedProvider({
    required this.provider,
    this.label = '',
    this.enabled = false,
    this.connected = false,
    this.accountId = '',
    this.canLink = false,
    this.canUnlink = false,
  });

  static LinkedProvider? from(dynamic row) {
    if (row is! Map) return null;
    final provider = _s(row['provider']).toLowerCase();
    if (provider.isEmpty) return null;
    return LinkedProvider(
      provider: provider,
      label: _s(row['label']),
      enabled: _b(row['enabled']),
      connected: _b(row['connected']),
      accountId: _s(row['account_id']),
      canLink: _b(row['can_link']),
      canUnlink: _b(row['can_unlink']),
    );
  }
}

class AccountsSettingsScreen extends StatefulWidget {
  const AccountsSettingsScreen({super.key});

  /// Test seam: the ID token the Google sheet hands back. Real builds use the plugin.
  @visibleForTesting
  static Future<String?> Function()? googleTokenOverride;

  @override
  State<AccountsSettingsScreen> createState() => _AccountsSettingsScreenState();
}

class _AccountsSettingsScreenState extends State<AccountsSettingsScreen> {
  bool _loading = true, _failed = false, _busy = false;
  bool _hasPassword = true;
  String _googleClientId = '';
  List<LinkedProvider> _providers = const [];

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
      final providers = [for (final p in (d['providers'] as List? ?? const [])) LinkedProvider.from(p)].whereType<LinkedProvider>().toList();
      if (!mounted) return;
      setState(() {
        _hasPassword = _b(d['has_password']);
        _googleClientId = _s(d['google_client_id']);
        _providers = providers;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _say(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  /// The site's own sentence when it sent one, a plain line otherwise.
  String _refusal(Map<String, dynamic> response) {
    final body = response['body'];
    final said = body is Map ? _s(body['message'] ?? body['error']) : '';
    if (said.isNotEmpty) return said;
    return tr('Could not save');
  }

  Future<void> _link(LinkedProvider p) async {
    if (_busy) return;
    setState(() => _busy = true);
    String? token;
    try {
      if (p.provider == 'google') {
        token = await (AccountsSettingsScreen.googleTokenOverride?.call() ??
            googleIdToken(serverClientId: _googleClientId).then((r) {
              if (r.problem == GoogleSignInProblem.cancelled) return null;
              if (r.problem != null) {
                _say(r.problem == GoogleSignInProblem.noAccount
                    ? tr('No Google account on this phone.')
                    : tr('Google did not answer. Try again.'));
              }
              return r.token;
            }));
      }
    } catch (_) {
      token = null;
    }
    if (!mounted) {
      return;
    }
    if (token == null || token.isEmpty) {
      setState(() => _busy = false);
      return;
    }
    String? error;
    try {
      final r = await accountsLinkRequest(p.provider, {'id_token': token});
      if (r['statusCode'] != 200) error = _refusal(r);
    } catch (_) {
      error = tr('Could not save');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) {
      _say(error);
      return;
    }
    _say('${tr('Linked')} ${p.label.isEmpty ? p.provider : p.label}');
    await _load();
  }

  Future<void> _unlink(LinkedProvider p) async {
    if (_busy) return;
    setState(() => _busy = true);
    String? error;
    try {
      final r = await accountsUnlinkRequest(p.provider);
      if (r['statusCode'] != 200) error = _refusal(r);
    } catch (_) {
      error = tr('Could not save');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) {
      _say(error);
      return;
    }
    _say('${tr('Unlinked')} ${p.label.isEmpty ? p.provider : p.label}');
    await _load();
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

  @override
  Widget build(BuildContext context) {
    final shown = [for (final p in _providers) if (p.enabled) p];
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
                  if (!_hasPassword)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(tr('This account has no password yet. Set one before unlinking a sign-in method.'),
                          key: const Key('accounts_no_password'), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    ),
                  if (shown.isEmpty)
                    Text(tr('No sign-in provider is open on this site right now.'),
                        key: const Key('accounts_none'), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  for (final p in shown)
                    ListTile(
                      key: Key('account_provider_${p.provider}'),
                      leading: Icon(_icon(p.provider)),
                      title: Text(p.label.isEmpty ? p.provider : p.label),
                      subtitle: Text(
                        p.connected
                            ? (p.accountId.isEmpty ? tr('Linked') : '${tr('Linked')}: ${p.accountId}')
                            /* only Google can be linked from the app; the rest say why */
                            : (p.provider == 'google' ? tr('Not linked') : tr('Linking is not available from the app yet.')),
                      ),
                      trailing: p.connected
                          ? TextButton(
                              key: Key('account_unlink_${p.provider}'),
                              onPressed: (!p.canUnlink || _busy) ? null : () => _unlink(p),
                              child: Text(tr('Unlink')),
                            )
                          : TextButton(
                              key: Key('account_link_${p.provider}'),
                              onPressed: (p.provider != 'google' || !p.canLink || _busy) ? null : () => _link(p),
                              child: Text(tr('Link')),
                            ),
                    ),
                ]),
    );
  }
}
