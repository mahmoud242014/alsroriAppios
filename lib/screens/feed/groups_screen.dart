import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/groups_api.dart';
import 'group_admin_screen.dart';
import 'group_write_screen.dart';
import 'space_screen.dart';
import '../../widgets/acting_page_bar.dart';

/// The site's groups, read from groups/list.
///
/// The site has no groups yet, so the empty state is the first thing anyone sees: it says what the
/// screen is for rather than showing a blank page.
class GroupsScreen extends StatefulWidget {
  const GroupsScreen({super.key, this.view = 'suggested'});

  /// suggested | joined | managed
  final String view;

  @override
  State<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends State<GroupsScreen> {
  late String _view = widget.view;
  final Map<String, List<Map>> _cache = {};
  bool _loading = true;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      /* one-based, the site's own reading: the first page is 1, and each further page is the
         count already held divided by the page size, plus one */
      final page = more ? ((_cache[_view]?.length ?? 0) ~/ 20) + 1 : 1;
      final r = await GroupsApi.list(view: _view, page: page);
      if (!mounted) return;
      setState(() {
        final rows = more ? [...?_cache[_view], ...r.groups] : r.groups;
        _cache[_view] = rows;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = tr('Could not load. Try again later.');
      });
    }
  }

  List<Map> get _rows => _cache[_view] ?? const [];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Groups')),
        /* the site can create a group from its groups page; so can the app now */
        actions: [
          IconButton(
            key: const ValueKey('groups_create'),
            tooltip: tr('Create group'),
            icon: const Icon(Icons.add),
            onPressed: () async {
              final made = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(builder: (_) => const GroupWriteScreen()));
              if (made == true) {
                _cache.clear();
                _load();
              }
            },
          ),
        ],
      ),
      body: Column(children: [
        /* whose groups these are: the site answers the acting page's rows only */
        const ActingPageBar(),
        _tabs(),
        Expanded(child: _body()),
      ]),
    );
  }

  Widget _tabs() {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
        child: Row(children: [
          for (final (key, label) in [
            ('suggested', tr('Suggested')),
            ('joined', tr('Joined')),
            ('managed', tr('Managed')),
          ])
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: GestureDetector(
                key: ValueKey('groups_tab_$key'),
                onTap: () {
                  setState(() => _view = key);
                  if (_cache[key] == null) _load();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: _view == key ? scheme.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                        color: _view == key
                            ? scheme.primary
                            : scheme.onSurface.withValues(alpha: 0.24)),
                  ),
                  child: Text(label,
                      style: TextStyle(
                          color: _view == key
                              ? scheme.onPrimary
                              : scheme.onSurface.withValues(alpha: 0.75),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700)),
                ),
              ),
            ),
        ]),
      );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error.isNotEmpty) {
      return Center(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(_error,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.75))),
          const SizedBox(height: 10),
          FilledButton.tonal(
              key: const ValueKey('groups_retry'), onPressed: _load, child: Text(tr('Retry'))),
        ]),
      );
    }
    if (_rows.isEmpty) {
      return Center(
        key: const ValueKey('groups_empty'),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.groups_outlined,
                size: 46,
                color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.45)),
            const SizedBox(height: 12),
            Text(tr('No groups here yet.'),
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 15,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(tr('Groups that match your interests will show up here.'),
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
                    fontSize: 12.5,
                    height: 1.5)),
          ]),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        key: const ValueKey('groups_list'),
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 18),
        itemCount: _rows.length,
        itemBuilder: (context, i) => _row(_rows[i]),
      ),
    );
  }

  Widget _joinButton(Map g) {
    final joined = g['i_joined'] == true || g['i_joined'] == 1 || g['i_joined'] == '1';
    return GestureDetector(
      key: ValueKey('group_join_${g['group_id']}'),
      onTap: () async {
        final id = '${g['group_id']}';
        try {
          final row = joined ? await GroupsApi.leave(id) : await GroupsApi.join(id);
          if (!mounted) return;
          setState(() {
            final rows = [..._rows];
            final at = rows.indexWhere((r) => '${r['group_id']}' == id);
            if (at >= 0 && row.isNotEmpty) rows[at] = {...rows[at], ...row};
            _cache[_view] = rows;
          });
        } catch (_) {/* the row keeps the state it had: the site did not confirm the change */}
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: joined ? Colors.transparent : Theme.of(context).colorScheme.primary,
          border: Border.all(
              color: joined
                  ? Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.24)
                  : Colors.transparent),
        ),
        child: Text(joined ? tr('Leave') : tr('Join'),
            style: TextStyle(
                color: joined
                    ? Theme.of(context).colorScheme.onSurface
                    : Theme.of(context).colorScheme.onPrimary,
                fontSize: 11.5,
                fontWeight: FontWeight.w700)),
      ),
    );
  }

  Widget _row(Map g) {
    final id = '${g['group_id'] ?? ''}';
    final title = '${g['group_title'] ?? g['group_name'] ?? ''}';
    final picture = '${g['group_picture'] ?? ''}';
    final members = int.tryParse('${g['group_members'] ?? 0}') ?? 0;
    final closed = '${g['group_privacy'] ?? ''}' == 'closed';
    return Container(
      key: ValueKey('group_row_$id'),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        leading: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            image: picture.isEmpty ? null : DecorationImage(image: NetworkImage(picture), fit: BoxFit.cover),
          ),
          child: picture.isEmpty
              ? Icon(Icons.groups,
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6))
              : null,
        ),
        title: Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 14,
                fontWeight: FontWeight.w700)),
        subtitle: Text(
          '${ownerLabel(g)} · ${closed ? tr('Closed group') : tr('Open group')} · $members ${tr('members')}',
          style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
              fontSize: 11.5),
        ),
        /* join and leave are drawn only when the site's fault is closed: until then the row is a
           way into the group, never a button that claims a membership the site does not hold */
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          /* a member who runs the group gets the admin screen: members, join requests, roles */
          if (g['group_admin'] == true || g['group_admin'] == 1 || g['group_admin'] == '1')
            IconButton(
              key: ValueKey('group_admin_${g['group_id']}'),
              tooltip: tr('Group admin'),
              icon: Icon(Icons.admin_panel_settings_outlined,
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.75)),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => GroupAdminScreen(
                      groupId: '${g['group_id']}',
                      groupTitle: '${g['group_title'] ?? g['group_name'] ?? ''}'))),
            ),
          if (GroupsApi.writesEnabled)
            _joinButton(g)
          else
            Icon(Icons.chevron_right,
                color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.45)),
        ]),
        onTap: id.isEmpty ? null : () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => SpaceScreen(type: 'group', id: id))),
      ),
    );
  }
}
