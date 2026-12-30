import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../utilities/functions.dart';
import '../../providers/user_provider.dart';
import '../feed/account_overview_screens.dart' show loadSettings;

/// Editable privacy and notifications settings (Batch 3).
/// Read: GET feed/settings (same read the view-only screen uses). Write: POST partial body,
/// the server merges over current values and returns the full final state, which replaces ours.
/// A refused save (400/403) shows the server's message and keeps the local edits; any other
/// outcome is unconfirmed, keeps the edits and offers an explicit Retry - never auto-resent.

/// Test seam: the settings read. Returns the data map of GET feed/settings like loadSettings.
Future<Map?> Function() debugSettingsReader = loadSettings;

/// Test seam: the write. (endpoint, partial body) -> response like sendAPIRequest.
Future<Map<String, dynamic>> Function(String endpoint, Map<String, dynamic> body) debugSettingsWriter =
    (endpoint, body) => sendAPIRequest(endpoint, method: 'POST', body: body);

const kPrivacySelectKeys = <String>[
  'user_privacy_chat', 'user_privacy_poke', 'user_privacy_gifts', 'user_privacy_wall',
  'user_privacy_collaborative', 'user_privacy_gender', 'user_privacy_birthdate',
  'user_privacy_relationship', 'user_privacy_basic', 'user_privacy_work',
  'user_privacy_location', 'user_privacy_education', 'user_privacy_other',
  'user_privacy_friends', 'user_privacy_followers', 'user_privacy_subscriptions',
  'user_privacy_photos', 'user_privacy_pages', 'user_privacy_groups', 'user_privacy_events',
];

const kPrivacyToggleKeys = <String>[
  'user_chat_enabled', 'user_newsletter_enabled', 'user_tips_enabled', 'user_suggestions_hidden', 'user_incognito_enabled',
];

const kNotificationKeys = <String>[
  'chat_sound', 'notifications_sound', 'email_post_likes', 'email_post_comments',
  'email_post_shares', 'email_wall_posts', 'email_mentions', 'email_profile_visits',
  'email_friend_requests',
  /* the site's own two member switches: its route returns them and they change what a member
     receives */
  'email_user_verification', 'email_user_post_approval',
];

/// The site shows these only to admins and moderators, and each also depends on a site-wide switch,
/// so for an ordinary member they change nothing. Drawn for an admin, never for anyone else.
const kAdminNotificationKeys = <String>[
  'email_admin_verifications', 'email_admin_post_approval', 'email_admin_user_approval',
];

const _privacyLabels = <String, String>{
  'user_privacy_chat': 'Who can message me?',
  'user_privacy_poke': 'Who can poke me?',
  'user_privacy_gifts': 'Who can send me gifts?',
  'user_privacy_wall': 'Who can post on my timeline?',
  'user_privacy_collaborative': 'Who can add me to collaborative posts?',
  'user_privacy_gender': 'Who can see my gender?',
  'user_privacy_birthdate': 'Who can see my birthdate?',
  'user_privacy_relationship': 'Who can see my relationship?',
  'user_privacy_basic': 'Who can see my basic info?',
  'user_privacy_work': 'Who can see my work?',
  'user_privacy_location': 'Who can see my location?',
  'user_privacy_education': 'Who can see my education?',
  'user_privacy_other': 'Who can see my other info?',
  'user_privacy_friends': 'Who can see my friends?',
  'user_privacy_followers': 'Who can see my followers?',
  'user_privacy_subscriptions': 'Who can see my subscriptions?',
  'user_privacy_photos': 'Who can see my photos?',
  'user_privacy_pages': 'Who can see my pages?',
  'user_privacy_groups': 'Who can see my groups?',
  'user_privacy_events': 'Who can see my events?',
};

const _privacyToggleLabels = <String, String>{
  'user_chat_enabled': 'Chat',
  'user_newsletter_enabled': 'Newsletter',
  'user_tips_enabled': 'Tips',
  'user_suggestions_hidden': 'Hide suggestions',
  'user_incognito_enabled': 'Incognito mode',
};

const _notifLabels = <String, String>{
  'chat_sound': 'Chat sound',
  'notifications_sound': 'Notification sound',
  'email_post_likes': 'Email me about likes',
  'email_post_comments': 'Email me about comments',
  'email_post_shares': 'Email me about shares',
  'email_wall_posts': 'Email me about timeline posts',
  'email_mentions': 'Email me about mentions',
  'email_profile_visits': 'Email me about profile visits',
  'email_friend_requests': 'Email me about friend requests',
  'email_user_verification': 'The admin approved or declined verification requests',
  'email_user_post_approval': 'The admin approved my pending posts',
  'email_admin_verifications': 'Verification requests',
  'email_admin_post_approval': 'Something is waiting for your approval',
  'email_admin_user_approval': 'A new user needs approval',
};

String privacyValueLabel(String v) => tr(v == 'public' ? 'Everyone' : v == 'friends' ? 'Friends' : 'Only me');

enum _LoadState { loading, ready, refused, failed }

/// Shared save discipline: dirty-key partial body, server state wins on 200,
/// refused keeps edits, anything else is unconfirmed and never auto-resent.
mixin _SettingsSave<T extends StatefulWidget> on State<T> {
  bool saving = false;

  Future<void> save({
    required String endpoint,
    required Map<String, dynamic> dirtyBody,
    required void Function(Map<String, dynamic> data) apply,
    required Future<void> Function() retry,
  }) async {
    if (saving || dirtyBody.isEmpty) return;
    setState(() => saving = true);
    try {
      final r = await debugSettingsWriter(endpoint, dirtyBody);
      if (!mounted) return;
      final code = r['statusCode'];
      final body = r['body'];
      final data = body is Map ? body['data'] : null;
      if (code == 200 && body is Map && body['status'] == 'success' && data is Map) {
        apply(Map<String, dynamic>.from(data));
        setState(() => saving = false);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(tr('Saved'))));
        return;
      }
      setState(() => saving = false);
      final msg = (body is Map ? body['message'] : null)?.toString();
      if ((code == 400 || code == 403) && msg != null && msg.isNotEmpty) {
        /* the site refused; nothing was written on our word alone, the edits stay for a fix */
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(msg)));
      } else {
        /* unknown outcome: the write may or may not have landed - ask before sending again */
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
              content: Text(tr('Not confirmed. Check before trying again.')),
              action: SnackBarAction(label: tr('Retry'), onPressed: () => retry())));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => saving = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('Not confirmed. Check before trying again.')), action: SnackBarAction(label: tr('Retry'), onPressed: () => retry())));
    }
  }
}

class PrivacySettingsScreen extends StatefulWidget {
  const PrivacySettingsScreen({super.key});

  @override
  State<PrivacySettingsScreen> createState() => _PrivacySettingsScreenState();
}

class _PrivacySettingsScreenState extends State<PrivacySettingsScreen> with _SettingsSave {
  _LoadState _state = _LoadState.loading;
  Map<String, String> _sel = {};
  Map<String, bool> _tog = {};
  final Set<String> _dirty = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await debugSettingsReader();
      if (!mounted) return;
      if (d == null) return setState(() => _state = _LoadState.failed);
      if (d['_unavailable'] != null) return setState(() => _state = _LoadState.refused);
      final p = d['privacy'];
      final t = d['privacy_toggles'];
      if (p is! Map || t is! Map) return setState(() => _state = _LoadState.failed);
      setState(() {
        _sel = {for (final k in kPrivacySelectKeys) k: (p[k] ?? 'public').toString()};
        _tog = {for (final k in kPrivacyToggleKeys) k: t[k] == true || t[k] == 1 || t[k] == '1'};
        _state = _LoadState.ready;
      });
    } catch (_) {
      if (mounted) setState(() => _state = _LoadState.failed);
    }
  }

  Future<void> _save() async {
    final body = <String, dynamic>{
      for (final k in _dirty)
        if (_sel.containsKey(k)) k: _sel[k] else if (_tog.containsKey(k)) k: _tog[k],
    };
    await save(
      endpoint: 'feed/settings/privacy',
      retry: _save,
      dirtyBody: body,
      apply: (data) {
        setState(() {
          for (final k in kPrivacySelectKeys) {
            if (data[k] != null) _sel[k] = data[k].toString();
          }
          for (final k in kPrivacyToggleKeys) {
            if (data[k] != null) _tog[k] = data[k] == true || data[k] == 1 || data[k] == '1';
          }
          _dirty.clear();
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Privacy'))),
      body: switch (_state) {
        _LoadState.loading => const Center(child: CircularProgressIndicator()),
        _LoadState.refused => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(tr('Not available for this account')))),
        _LoadState.failed => Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(tr('Could not load')),
              TextButton(key: const Key('privacy_load_retry'), onPressed: () => setState(() { _state = _LoadState.loading; _load(); }), child: Text(tr('Retry'))),
            ])),
        _LoadState.ready => ListView(padding: const EdgeInsets.only(bottom: 96), children: [
            for (final k in kPrivacySelectKeys)
              ListTile(
                key: Key('psel_$k'),
                title: Text(tr(_privacyLabels[k]!)),
                trailing: DropdownButton<String>(
                  key: Key('psel_dd_$k'),
                  value: _sel[k],
                  underline: const SizedBox(),
                  items: [for (final v in ['public', 'friends', 'me']) DropdownMenuItem(value: v, child: Text(privacyValueLabel(v)))],
                  onChanged: saving ? null : (v) => setState(() { _sel[k] = v!; _dirty.add(k); }),
                ),
              ),
            const Divider(),
            for (final k in kPrivacyToggleKeys)
              SwitchListTile(
                key: Key('ptog_$k'),
                title: Text(tr(_privacyToggleLabels[k]!)),
                value: _tog[k] ?? false,
                onChanged: saving ? null : (v) => setState(() { _tog[k] = v; _dirty.add(k); }),
              ),
          ]),
      },
      bottomNavigationBar: _state == _LoadState.ready
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton(
                  key: const Key('privacy_save'),
                  onPressed: saving || _dirty.isEmpty ? null : _save,
                  child: Text(saving ? tr('Saving') : tr('Save')),
                ),
              ),
            )
          : null,
    );
  }
}

class NotificationsSettingsScreen extends ConsumerStatefulWidget {
  const NotificationsSettingsScreen({super.key});

  @override
  ConsumerState<NotificationsSettingsScreen> createState() => _NotificationsSettingsScreenState();
}

class _NotificationsSettingsScreenState extends ConsumerState<NotificationsSettingsScreen>
    with _SettingsSave {
  _LoadState _state = _LoadState.loading;
  Map<String, bool> _val = {};
  bool? _collaborative; /* the site's route takes it, proven live; it was drawn read-only */

  /// The site's own rule: its admin block is for admins and moderators (user_group 2 and above).
  bool get _isAdmin {
    final g = int.tryParse('${ref.read(userProvider)['user_group'] ?? ''}') ?? 1;
    return g >= 2;
  }
  final Set<String> _dirty = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await debugSettingsReader();
      if (!mounted) return;
      if (d == null) return setState(() => _state = _LoadState.failed);
      if (d['_unavailable'] != null) return setState(() => _state = _LoadState.refused);
      final n = d['notifications'];
      if (n is! Map) return setState(() => _state = _LoadState.failed);
      setState(() {
        _val = {
          for (final k in [...kNotificationKeys, ...kAdminNotificationKeys])
            k: n[k] == true || n[k] == 1 || n[k] == '1',
        };
        _collaborative = n.containsKey('email_collaborative_posts') ? (n['email_collaborative_posts'] == true || n['email_collaborative_posts'] == 1 || n['email_collaborative_posts'] == '1') : null;
        _state = _LoadState.ready;
      });
    } catch (_) {
      if (mounted) setState(() => _state = _LoadState.failed);
    }
  }

  Future<void> _save() async {
    final body = <String, dynamic>{
      for (final k in _dirty)
        if (k == 'email_collaborative_posts') k: _collaborative == true else k: _val[k],
    };
    await save(
      endpoint: 'feed/settings/notifications',
      retry: _save,
      dirtyBody: body,
      apply: (data) {
        setState(() {
          for (final k in [...kNotificationKeys, ...kAdminNotificationKeys]) {
            if (data[k] != null) _val[k] = data[k] == true || data[k] == 1 || data[k] == '1';
          }
          if (data['email_collaborative_posts'] != null) {
            _collaborative = data['email_collaborative_posts'] == true || data['email_collaborative_posts'] == 1 || data['email_collaborative_posts'] == '1';
          }
          _dirty.clear();
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Notifications'))),
      body: switch (_state) {
        _LoadState.loading => const Center(child: CircularProgressIndicator()),
        _LoadState.refused => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(tr('Not available for this account')))),
        _LoadState.failed => Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(tr('Could not load')),
              TextButton(key: const Key('notif_load_retry'), onPressed: () => setState(() { _state = _LoadState.loading; _load(); }), child: Text(tr('Retry'))),
            ])),
        _LoadState.ready => ListView(padding: const EdgeInsets.only(bottom: 96), children: [
            for (final k in kNotificationKeys)
              SwitchListTile(
                key: Key('ntog_$k'),
                title: Text(tr(_notifLabels[k]!)),
                value: _val[k] ?? false,
                onChanged: saving ? null : (v) => setState(() { _val[k] = v; _dirty.add(k); }),
              ),
            /* the site's admin block: shown to admins and moderators only, because for anyone else
               these switches change nothing */
            if (_isAdmin) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Text(tr('For admins'),
                    key: const Key('notif_admin_block'),
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
              for (final k in kAdminNotificationKeys)
                SwitchListTile(
                  key: Key('ntog_$k'),
                  title: Text(tr(_notifLabels[k]!)),
                  value: _val[k] ?? false,
                  onChanged: saving ? null : (v) => setState(() { _val[k] = v; _dirty.add(k); }),
                ),
            ],
            if (_collaborative != null)
              SwitchListTile(
                key: const Key('ntog_email_collaborative_posts'),
                title: Text(tr('Email me about collaborative posts')),
                value: _collaborative!,
                onChanged: saving
                    ? null
                    : (v) => setState(() {
                          _collaborative = v;
                          _dirty.add('email_collaborative_posts');
                        }),
              ),
          ]),
      },
      bottomNavigationBar: _state == _LoadState.ready
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton(
                  key: const Key('notif_save'),
                  onPressed: saving || _dirty.isEmpty ? null : _save,
                  child: Text(saving ? tr('Saving') : tr('Save')),
                ),
              ),
            )
          : null,
    );
  }
}

/// The whole settings screen, editable: the account rows for reference, then the privacy selects,
/// the privacy switches (which carry the newsletter) and the notification switches, each section
/// posting to the same endpoint its dedicated screen uses, so the app and the site can never
/// disagree about what was saved.
///
/// The account rows are shown without controls because the site has no route to change them yet.
/// What they are not is a hand-off: nothing on this screen sends the person to the website.
class AccountSettingsScreen extends StatefulWidget {
  const AccountSettingsScreen({super.key});

  @override
  State<AccountSettingsScreen> createState() => _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends State<AccountSettingsScreen> with _SettingsSave {
  _LoadState _state = _LoadState.loading;
  Map<String, dynamic> _account = const {};
  Map<String, String> _sel = {};
  Map<String, bool> _tog = {};
  Map<String, bool> _val = {};
  final Set<String> _dirtyPriv = {};
  final Set<String> _dirtyNotif = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await debugSettingsReader();
      if (!mounted) return;
      if (d == null) return setState(() => _state = _LoadState.failed);
      if (d['_unavailable'] != null) return setState(() => _state = _LoadState.refused);
      final p = d['privacy'];
      final t = d['privacy_toggles'];
      final n = d['notifications'];
      if (p is! Map || t is! Map || n is! Map) return setState(() => _state = _LoadState.failed);
      setState(() {
        _account = Map<String, dynamic>.from((d['account'] as Map?) ?? const {});
        _sel = {for (final k in kPrivacySelectKeys) k: (p[k] ?? 'public').toString()};
        _tog = {for (final k in kPrivacyToggleKeys) k: t[k] == true || t[k] == 1 || t[k] == '1'};
        _val = {for (final k in kNotificationKeys) k: n[k] == true || n[k] == 1 || n[k] == '1'};
        _state = _LoadState.ready;
      });
    } catch (_) {
      if (mounted) setState(() => _state = _LoadState.failed);
    }
  }

  Future<void> _save() async {
    final priv = <String, dynamic>{
      for (final k in _dirtyPriv)
        if (_sel.containsKey(k)) k: _sel[k] else if (_tog.containsKey(k)) k: _tog[k],
    };
    if (priv.isNotEmpty) {
      await save(
        endpoint: 'feed/settings/privacy',
        retry: _save,
        dirtyBody: priv,
        apply: (data) {
          setState(() {
            for (final k in kPrivacySelectKeys) {
              if (data[k] != null) _sel[k] = data[k].toString();
            }
            for (final k in kPrivacyToggleKeys) {
              if (data[k] != null) _tog[k] = data[k] == true || data[k] == 1 || data[k] == '1';
            }
            _dirtyPriv.clear();
          });
        },
      );
    }
    /* the notifications only go once the privacy answer came back clean: a save that was refused
       or left unconfirmed keeps its edits, and stacking a second write on top would be a second
       guess at the same screen */
    if (_dirtyPriv.isEmpty && _dirtyNotif.isNotEmpty) {
      final notif = <String, dynamic>{for (final k in _dirtyNotif) k: _val[k]};
      await save(
        endpoint: 'feed/settings/notifications',
        retry: _save,
        dirtyBody: notif,
        apply: (data) {
          setState(() {
            for (final k in kNotificationKeys) {
              if (data[k] != null) _val[k] = data[k] == true || data[k] == 1 || data[k] == '1';
            }
            _dirtyNotif.clear();
          });
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = '${_account['user_firstname'] ?? ''} ${_account['user_lastname'] ?? ''}'.trim();
    return Scaffold(
      appBar: AppBar(title: Text(tr('My settings'))),
      body: switch (_state) {
        _LoadState.loading => const Center(child: CircularProgressIndicator()),
        _LoadState.refused => Center(
            child: Padding(padding: const EdgeInsets.all(24), child: Text(tr('Not available for this account')))),
        _LoadState.failed => Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(tr('Could not load')),
              TextButton(
                  key: const Key('settings_load_retry'),
                  onPressed: () {
                    setState(() => _state = _LoadState.loading);
                    _load();
                  },
                  child: Text(tr('Retry'))),
            ])),
        _LoadState.ready => ListView(padding: const EdgeInsets.only(bottom: 96), children: [
            if (name.isNotEmpty)
              ListTile(dense: true, title: Text(tr('Name')), trailing: Text(name)),
            if (_account['user_name'] != null)
              ListTile(dense: true, title: Text(tr('Username')), trailing: Text(cleanServerText(_account['user_name'].toString()))),
            const Divider(),
            for (final k in kPrivacySelectKeys)
              ListTile(
                key: Key('msel_$k'),
                title: Text(tr(_privacyLabels[k]!)),
                trailing: DropdownButton<String>(
                  key: Key('msel_dd_$k'),
                  value: _sel[k],
                  underline: const SizedBox(),
                  items: [
                    for (final v in ['public', 'friends', 'me'])
                      DropdownMenuItem(value: v, child: Text(privacyValueLabel(v)))
                  ],
                  onChanged: saving ? null : (v) => setState(() { _sel[k] = v!; _dirtyPriv.add(k); }),
                ),
              ),
            const Divider(),
            for (final k in kPrivacyToggleKeys)
              SwitchListTile(
                key: Key('mtog_$k'),
                title: Text(tr(_privacyToggleLabels[k]!)),
                value: _tog[k] ?? false,
                onChanged: saving ? null : (v) => setState(() { _tog[k] = v; _dirtyPriv.add(k); }),
              ),
            const Divider(),
            for (final k in kNotificationKeys)
              SwitchListTile(
                key: Key('mnot_$k'),
                title: Text(tr(_notifLabels[k]!)),
                value: _val[k] ?? false,
                onChanged: saving ? null : (v) => setState(() { _val[k] = v; _dirtyNotif.add(k); }),
              ),
          ]),
      },
      bottomNavigationBar: _state == _LoadState.ready
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton(
                  key: const Key('my_settings_save'),
                  onPressed: saving || (_dirtyPriv.isEmpty && _dirtyNotif.isEmpty) ? null : _save,
                  child: Text(saving ? tr('Saving') : tr('Save')),
                ),
              ),
            )
          : null,
    );
  }
}
