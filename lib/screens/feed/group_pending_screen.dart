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

  @override
  Widget build(BuildContext context) {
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
                            ]),
                          );
                        },
                      ),
                    ),
    );
  }
}
