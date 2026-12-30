import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/settings_apps_api.dart';
import '../../utilities/functions.dart';

/// The apps a member used to sign in, and taking one back — `feed/settings/apps` and its revoke.
class ConnectedAppsScreen extends StatefulWidget {
  const ConnectedAppsScreen({super.key});

  @override
  State<ConnectedAppsScreen> createState() => _ConnectedAppsScreenState();
}

class _ConnectedAppsScreenState extends State<ConnectedAppsScreen> {
  List<Map> _apps = const [];
  bool _busy = false;
  bool _loaded = false;
  String? _error;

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
      final apps = await SettingsAppsApi.apps();
      if (!mounted) return;
      setState(() {
        _apps = apps;
        _busy = false;
        _loaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _loaded = true;
        _error = '$e';
      });
    }
  }

  Future<void> _revoke(String id) async {
    final r = await SettingsAppsApi.remove(id);
    if (!mounted) return;
    if (r.said != null) {
      setState(() => _error = r.said);
      return;
    }
    setState(() => _apps = r.apps);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Apps'))),
      body: Column(children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(_error!, key: const ValueKey('apps_error'), style: TextStyle(color: theme.colorScheme.error)),
          ),
        if (_busy && !_loaded) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: _loaded && _apps.isEmpty
              ? Center(child: Text(tr('No apps connected'), key: const ValueKey('apps_empty')))
              : ListView.separated(
                  itemCount: _apps.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (c, i) {
                    final a = _apps[i];
                    final id = '${a['app_auth_id'] ?? ''}';
                    return ListTile(
                      key: ValueKey('app_$id'),
                      title: Text(cleanServerText(a['app_name'])),
                      subtitle: Text(cleanServerText(a['app_description']), maxLines: 2, overflow: TextOverflow.ellipsis),
                      trailing: TextButton(
                        key: ValueKey('app_revoke_$id'),
                        onPressed: () => _revoke(id),
                        child: Text(tr('Remove')),
                      ),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
