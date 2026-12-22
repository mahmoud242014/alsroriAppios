import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../utilities/functions.dart';
import 'space_create_screen.dart';
import 'space_screen.dart';
import '../../utilities/ar_count.dart';

/// Test seam: replaces the GET feed/directory first-page call (type, scope).
@visibleForTesting
Future<Map<String, dynamic>> Function(String type, String scope)? debugDirectoryLoader;

/// key = "type|scope"
final _directoryProvider = FutureProvider.autoDispose.family<List<dynamic>, String>((ref, key) async {
  final parts = key.split('|');
  final response = debugDirectoryLoader != null ? await debugDirectoryLoader!(parts[0], parts[1]) : await sendAPIRequest('feed/directory', queryParameters: {'type': parts[0], 'scope': parts[1]});
  if (response['statusCode'] != 200) throw 'error';
  return List<dynamic>.from(response['body']['data'] ?? []);
});

/// Pages, groups and events: browse suggested / mine, like, join, go, interested.
/// A row opens SpaceScreen (GET feed/space: header, locked state and posts) when it has a positive integer id.
class DirectoryScreen extends StatelessWidget {
  const DirectoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Builder(builder: (context) {
        /* create page/group/event for the tab on screen; the form itself asks the server
           (create_options) and stays hidden unless can_create is exactly 1 */
        const types = ['page', 'group', 'event'];
        return Scaffold(
          appBar: AppBar(
            title: Text(tr('Directory')),
            actions: [
              IconButton(
                key: const Key('directory_create'),
                tooltip: tr('Create'),
                icon: const Icon(Icons.add),
                onPressed: () {
                  final i = DefaultTabController.of(context).index;
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => SpaceCreateScreen(type: types[i])));
                },
              ),
            ],
            bottom: TabBar(tabs: [Tab(text: tr('Pages')), Tab(text: tr('Groups')), Tab(text: tr('Events'))]),
          ),
          body: const TabBarView(children: [
            _DirectoryList(type: 'pages'),
            _DirectoryList(type: 'groups'),
            _DirectoryList(type: 'events'),
          ]),
        );
      }),
    );
  }
}

class _DirectoryList extends ConsumerStatefulWidget {
  final String type;
  const _DirectoryList({required this.type});

  @override
  ConsumerState<_DirectoryList> createState() => _DirectoryListState();
}

class _DirectoryListState extends ConsumerState<_DirectoryList> with AutomaticKeepAliveClientMixin {
  String _scope = 'suggested';
  final Map<String, String> _state = {}; /* id -> overridden state after an action */
  final Set<String> _busy = {};
  final Map<String, List<dynamic>> _extra = {};
  final Map<String, int> _pageOf = {};
  final Set<String> _doneKeys = {};
  bool _loadingMore = false;

  Future<void> _more(String key) async {
    setState(() => _loadingMore = true);
    final page = (_pageOf[key] ?? 0) + 1;
    try {
      final parts = key.split('|');
      final r = await sendAPIRequest('feed/directory', queryParameters: {'type': parts[0], 'scope': parts[1], 'offset': '$page'});
      if (r['statusCode'] == 200) {
        final got = List<dynamic>.from(r['body']['data'] ?? []);
        _pageOf[key] = page;
        if (got.isEmpty) {
          _doneKeys.add(key);
        } else {
          _extra.putIfAbsent(key, () => []).addAll(got);
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _loadingMore = false);
  }

  @override
  bool get wantKeepAlive => true;

  String get _idKey => widget.type == 'pages' ? 'page_id' : widget.type == 'groups' ? 'group_id' : 'event_id';

  String _title(Map i) => (i['page_title'] ?? i['group_title'] ?? i['event_title'] ?? '').toString();

  String _sub(Map i) {
    switch (widget.type) {
      case 'pages':
        return '${i['page_likes'] ?? 0} ${tr('likes')}';
      case 'groups':
        return '${i['group_members'] ?? 0} ${tr('members')}';
      default:
        final when = (i['event_start_date'] ?? '').toString();
        final where = (i['event_location'] ?? '').toString();
        return [when, where].where((e) => e.isNotEmpty).join(' · ');
    }
  }

  /// Current state: 'on' | 'off' | 'pending' | 'going' | 'interested'
  String _current(Map i) {
    final id = i[_idKey].toString();
    if (_state.containsKey(id)) return _state[id]!;
    final v = widget.type == 'pages' ? i['i_like'] : i['i_joined'];
    if (widget.type == 'pages') return isTrue(v) ? 'on' : 'off';
    if (widget.type == 'groups') {
      if (v == 'pending') return 'pending';
      return (v == null || v == false || v == '' || v == '0') ? 'off' : 'on';
    }
    if (v == 'going') return 'going';
    if (v == 'interested') return 'interested';
    return (v == null || v == false || v == '' || v == '0') ? 'off' : 'going';
  }

  Future<void> _act(Map i, String action, String next) async {
    final id = i[_idKey].toString();
    if (_busy.contains(id)) return;
    setState(() => _busy.add(id));
    var ok = false;
    try {
      final r = await sendAPIRequest('feed/connect', method: 'POST', body: {'do': action, 'id': id});
      ok = r['statusCode'] == 200;
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() {
      _busy.remove(id);
      if (ok) _state[id] = next;
    });
    if (!ok) {
      final m = ScaffoldMessenger.of(context);
      m.hideCurrentSnackBar();
      m.showSnackBar(SnackBar(
        content: Text(tr('Could not complete the action')),
        action: SnackBarAction(label: tr('Retry'), onPressed: () => _act(i, action, next)),
      ));
    }
  }

  Widget _button(Map i) {
    final cur = _current(i);
    final busy = _busy.contains(i[_idKey].toString());
    switch (widget.type) {
      case 'pages':
        return cur == 'on'
            ? OutlinedButton(onPressed: busy ? null : () => _act(i, 'page-unlike', 'off'), child: Text(tr('Liked')))
            : FilledButton(onPressed: busy ? null : () => _act(i, 'page-like', 'on'), child: Text(tr('Like')));
      case 'groups':
        if (cur == 'on') {
          return OutlinedButton(onPressed: busy ? null : () => _act(i, 'group-leave', 'off'), child: Text(tr('Joined')));
        }
        if (cur == 'pending') {
          return OutlinedButton(onPressed: busy ? null : () => _act(i, 'group-leave', 'off'), child: Text(tr('Cancel request')));
        }
        return FilledButton(
          onPressed: busy ? null : () => _act(i, 'group-join', i['group_privacy'] == 'public' ? 'on' : 'pending'),
          child: Text(tr('Join')),
        );
      default:
        return Wrap(spacing: 6, children: [
          cur == 'going'
              ? FilledButton(onPressed: busy ? null : () => _act(i, 'event-ungo', 'off'), child: Text(tr('Going')))
              : OutlinedButton(onPressed: busy ? null : () => _act(i, 'event-go', 'going'), child: Text(tr('Go'))),
          cur == 'interested'
              ? FilledButton(onPressed: busy ? null : () => _act(i, 'event-uninterest', 'off'), child: Text(tr('Interested')))
              : OutlinedButton(onPressed: busy ? null : () => _act(i, 'event-interest', 'interested'), child: Text(tr('Interest'))),
        ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final key = '${widget.type}|$_scope';
    final async = ref.watch(_directoryProvider(key));
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Row(children: [
          ChoiceChip(
            label: Text(tr('Suggested')),
            selected: _scope == 'suggested',
            onSelected: (_) => setState(() => _scope = 'suggested'),
          ),
          const SizedBox(width: 8),
          ChoiceChip(
            label: Text(tr('Mine')),
            selected: _scope == 'mine',
            onSelected: (_) => setState(() => _scope = 'mine'),
          ),
        ]),
      ),
      Expanded(
        child: async.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(tr('Could not load the list')),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: () => ref.invalidate(_directoryProvider(key)), child: Text(tr('Retry'))),
            ]),
          ),
          data: (first) {
            if (first.isEmpty) return Center(child: Text(tr('Nothing to show')));
            /* rows without an id are dropped (a missing id must never become the string "null") */
            final seen = <String>{};
            final list = [...first, ...(_extra[key] ?? const [])].where((e) {
              final id = ((e as Map)[_idKey] ?? '').toString();
              return id.isNotEmpty && seen.add(id);
            }).toList();
            if (list.isEmpty) return Center(child: Text(tr('Nothing to show')));
            return ListView.builder(
              padding: const EdgeInsets.only(bottom: 96),
              itemCount: list.length + 1,
              itemBuilder: (context, n) {
                if (n == list.length) {
                  if (_doneKeys.contains(key)) return const SizedBox(height: 12);
                  return Center(child: TextButton(onPressed: _loadingMore ? null : () => _more(key), child: Text(tr('Load more'))));
                }
                final i = list[n] as Map;
                final pic = (i['page_picture'] ?? i['group_picture'] ?? i['event_picture'] ?? '').toString();
                return ListTile(
                  onTap: !isSpaceId(i[_idKey]) ? null : () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => SpaceScreen(
                          type: widget.type == 'pages' ? 'page' : widget.type == 'groups' ? 'group' : 'event', id: i[_idKey].toString()))),
                  leading: CircleAvatar(backgroundImage: pic.isEmpty ? null : CachedNetworkImageProvider(pic, maxWidth: 192)),
                  title: Text(_title(i)),
                  subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_sub(i)),
                    const SizedBox(height: 6),
                    _button(i),
                  ]),
                );
              },
            );
          },
        ),
      ),
    ]);
  }
}
