import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/settings_pages_api.dart';

/// One of the site's own settings pages, drawn from what the site answers.
///
/// Membership, market and funding are separate forms on alsrori.com. The app had no screen for any
/// of them, so a member was told to open the site. This shows the page's own fields and values; it
/// does not write, because the site has not given the app the fields each form posts, and a guessed
/// write on the membership page is a guessed write about money.
class SettingsPageScreen extends StatefulWidget {
  const SettingsPageScreen({super.key, required this.page});

  final SettingsPage page;

  @override
  State<SettingsPageScreen> createState() => _SettingsPageScreenState();
}

class _SettingsPageScreenState extends State<SettingsPageScreen> {
  List<SettingsSection> _sections = const [];
  bool _loading = true;
  String? _said;
  bool _empty = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _said = null;
      _empty = false;
    });
    try {
      final answer = await loadSettingsPage(widget.page);
      if (!mounted) return;
      setState(() {
        _sections = answer.sections;
        _said = answer.said;
        _empty = answer.said == null && answer.sections.isEmpty;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _said = tr('Could not reach the server. Check your connection and try again.');
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr(widget.page.title))),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          key: const Key('settings_page_list'),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
          children: [
            if (_loading) const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            ),
            if (!_loading && _said != null)
              Card(
                key: const Key('settings_page_error'),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_said!, style: theme.textTheme.bodyMedium),
                    const SizedBox(height: 8),
                    TextButton(onPressed: _load, child: Text(tr('Try again'))),
                  ]),
                ),
              ),
            if (!_loading && _said == null && _empty)
              Padding(
                key: const Key('settings_page_empty'),
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Center(child: Text(tr('Nothing to show here yet.'))),
              ),
            for (final section in _sections) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
                child: Text(section.title,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              ),
              Card(
                margin: EdgeInsets.zero,
                child: Column(children: [
                  for (final row in section.rows)
                    if (!row.isBlank)
                      ListTile(
                        dense: true,
                        title: Text(row.label),
                        trailing: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 190),
                          child: Text(row.value, textAlign: TextAlign.end, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                ]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
