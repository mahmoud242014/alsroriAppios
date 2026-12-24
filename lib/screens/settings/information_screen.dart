import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/settings_information_api.dart';

/// "Download your information": the eight sections the site offers, and the request for a copy.
///
/// `feed/settings/information` GET answers which sections this member has; POST asks for the ones
/// ticked, with the site's own eight `download_*` keys.
class InformationScreen extends StatefulWidget {
  const InformationScreen({super.key});

  @override
  State<InformationScreen> createState() => _InformationScreenState();
}

class _InformationScreenState extends State<InformationScreen> {
  Map<String, bool> _available = const {};
  final Set<String> _chosen = {};
  bool _busy = false;
  String? _error;
  String? _done;

  static const _labels = {
    'download_information': 'Information',
    'download_friends': 'Friends',
    'download_followings': 'Following',
    'download_followers': 'Followers',
    'download_pages': 'Pages',
    'download_groups': 'Groups',
    'download_events': 'Events',
    'download_posts': 'Posts',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final o = await SettingsInformationApi.options();
      if (!mounted) return;
      setState(() {
        _available = o;
        _chosen
          ..clear()
          ..addAll(o.entries.where((e) => e.value).map((e) => e.key));
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$e';
      });
    }
  }

  Future<void> _request() async {
    if (_chosen.isEmpty) {
      setState(() => _error = tr('Pick at least one section'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _done = null;
    });
    final r = await SettingsInformationApi.request({for (final k in _chosen) k: true});
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r.said != null) {
        _error = r.said;
      } else {
        _done = r.message ?? tr('Your request was sent');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Your information'))),
      body: ListView(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(tr('Pick what you want a copy of'), style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
        ),
        for (final k in SettingsInformationApi.keys)
          if (_available[k] ?? false)
            CheckboxListTile(
              key: ValueKey('info_$k'),
              value: _chosen.contains(k),
              title: Text(tr(_labels[k]!)),
              onChanged: _busy
                  ? null
                  : (v) => setState(() => v == true ? _chosen.add(k) : _chosen.remove(k)),
            ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(_error!, key: const ValueKey('info_error'), style: TextStyle(color: theme.colorScheme.error)),
          ),
        if (_done != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(_done!, key: const ValueKey('info_done')),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: FilledButton(
            key: const ValueKey('info_request'),
            onPressed: _busy ? null : _request,
            child: Text(tr('Request')),
          ),
        ),
      ]),
    );
  }
}
