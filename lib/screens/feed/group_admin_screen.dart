import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/groups_api.dart';

/// The admin side of a group: who is in it, who asked to join, and the four actions the site has.
///
/// `groups/members`, `groups/requests`, `groups/request/approve`, `groups/request/decline`,
/// `groups/member/role` and `groups/member/remove`. The site answers 403 to anyone who is not an
/// admin, and its message is what this screen shows.
class GroupAdminScreen extends StatefulWidget {
  final String groupId;
  final String groupTitle;

  const GroupAdminScreen({super.key, required this.groupId, this.groupTitle = ''});

  @override
  State<GroupAdminScreen> createState() => _GroupAdminScreenState();
}

class _GroupAdminScreenState extends State<GroupAdminScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  List<Map> _members = const [];
  List<Map> _requests = const [];
  int _total = 0;
  bool _busy = false;
  bool _loaded = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final m = await GroupsApi.members(widget.groupId);
      final r = await GroupsApi.requests(widget.groupId);
      if (!mounted) return;
      setState(() {
        _members = m.members;
        _total = m.total;
        _requests = r.requests;
        _loaded = true;
        _busy = false;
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

  Future<void> _answer(String userId, bool accept) async {
    final r = await GroupsApi.answerRequest(widget.groupId, userId, accept);
    if (!mounted) return;
    if (!r.ok) {
      setState(() => _error = r.said);
      return;
    }
    await _load();
  }

  Future<void> _role(String userId, bool admin) async {
    final r = await GroupsApi.setAdmin(widget.groupId, userId, admin);
    if (!mounted) return;
    if (!r.ok) {
      setState(() => _error = r.said);
      return;
    }
    await _load();
  }

  Future<void> _kick(String userId) async {
    final r = await GroupsApi.kick(widget.groupId, userId);
    if (!mounted) return;
    if (!r.ok) {
      setState(() => _error = r.said);
      return;
    }
    await _load();
  }

  String _name(Map m) => '${m['name'] ?? m['username'] ?? m['user_id'] ?? ''}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.groupTitle.isEmpty ? tr('Group admin') : widget.groupTitle),
        bottom: TabBar(controller: _tabs, tabs: [
          Tab(key: const ValueKey('group_tab_members'), text: '${tr('Members')} $_total'),
          Tab(key: const ValueKey('group_tab_requests'), text: '${tr('Join requests')} ${_requests.length}'),
        ]),
      ),
      body: Column(children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(_error!, key: const ValueKey('group_admin_error'), style: TextStyle(color: theme.colorScheme.error)),
          ),
        if (_busy && !_loaded) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: TabBarView(controller: _tabs, children: [
            _list(_members, member: true),
            _list(_requests, member: false),
          ]),
        ),
      ]),
    );
  }

  Widget _list(List<Map> rows, {required bool member}) {
    if (_loaded && rows.isEmpty) {
      return Center(
          child: Text(member ? tr('No members yet') : tr('No join requests'),
              key: ValueKey(member ? 'group_members_empty' : 'group_requests_empty')));
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        itemCount: rows.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (c, i) {
          final m = rows[i];
          final id = '${m['user_id'] ?? ''}';
          final isAdmin = m['is_admin'] == true || '${m['role'] ?? ''}' == 'admin';
          return ListTile(
            key: ValueKey('group_${member ? 'member' : 'request'}_$id'),
            title: Text(_name(m)),
            subtitle: Text(isAdmin ? tr('Admin') : tr('Member')),
            trailing: member
                ? PopupMenuButton<String>(
                    key: ValueKey('group_member_menu_$id'),
                    onSelected: (v) {
                      if (v == 'role') _role(id, !isAdmin);
                      if (v == 'remove') _kick(id);
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'role', child: Text(isAdmin ? tr('Make member') : tr('Make admin'))),
                      PopupMenuItem(value: 'remove', child: Text(tr('Remove from group'))),
                    ],
                  )
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      key: ValueKey('group_accept_$id'),
                      tooltip: tr('Approve'),
                      icon: const Icon(Icons.check),
                      onPressed: () => _answer(id, true),
                    ),
                    IconButton(
                      key: ValueKey('group_decline_$id'),
                      tooltip: tr('Decline'),
                      icon: const Icon(Icons.close),
                      onPressed: () => _answer(id, false),
                    ),
                  ]),
          );
        },
      ),
    );
  }
}
