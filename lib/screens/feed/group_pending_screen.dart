import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import 'space_screen.dart' show debugGroupReader;

/// A group admin's queue: the posts that are waiting for approval.
///
/// Read from the site's own wall call with `pending=1`, which the site refuses to anyone who is not
/// the group's admin. There is no approve control yet: the site's route for approving a group post
/// has not been given to the app, and a button that cannot do the thing it says is worse than a
/// queue that only shows what is waiting.
/// Test seam: the approve call. The default is the site's own route.
Future<Map<String, dynamic>> Function(String postId)? debugGroupApprove;

Future<bool> _approve(String postId) async {
  final r = debugGroupApprove != null
      ? await debugGroupApprove!(postId)
      : await sendAPIRequest('groups/post/approve', method: 'POST', body: {'post_id': postId});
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
                    Text(_error, style: const TextStyle(color: Colors.white70)),
                    const SizedBox(height: 10),
                    FilledButton.tonal(
                        key: const ValueKey('group_pending_retry'), onPressed: _load, child: Text(tr('Retry'))),
                  ]),
                )
              : _rows.isEmpty
                  ? Center(
                      key: const ValueKey('group_pending_empty'),
                      child: Text(tr('Nothing is waiting.'),
                          style: const TextStyle(color: Colors.white54, fontSize: 13)),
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
                              color: const Color(0xFF16181D),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFF232A36)),
                            ),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(name,
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                              const SizedBox(height: 4),
                              Text(text,
                                  maxLines: 4,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.5)),
                              const SizedBox(height: 8),
                              /* approve only: the site has no reject route at all, so there is no
                                 reject control to draw */
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: GestureDetector(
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
                              ),
                            ]),
                          );
                        },
                      ),
                    ),
    );
  }
}
