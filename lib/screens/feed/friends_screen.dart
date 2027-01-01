import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../utilities/functions.dart';
import 'profile_screen.dart';
import '../../widgets/empty_state.dart';

/// Replaceable in tests. offset is a PAGE INDEX (1, 2, ...); the first page sends none.
Future<Map<String, dynamic>> Function(String endpoint, Map<String, String> query) friendsFetcher =
    (endpoint, query) => sendAPIRequest(endpoint, queryParameters: query);

/// has_more of the first page of each list (top level next to data); null = unknown.
final ValueNotifier<bool?> friendsFirstHasMore = ValueNotifier<bool?>(null);
final ValueNotifier<bool?> requestsFirstHasMore = ValueNotifier<bool?>(null);
bool? _hm(dynamic r) {
  final b = r['body'];
  if (b is! Map || b['has_more'] == null) return null;
  return b['has_more'] == true || b['has_more'] == 1;
}

final _friendsProvider = FutureProvider.autoDispose.family<List<dynamic>, String>((ref, userId) async {
  final response = await friendsFetcher('feed/friends', userId.isEmpty ? {} : {'user_id': userId});
  if (response['statusCode'] != 200) throw 'error';
  friendsFirstHasMore.value = _hm(response);
  return List<dynamic>.from(response['body']['data'] ?? []);
});

final _requestsProvider = FutureProvider.autoDispose<List<dynamic>>((ref) async {
  final response = await friendsFetcher('feed/friend_requests', {});
  if (response['statusCode'] != 200) throw 'error';
  requestsFirstHasMore.value = _hm(response);
  return List<dynamic>.from(response['body']['data'] ?? []);
});

String _nameOf(Map u) {
  final full = (u['user_fullname'] ?? '').toString();
  if (full.isNotEmpty) return full;
  return '${u['user_firstname'] ?? ''} ${u['user_lastname'] ?? ''}'.trim();
}

/// Friends list. With no userId it is the viewer's own list plus a Requests tab.
class FriendsScreen extends ConsumerWidget {
  final String userId;
  final String title;
  const FriendsScreen({super.key, this.userId = '', this.title = ''});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = userId.isEmpty;
    final friends = _FriendsList(userId: userId);
    if (!own) {
      return Scaffold(appBar: AppBar(title: Text(title.isEmpty ? tr('Friends') : title)), body: friends);
    }
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('Friends')),
          bottom: TabBar(tabs: [Tab(text: tr('Friends')), Tab(text: tr('Requests'))]),
        ),
        body: TabBarView(children: [friends, const _RequestsList()]),
      ),
    );
  }
}

class _FriendsList extends ConsumerStatefulWidget {
  final String userId;
  const _FriendsList({required this.userId});

  @override
  ConsumerState<_FriendsList> createState() => _FriendsListState();
}

class _FriendsListState extends ConsumerState<_FriendsList> {
  final List<dynamic> _extra = [];
  int _page = 0;
  bool _done = false, _loading = false;

  Future<void> _more() async {
    setState(() => _loading = true);
    try {
      final r = await friendsFetcher('feed/friends', {if (widget.userId.isNotEmpty) 'user_id': widget.userId, 'offset': '${_page + 1}'});
      if (r['statusCode'] == 200) {
        final got = List<dynamic>.from(r['body']['data'] ?? []);
        _page += 1;
        if (got.isEmpty) {
          _done = true;
        } else {
          _extra.addAll(got);
        }
        if (_hm(r) == false) _done = true;
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(_friendsProvider(widget.userId));
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => _Retry(onRetry: () => ref.invalidate(_friendsProvider(widget.userId))),
      data: (first) {
        if (first.isEmpty) {
          return EmptyState(
              key: const Key('friends_empty'),
              icon: Icons.people_outline,
              title: tr('No friends to show'));
        }
        final seen = first.map((e) => (e as Map)['user_id'].toString()).toSet();
        final list = [...first, ..._extra.where((e) => seen.add((e as Map)['user_id'].toString()))];
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: 96),
          itemCount: list.length + 1,
          itemBuilder: (context, i) {
            if (i == list.length) {
              if (_done || (_page == 0 && friendsFirstHasMore.value == false)) return const SizedBox(height: 12);
              return Center(child: TextButton(key: const Key('friends_more'), onPressed: _loading ? null : _more, child: Text(tr('Load more'))));
            }
            final u = list[i] as Map;
            return ListTile(
              leading: CircleAvatar(backgroundImage: CachedNetworkImageProvider(u['user_picture']?.toString() ?? '',
                  maxWidth: 192)),
              title: Text(_nameOf(u)),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => ProfileScreen(username: u['user_name'].toString()),
              )),
            );
          },
        );
      },
    );
  }
}

class _RequestsList extends ConsumerStatefulWidget {
  const _RequestsList();

  @override
  ConsumerState<_RequestsList> createState() => _RequestsListState();
}

class _RequestsListState extends ConsumerState<_RequestsList> {
  final Set<String> _busy = {};
  final List<dynamic> _extra = [];
  int _page = 0;
  bool _done = false, _loading = false, _moreFailed = false;

  /// Answering a request removes it from the pending set, which shifts later
  /// pages, so any answer reloads from the first page.
  void _reset() {
    _extra.clear();
    _page = 0;
    _done = false;
    _moreFailed = false;
    ref.invalidate(_requestsProvider);
  }

  Future<void> _more() async {
    setState(() {
      _loading = true;
      _moreFailed = false;
    });
    try {
      final r = await friendsFetcher('feed/friend_requests', {'offset': '${_page + 1}'});
      if (r['statusCode'] == 200) {
        final got = List<dynamic>.from(r['body']['data'] ?? []);
        _page += 1;
        if (got.isEmpty) {
          _done = true;
        } else {
          _extra.addAll(got);
        }
        if (_hm(r) == false) _done = true;
      } else {
        _moreFailed = true;
      }
    } catch (_) {
      _moreFailed = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _answer(Map u, String action) async {
    final id = u['user_id'].toString();
    if (_busy.contains(id)) return;
    setState(() => _busy.add(id));
    var ok = false;
    try {
      final response = await sendAPIRequest('feed/connect', method: 'POST', body: {'do': action, 'id': id});
      ok = response['statusCode'] == 200;
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() => _busy.remove(id));
    if (ok) {
      _reset();
      ref.invalidate(_friendsProvider);
    } else {
      final m = ScaffoldMessenger.of(context);
      m.hideCurrentSnackBar();
      m.showSnackBar(SnackBar(
        content: Text(tr('Could not complete the action')),
        action: SnackBarAction(label: tr('Retry'), onPressed: () => _answer(u, action)),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(_requestsProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => _Retry(onRetry: _reset),
      data: (first) {
        if (first.isEmpty) return Center(child: Text(tr('No friend requests')));
        final seen = first.map((e) => (e as Map)['user_id'].toString()).toSet();
        final list = [...first, ..._extra.where((e) => seen.add((e as Map)['user_id'].toString()))];
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: 96),
          itemCount: list.length + 1,
          itemBuilder: (context, i) {
            if (i == list.length) {
              if (_done || (_page == 0 && requestsFirstHasMore.value == false)) return const SizedBox(height: 12);
              return Center(
                  child: TextButton(
                      key: const Key('requests_more'),
                      onPressed: _loading ? null : _more, child: Text(_moreFailed ? tr('Could not load more. Retry') : tr('Load more'))));
            }
            final u = list[i] as Map;
            final busy = _busy.contains(u['user_id'].toString());
            return ListTile(
              leading: CircleAvatar(backgroundImage: CachedNetworkImageProvider(u['user_picture']?.toString() ?? '',
                  maxWidth: 192)),
              title: Text(_nameOf(u)),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => ProfileScreen(username: u['user_name'].toString()),
              )),
              subtitle: Wrap(spacing: 8, runSpacing: 4, children: [
                FilledButton(onPressed: busy ? null : () => _answer(u, 'friend-accept'), child: Text(tr('Confirm'))),
                OutlinedButton(onPressed: busy ? null : () => _answer(u, 'friend-decline'), child: Text(tr('Delete request'))),
              ]),
            );
          },
        );
      },
    );
  }
}

class _Retry extends StatelessWidget {
  final VoidCallback onRetry;
  const _Retry({required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('Could not load the list')),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: onRetry, child: Text(tr('Retry'))),
        ]),
      );
}
