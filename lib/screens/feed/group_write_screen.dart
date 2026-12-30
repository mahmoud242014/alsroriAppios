import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/groups_api.dart';
import '../../utilities/functions.dart';

/// Create or edit a group through `groups/create` and `groups/update`.
///
/// The site's form asks for a name, the username the group lives under (`/groups/<username>`), a
/// privacy and a category, with an optional description. This form asks for the same and sends the
/// site's own keys (`name, username, privacy, category_id, description`).
class GroupWriteScreen extends StatefulWidget {
  final Map? existing;
  final List<Map> categories;

  const GroupWriteScreen({super.key, this.existing, this.categories = const []});

  @override
  State<GroupWriteScreen> createState() => _GroupWriteScreenState();
}

class _GroupWriteScreenState extends State<GroupWriteScreen> {
  late final TextEditingController _name;
  late final TextEditingController _username;
  late final TextEditingController _desc;
  String _privacy = 'public';
  String? _category;
  bool _busy = false;
  String? _error;

  bool get _editing => '${widget.existing?['group_id'] ?? widget.existing?['id'] ?? ''}'.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: '${e?['group_title'] ?? e?['title'] ?? e?['name'] ?? ''}');
    _username = TextEditingController(text: '${e?['group_name'] ?? e?['username'] ?? ''}');
    _desc = TextEditingController(text: '${e?['group_description'] ?? e?['description'] ?? ''}');
    final p = '${e?['group_privacy'] ?? e?['privacy'] ?? 'public'}';
    _privacy = p == 'closed' || p == 'secret' ? p : 'public';
    _category = e?['category_id'] == null ? null : '${e?['category_id']}';
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _desc.dispose();
    super.dispose();
  }

  /// The site's username rule, taken from its own refusal: letters, digits, the underscore and the
  /// dot, at least three characters, and a hyphen is refused
  /// («Please enter a valid web address (a-z0-9_.) with minimum 3 characters long»).
  static bool validUsername(String v) => RegExp(r'^[A-Za-z0-9_.]{3,}$').hasMatch(v);

  Future<void> _save() async {
    final name = _name.text.trim();
    final username = _username.text.trim();
    if (name.isEmpty) {
      setState(() => _error = tr('Give the group a name'));
      return;
    }
    if (!validUsername(username)) {
      setState(() => _error = tr('The username takes letters, digits, the underscore and the dot, at least three characters'));
      return;
    }
    if ((_category ?? '').isEmpty) {
      setState(() => _error = tr('Pick a category'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await GroupsApi.save(
      id: '${widget.existing?['group_id'] ?? widget.existing?['id'] ?? ''}',
      title: name,
      username: username,
      privacy: _privacy,
      categoryId: _category!,
      description: _desc.text,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (r.group == null) {
      setState(() => _error = r.said);
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? tr('Edit group') : tr('Create group')),
        actions: [
          TextButton(
            key: const ValueKey('group_save'),
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(tr('Save')),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          TextField(
            key: const ValueKey('group_name'),
            controller: _name,
            decoration: InputDecoration(labelText: tr('Group name'), border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('group_username'),
            controller: _username,
            decoration: InputDecoration(
              labelText: tr('Group username'),
              prefixText: 'alsrori.com/groups/',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: const ValueKey('group_privacy'),
            initialValue: _privacy,
            decoration: InputDecoration(labelText: tr('Privacy'), border: const OutlineInputBorder()),
            items: [
              DropdownMenuItem(value: 'public', child: Text(tr('Public group'))),
              DropdownMenuItem(value: 'closed', child: Text(tr('Closed group'))),
              DropdownMenuItem(value: 'secret', child: Text(tr('Secret group'))),
            ],
            onChanged: _busy ? null : (v) => setState(() => _privacy = v ?? 'public'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: const ValueKey('group_category'),
            initialValue: _category,
            decoration: InputDecoration(labelText: tr('Category'), border: const OutlineInputBorder()),
            items: [
              for (final c in widget.categories)
                DropdownMenuItem(
                    value: '${c['category_id'] ?? c['id']}',
                    child: Text(cleanServerText('${c['category_name'] ?? c['name'] ?? ''}'))),
            ],
            onChanged: _busy ? null : (v) => setState(() => _category = v),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('group_description'),
            controller: _desc,
            maxLines: 3,
            decoration: InputDecoration(labelText: tr('Description'), border: const OutlineInputBorder()),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(_error!, key: const ValueKey('group_error'), style: TextStyle(color: theme.colorScheme.error)),
            ),
        ],
      ),
    );
  }
}
