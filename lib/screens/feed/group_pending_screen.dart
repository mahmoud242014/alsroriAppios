import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import 'space_screen.dart' show debugGroupReader;

/// A group admin's queue: the posts that are waiting for approval.
///
/// Read from the site's own wall call with `pending=1`, which the site refuses to anyone who is not
/// the group's admin. The site draws two controls on this queue, «موافقة» and «رفض», and both routes
/// are the site's own: approve keeps the post, decline deletes it through the site's delete_post().
///
/// Test seams: the two calls. The defaults are the site's routes.
Future<Map<String, dynamic>> Function(String postId)? debugGroupApprove;
Future<Map<String, dynamic>> Function(String postId)? debugGroupDecline;

Future<bool> _approve(String postId) async {
  final r = debugGroupApprove != null
      ? await debugGroupApprove!(postId)
      : await sendAPIRequest('groups/post/approve', method: 'POST', body: {'post_id': postId});
  return r['statusCode'] == 200;
}

Future<bool> _decline(String postId) async {
  final r = debugGroupDecline != null
      ? await debugGroupDecline!(postId)
      : await sendAPIRequest('groups/post/decline', method: 'POST', body: {'post_id': postId});
  return r['statusCode'] == 200;
}

class GroupPendingScreen extends StatefulWidget {
  final String groupId;
  const GroupPendingScreen({super.key, required this.groupId});

  @override
  State<GroupPendingScreen> createState() => _GroupPendingScreenState();
}

class _GroupPendingScreenState extends State<GroupPendingScreen> {
  List<Map> _rows = const [];
  bool _loading = true;
  String _error = '';

  /// True once something was approved, so the page behind this one re-reads its wall on the way
  /// back instead of showing a post that is no longer waiting.
  bool _approved = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    /* feed/posts answers 400 for `group_id=0`, and the site means it: an id that is not a positive
       integer is not a group. Nothing is sent for one. */
    if (!RegExp(r'^[1-9][0-9]*$').hasMatch(widget.groupId)) {
      setState(() {
        _loading = false;
        _rows = const [];
        _error = '';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final r = debugGroupReader != null
          ? await debugGroupReader!('feed/posts', {'group_id': widget.groupId, 'pending': '1'})
          : await sendAPIRequest('feed/posts',
              queryParameters: {'group_id': widget.groupId, 'pending': '1', 'offset': '0'});
      final body = r['body'];
      final data = body is Map ? body['data'] : null;
      final posts = data is Map ? data['posts'] : null;
      if (!mounted) return;
      setState(() {
        _rows = posts is List ? posts.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const [];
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

  Future<void> _approveRow(String postId) async {
    try {
      if (!await _approve(postId)) return;
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _rows = _rows.where((r) => '${r['post_id']}' != postId).toList();
      _approved = true;
    });
  }

  Future<void> _declineRow(String postId) async {
    try {
      if (!await _decline(postId)) return;
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _rows = _rows.where((r) => '${r['post_id']}' != postId).toList();
      /* the wall behind this page has to re-read: a declined post is gone from it too */
      _approved = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        Navigator.of(context).pop(_approved);
      },
      child: _scaffold(),
    );
  }

  Widget _scaffold() {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Waiting for approval'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error.isNotEmpty
              ? Center(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(_error,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.75))),
                    const SizedBox(height: 10),
                    FilledButton.tonal(
                        key: const ValueKey('group_pending_retry'), onPressed: _load, child: Text(tr('Retry'))),
                  ]),
                )
              : _rows.isEmpty
                  ? Center(
                      key: const ValueKey('group_pending_empty'),
                      child: Text(tr('Nothing is waiting.'),
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
                              fontSize: 13)),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        key: const ValueKey('group_pending_list'),
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
                        itemCount: _rows.length,
                        itemBuilder: (context, i) {
                          final p = _rows[i];
                          final name = '${p['post_author_name'] ?? p['user_name'] ?? ''}';
                          final text = '${p['text_plain'] ?? p['text'] ?? ''}';
                          return Container(
                            key: ValueKey('group_pending_${p['post_id']}'),
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                            ),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(name,
                                  style: TextStyle(
                                      color: Theme.of(context).colorScheme.onSurface,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700)),
                              const SizedBox(height: 4),
                              Text(text,
                                  maxLines: 4,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.75),
                                      fontSize: 12.5,
                                      height: 1.5)),
                              const SizedBox(height: 8),
                              /* the site's own two controls on this queue: «موافقة» keeps the post,
                                 «رفض» is the site's ordinary delete */
                              Row(children: [
                                GestureDetector(
                                  key: ValueKey('group_approve_${p['post_id']}'),
                                  onTap: () => _approveRow('${p['post_id']}'),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFF2D6E),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(tr('Approve'),
                                        style: const TextStyle(
                                            color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                GestureDetector(
                                  key: ValueKey('group_decline_${p['post_id']}'),
                                  onTap: () => _declineRow('${p['post_id']}'),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: Colors.transparent,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurface
                                              .withValues(alpha: 0.45)),
                                    ),
                                    child: Text(tr('Decline'),
                                        style: TextStyle(
                                            color: Theme.of(context).colorScheme.onSurface,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800)),
                                  ),
                                ),
                              ]),
                            ]),
                          );
                        },
                      ),
                    ),
    );
  }
}
