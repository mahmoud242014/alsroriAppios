import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../utilities/developer_api.dart';
import '../../utilities/functions.dart';

/// The developer portal, as screens of its own.
///
/// It used to be the site's own pages inside a webview, because there was no JSON route behind
/// them. There is now, so the app reads and writes the same records the site does: the app list,
/// one app, a new app, a new key, and sharing it with a member. Two rules from the site shape the
/// screens: a key is shown once and never again, and an app that is not this member's answers 404
/// — which is drawn as *not there*, not as *forbidden*.
class DeveloperPortalScreen extends StatefulWidget {
  /// Kept so an old call site that names a path still compiles; the screens are the app's own now.
  final String path;
  final String? title;
  const DeveloperPortalScreen({super.key, this.path = '/developers', this.title});

  @override
  State<DeveloperPortalScreen> createState() => _DeveloperPortalScreenState();
}

class _DeveloperPortalScreenState extends State<DeveloperPortalScreen> {
  final _api = const DeveloperApi();
  late Future<List<DeveloperApp>> _apps = _api.apps();

  void _reload() => setState(() => _apps = _api.apps());

  Future<void> _openNew() async {
    final made = await Navigator.of(context).push<DeveloperApp>(
      MaterialPageRoute(builder: (_) => const DeveloperAppFormScreen()),
    );
    if (made != null) _reload();
  }

  Future<void> _open(DeveloperApp app) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => DeveloperAppScreen(id: app.id, initial: app)),
    );
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title?.isNotEmpty == true ? widget.title! : tr('Developer portal')),
        actions: [
          IconButton(
            key: const ValueKey('developer_refresh'),
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
            tooltip: tr('Refresh'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('developer_new_app'),
        onPressed: _openNew,
        icon: const Icon(Icons.add),
        label: Text(tr('New app')),
      ),
      body: FutureBuilder<List<DeveloperApp>>(
        future: _apps,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return _DeveloperMessage(
              key: const ValueKey('developer_error'),
              icon: Icons.cloud_off,
              title: tr('The apps could not be read'),
              body: '${snap.error}',
              action: FilledButton(onPressed: _reload, child: Text(tr('Try again'))),
            );
          }
          final apps = snap.data ?? const <DeveloperApp>[];
          if (apps.isEmpty) {
            return _DeveloperMessage(
              key: const ValueKey('developer_empty'),
              icon: Icons.apps,
              title: tr('No apps yet'),
              body: tr('Create your first app to get a key the site will accept.'),
              action: FilledButton(onPressed: _openNew, child: Text(tr('New app'))),
            );
          }
          return ListView.separated(
            key: const ValueKey('developer_apps'),
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            itemCount: apps.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, i) => _DeveloperAppTile(app: apps[i], onTap: () => _open(apps[i])),
          );
        },
      ),
    );
  }
}

class _DeveloperAppTile extends StatelessWidget {
  final DeveloperApp app;
  final VoidCallback onTap;
  const _DeveloperAppTile({required this.app, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: scheme.surfaceContainerHighest,
              backgroundImage: app.icon.isEmpty ? null : NetworkImage(app.icon),
              child: app.icon.isEmpty ? const Icon(Icons.extension) : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(app.name.isEmpty ? tr('Untitled app') : app.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                if (app.description.isNotEmpty)
                  Text(app.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                const SizedBox(height: 4),
                Row(children: [
                  if (app.category.isNotEmpty)
                    _Chip(text: app.category),
                  if (app.keyLast4.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    _Chip(text: '•••• ${app.keyLast4}'),
                  ],
                ]),
              ]),
            ),
            const Icon(Icons.chevron_left, size: 20),
          ]),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String text;
  const _Chip({required this.text});
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
    );
  }
}

class _DeveloperMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final Widget? action;
  const _DeveloperMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 44, color: scheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(body,
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ]),
      ),
    );
  }
}

/// One app: what it is, its key's last four, its people, and the three things the site lets the
/// owner do — edit it, mint a new key, share it.
class DeveloperAppScreen extends StatefulWidget {
  final String id;
  final DeveloperApp? initial;
  const DeveloperAppScreen({super.key, required this.id, this.initial});

  @override
  State<DeveloperAppScreen> createState() => _DeveloperAppScreenState();
}

class _DeveloperAppScreenState extends State<DeveloperAppScreen> {
  final _api = const DeveloperApi();
  DeveloperApp? _app;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _app = widget.initial;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final app = await _api.app(widget.id);
      if (mounted) setState(() => _app = app);
    } on DeveloperError catch (e) {
      if (mounted) setState(() => _error = e.notFound ? tr('This app is not there any more.') : e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _newKey() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('New key?')),
        content: Text(tr('The old key stops working as soon as the new one is made.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Make a new key'))),
        ],
      ),
    );
    if (sure != true) return;
    try {
      final key = await _api.newKey(widget.id);
      if (!mounted) return;
      await showDeveloperKeyOnce(context, key.key);
      _load();
    } on DeveloperError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..removeCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _edit() async {
    final app = _app;
    if (app == null) return;
    final changed = await Navigator.of(context).push<DeveloperApp>(
      MaterialPageRoute(builder: (_) => DeveloperAppFormScreen(existing: app)),
    );
    if (changed != null) _load();
  }

  Future<void> _share() async {
    final app = _app;
    if (app == null) return;
    final controller = TextEditingController();
    final shared = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Share this app')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            key: const ValueKey('developer_share_id'),
            controller: controller,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: tr('Member id or username'),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          Text(tr('A shared member can use the app but cannot make keys.'),
              style: const TextStyle(fontSize: 12)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Share'))),
        ],
      ),
    );
    if (shared != true) return;
    final who = controller.text.trim();
    if (who.isEmpty) return;
    try {
      await _api.share(widget.id, who: who);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('Shared'))));
      _load();
    } on DeveloperError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = _app;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(app?.name.isNotEmpty == true ? app!.name : tr('App')),
        actions: [
          IconButton(
            key: const ValueKey('developer_edit_app'),
            onPressed: app == null ? null : _edit,
            icon: const Icon(Icons.edit_outlined),
            tooltip: tr('Edit'),
          ),
        ],
      ),
      body: _loading && app == null
          ? const Center(child: CircularProgressIndicator())
          : _error != null && app == null
              ? _DeveloperMessage(
                  key: const ValueKey('developer_app_error'),
                  icon: Icons.search_off,
                  title: tr('Not found'),
                  body: '$_error',
                  action: FilledButton(onPressed: _load, child: Text(tr('Try again'))),
                )
              : ListView(
                  key: const ValueKey('developer_app'),
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (app != null) ...[
                      Text(app.name, style: Theme.of(context).textTheme.titleLarge),
                      if (app.description.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(app.description, style: TextStyle(color: scheme.onSurfaceVariant)),
                      ],
                      if (app.domain.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(app.domain, style: TextStyle(color: scheme.primary, fontSize: 13)),
                      ],
                      if (app.redirectUrl.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(app.redirectUrl,
                            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
                      ],
                      const SizedBox(height: 16),
                      _KeyRow(last4: app.keyLast4, onNewKey: _newKey),
                      const SizedBox(height: 16),
                      Text(tr('Shared with'), style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      if (app.people.isEmpty)
                        Text(tr('Nobody yet'), style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13))
                      else
                        for (final p in app.people)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            leading: const Icon(Icons.person_outline),
                            title: Text(cleanServerText('${p['name'] ?? p['username'] ?? p['user_id'] ?? ''}')),
                          ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: const ValueKey('developer_share'),
                        onPressed: _share,
                        icon: const Icon(Icons.share_outlined),
                        label: Text(tr('Share this app')),
                      ),
                    ],
                  ],
                ),
    );
  }
}

class _KeyRow extends StatelessWidget {
  final String last4;
  final VoidCallback onNewKey;
  const _KeyRow({required this.last4, required this.onNewKey});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        const Icon(Icons.key_outlined),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Key'), style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(last4.isEmpty ? tr('No key yet') : '••••••••$last4',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
          ]),
        ),
        TextButton(
          key: const ValueKey('developer_new_key'),
          onPressed: onNewKey,
          child: Text(tr('New key')),
        ),
      ]),
    );
  }
}

/// The key the site will never show again: full, selectable, copyable, with the warning in the
/// same breath as the key rather than under it.
Future<void> showDeveloperKeyOnce(BuildContext context, String key) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      key: const ValueKey('developer_key_once'),
      title: Text(tr('Copy the key now')),
      content: SizedBox(
        width: 300,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('The site shows this key once. It will not be shown again.')),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            /* the key wraps instead of running off the sheet, and it uses the app's own font:
               a family the build does not carry draws boxes, which is not a key anybody can copy */
            child: SelectableText(key,
                key: const ValueKey('developer_key_value'),
                style: const TextStyle(fontSize: 13, height: 1.35, letterSpacing: 0.3)),
          ),
        ]),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Close')),
        ),
        FilledButton.icon(
          key: const ValueKey('developer_key_copy'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: key));
            if (context.mounted) {
              ScaffoldMessenger.of(context)
                ..removeCurrentSnackBar()
                ..showSnackBar(SnackBar(content: Text(tr('Copied'))));
            }
          },
          icon: const Icon(Icons.copy, size: 18),
          label: Text(tr('Copy')),
        ),
      ],
    ),
  );
}

/// Creating an app, and editing one. The category comes from the site's own list, so the form can
/// never send an id the site does not know.
class DeveloperAppFormScreen extends StatefulWidget {
  final DeveloperApp? existing;
  const DeveloperAppFormScreen({super.key, this.existing});

  @override
  State<DeveloperAppFormScreen> createState() => _DeveloperAppFormScreenState();
}

class _DeveloperAppFormScreenState extends State<DeveloperAppFormScreen> {
  final _api = const DeveloperApi();
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _domain = TextEditingController();
  final _redirect = TextEditingController();
  final _icon = TextEditingController();
  String _categoryId = '';
  List<DeveloperCategory> _categories = const [];
  bool _busy = false;
  String? _error;
  /* the icon goes up before the app is created: the site wants the name of a file it already
     holds, not an address, and it answers with that name */
  int _uploadsLeft = -1;
  bool _uploadingIcon = false;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _name.text = e.name;
      _description.text = e.description;
      _domain.text = e.domain;
      _redirect.text = e.redirectUrl;
      /* an edit sends a file name back only if the member picks a new file: the answer's icon is
         a full address, and the site would refuse that as a name */
      _icon.text = '';
      _categoryId = e.categoryId;
    }
    _loadCategories();
  }

  Future<void> _loadCategories() async {
    try {
      final list = await _api.categories();
      if (mounted) setState(() => _categories = list);
    } catch (_) {/* the form still works: a category is one field, not the app */}
  }

  Future<void> _pickIcon() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    setState(() {
      _uploadingIcon = true;
      _error = null;
    });
    try {
      final uploaded = await developerIconUpload(File(picked.path));
      if (!mounted) return;
      setState(() {
        _icon.text = uploaded.file;
        _uploadsLeft = uploaded.remaining;
      });
    } on DeveloperError catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          /* the site's own ceiling reached: stop offering the button until the hour turns */
          if (e.message.toLowerCase().contains('limit')) _uploadsLeft = 0;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _uploadingIcon = false);
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = tr('A name is required.'));
      return;
    }
    if (_icon.text.trim().isEmpty) {
      setState(() => _error = tr('Choose an icon first.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final fields = developerAppFields(
      name: name,
      description: _description.text.trim(),
      domain: _domain.text.trim(),
      redirectUrl: _redirect.text.trim(),
      icon: _icon.text.trim(),
      categoryId: _categoryId,
      forCreate: !_editing,
    );
    try {
      if (_editing) {
        final app = await _api.update(widget.existing!.id, fields);
        if (mounted) Navigator.of(context).pop(app);
      } else {
        final made = await _api.create(fields);
        if (!mounted) return;
        if (made.key != null) await showDeveloperKeyOnce(context, made.key!.key);
        if (mounted) Navigator.of(context).pop(made.app);
      }
    } on DeveloperError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? tr('Edit app') : tr('New app'))),
      body: ListView(
        key: const ValueKey('developer_form'),
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            key: const ValueKey('developer_name'),
            controller: _name,
            decoration: InputDecoration(labelText: tr('App name'), border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('developer_description'),
            controller: _description,
            maxLines: 3,
            maxLength: 200,
            decoration: InputDecoration(
              labelText: tr('Description'),
              helperText: tr('200 characters at most'),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 4),
          TextField(
            key: const ValueKey('developer_domain'),
            controller: _domain,
            decoration: InputDecoration(labelText: tr('App domain'), border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('developer_redirect'),
            controller: _redirect,
            decoration: InputDecoration(labelText: tr('Redirect address'), border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          /* the picture is uploaded first, and the name the site answers is what a create or an
             edit sends. An edit keeps the app's own icon unless a new file is picked. */
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(children: [
              const Icon(Icons.image_outlined),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _icon.text.isEmpty
                      ? (_editing ? tr('The app keeps its current icon') : tr('Choose an icon'))
                      : _icon.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                key: const ValueKey('developer_pick_icon'),
                onPressed: (_uploadingIcon || _uploadsLeft == 0) ? null : _pickIcon,
                child: _uploadingIcon
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(_icon.text.isEmpty ? tr('Upload') : tr('Change')),
              ),
            ]),
          ),
          if (_uploadsLeft == 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(tr('The icon limit for this hour is used up. Try again in an hour.'),
                  key: const ValueKey('developer_icon_limit'),
                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.error)),
            ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: const ValueKey('developer_category'),
            initialValue: _categories.any((c) => c.id == _categoryId) ? _categoryId : null,
            decoration: InputDecoration(labelText: tr('Category'), border: const OutlineInputBorder()),
            items: [
              for (final c in _categories)
                DropdownMenuItem(value: c.id, child: Text(c.name)),
            ],
            onChanged: (v) => setState(() => _categoryId = v ?? ''),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, key: const ValueKey('developer_form_error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 18),
          FilledButton(
            key: const ValueKey('developer_save'),
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(_editing ? tr('Save') : tr('Create')),
          ),
        ],
      ),
    );
  }
}
