import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import '../../widgets/post_engagement.dart';
import 'feed_screen.dart' show PostCard;

/// One post, opened from a notification. Loads GET feed/post (the site applies
/// its own privacy rules; a post the viewer may not see comes back as an error).
class PostDetailScreen extends StatefulWidget {
  final String postId;
  final bool openComments;
  final Future<dynamic> Function(String id)? loader; // tests
  const PostDetailScreen({super.key, required this.postId, this.openComments = false, this.loader});

  @override
  State<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<PostDetailScreen> {
  late Future<dynamic> _post;

  @override
  void initState() {
    super.initState();
    _post = _load();
  }

  Future<dynamic> _load() async {
    if (widget.loader != null) return widget.loader!(widget.postId);
    final r = await sendAPIRequest('feed/post', queryParameters: {'id': widget.postId});
    if (r['statusCode'] != 200) throw 'unavailable';
    return r['body']['data'];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Post'))),
      body: FutureBuilder<dynamic>(
        future: _post,
        builder: (context, s) {
          if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (s.hasError || s.data == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(tr('This post is not available'), textAlign: TextAlign.center),
              ),
            );
          }
          return _Loaded(post: s.data, openComments: widget.openComments);
        },
      ),
    );
  }
}

class _Loaded extends StatefulWidget {
  final dynamic post;
  final bool openComments;
  const _Loaded({required this.post, required this.openComments});
  @override
  State<_Loaded> createState() => _LoadedState();
}

class _LoadedState extends State<_Loaded> {
  @override
  void initState() {
    super.initState();
    if (widget.openComments) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showCommentsSheet(context, widget.post['post_id'].toString());
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 110),
      children: [PostCard(key: ValueKey('detail-${widget.post['post_id']}'), post: widget.post)],
    );
  }
}
