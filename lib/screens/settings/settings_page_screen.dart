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

  /// Membership only: the categories the package covers, and the catalogue to choose from when the
  /// page carries one.
  final Set<String> _videos = {};
  final Set<String> _blogs = {};
  List<({String id, String name})> _catalogue = const [];
  bool _saving = false;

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
      final data = await _readData();
      setState(() {
        _sections = answer.sections;
        _said = answer.said;
        _empty = answer.said == null && answer.sections.isEmpty;
        _loading = false;
        if (widget.page.route == MembershipSettings.route && data != null) {
          _videos
            ..clear()
            ..addAll(MembershipSettings.idsOf(data['package_videos_categories']));
          _blogs
            ..clear()
            ..addAll(MembershipSettings.idsOf(data['package_blogs_categories']));
          _catalogue = MembershipSettings.catalogueOf(data);
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _said = tr('Could not reach the server. Check your connection and try again.');
        _loading = false;
      });
    }
  }

  /// The raw payload, for the membership page's two writes. The sections above are the same answer
  /// read as rows; this keeps the ids so a save sends back what the page actually holds.
  Future<Map<String, dynamic>?> _readData() async {
    if (widget.page.route != MembershipSettings.route) return null;
    try {
      final response = await settingsPageGet(widget.page.route, const {});
      return settingsPageData(response);
    } catch (_) {
      return null;
    }
  }

  Future<void> _unsubscribe() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Cancel the package?')),
        content: Text(tr('The package stops and its benefits go with it.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: Text(tr('Keep it'))),
          FilledButton(onPressed: () => Navigator.of(c).pop(true), child: Text(tr('Cancel the package'))),
        ],
      ),
    );
    if (sure != true || _saving) return;
    setState(() => _saving = true);
    try {
      final answer = await MembershipSettings.unsubscribe();
      if (!mounted) return;
      _toast(answer.ok ? tr('The package was cancelled.') : (answer.said ?? tr('Could not complete the action')));
      if (answer.ok) await _load();
    } catch (_) {
      if (mounted) _toast(tr('Could not reach the server. Check your connection and try again.'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveCategories() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final answer = await MembershipSettings.saveCategories(
          videos: _videos.toList(), blogs: _blogs.toList());
      if (!mounted) return;
      _toast(answer.ok ? tr('Saved') : (answer.said ?? tr('Nothing to update')));
      if (answer.ok) await _load();
    } catch (_) {
      if (mounted) _toast(tr('Could not reach the server. Check your connection and try again.'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// The membership page's own controls. Drawn only on that page: market and funding are read only.
  Widget _membershipControls(ThemeData theme) {
    final rows = <Widget>[
      if (_catalogue.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
          child: Text(tr('The categories the package covers'),
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        ),
        Card(
          margin: EdgeInsets.zero,
          child: Column(children: [
            for (final category in _catalogue)
              CheckboxListTile(
                key: ValueKey('membership_category_\${category.id}'),
                dense: true,
                value: _videos.contains(category.id) || _blogs.contains(category.id),
                title: Text(category.name),
                onChanged: (on) => setState(() {
                  if (on == true) {
                    _videos.add(category.id);
                  } else {
                    _videos.remove(category.id);
                    _blogs.remove(category.id);
                  }
                }),
              ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 0),
          child: FilledButton.tonal(
            key: const Key('membership_save_categories'),
            onPressed: _saving ? null : _saveCategories,
            child: Text(tr('Save')),
          ),
        ),
      ],
      Padding(
        padding: const EdgeInsets.fromLTRB(0, 14, 0, 0),
        child: OutlinedButton(
          key: const Key('membership_unsubscribe'),
          onPressed: _saving ? null : _unsubscribe,
          child: Text(tr('Cancel the package')),
        ),
      ),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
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
            if (!_loading && widget.page.route == MembershipSettings.route) _membershipControls(theme),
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
