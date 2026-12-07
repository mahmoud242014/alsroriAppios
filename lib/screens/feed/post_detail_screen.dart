import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import '../../widgets/post_engagement.dart';
import '../../widgets/post_card.dart' show PostCard;
import 'reels_screen.dart';

/// Test hooks: replace the network loader and the reel player.
@visibleForTesting
Future<dynamic> Function(String id)? debugPostLoader;
@visibleForTesting
Widget Function(String id)? debugReelBuilder;

/// One post, opened from a notification. Loads GET feed/post (the site applies
/// its own privacy rules; a post the viewer may not see comes back as an error).
class PostDetailScreen extends StatefulWidget {
  final String postId;
  final bool openComments;
  final String? focusCommentId;
  final Future<dynamic> Function(String id)? loader; // tests
  /// Reels open in the full-screen reel player; tests can swap it.
  final Widget Function(String id)? reelBuilder; // tests; default is the real reel player
  const PostDetailScreen({super.key, required this.postId, this.openComments = false, this.focusCommentId, this.loader, this.reelBuilder});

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
    if (debugPostLoader != null) return debugPostLoader!(widget.postId);
    final r = await sendAPIRequest('feed/post', queryParameters: {'id': widget.postId});
    if (r['statusCode'] != 200) throw r['statusCode'];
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
                child: Text(tr('Could not open this post. It may have been deleted or you may not have access.'), textAlign: TextAlign.center),
              ),
            );
          }
          final d = s.data;
          if (d is Map && d['post_type'] == 'reel' && d['reel'] != null) {
            final custom = debugReelBuilder ?? widget.reelBuilder;
            if (custom != null) return custom(widget.postId);
            return ReelsScreen(startPostId: widget.postId, openComments: widget.openComments, focusCommentId: widget.focusCommentId);
          }
          return _Loaded(post: d, openComments: widget.openComments, focusCommentId: widget.focusCommentId);
        },
      ),
    );
  }
}

class _Loaded extends StatefulWidget {
  final dynamic post;
  final bool openComments;
  final String? focusCommentId;
  const _Loaded({required this.post, required this.openComments, this.focusCommentId});
  @override
  State<_Loaded> createState() => _LoadedState();
}

class _LoadedState extends State<_Loaded> {
  @override
  void initState() {
    super.initState();
    if (widget.openComments) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showCommentsSheet(context, widget.post['post_id'].toString(),
            totalComments: int.tryParse('${widget.post['comments'] ?? ''}'),
            focusCommentId: widget.focusCommentId);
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
