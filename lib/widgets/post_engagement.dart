import 'package:flutter/foundation.dart' show visibleForTesting;
import '../providers/user_provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/feed_provider.dart';
import '../utilities/functions.dart';
import 'reaction_art.dart';

/// Best playable URL of a reel/video object from the site: smaller renditions
/// first (mobile data), original last.
String? pickVideoSource(dynamic media) {
  if (media is! Map) return null;
  for (final k in [
    'source_720p',
    'source_480p',
    'source_360p',
    'source_240p',
    'source'
  ]) {
    final v = media[k]?.toString() ?? '';
    if (v.isNotEmpty) return v;
  }
  return null;
}

/// The reel/video media map of a post, or null.
Map? postMedia(dynamic post) {
  final m = post['reel'] ?? post['video'];
  return m is Map ? m : null;
}

void showSnack(BuildContext context, String message, {VoidCallback? retry}) {
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    content: Text(message),
    action: retry == null
        ? null
        : SnackBarAction(label: tr('Retry'), onPressed: retry),
  ));
}

Future<bool> apiReact(String postId,
    {required bool remove, String reaction = 'like'}) async {
  try {
    final r = remove
        ? await sendAPIRequest('feed/post/unreact',
            method: 'POST', body: {'id': postId})
        : await sendAPIRequest('feed/post/react',
            method: 'POST', body: {'id': postId, 'reaction': reaction});
    return r['statusCode'] == 200;
  } catch (_) {
    return false;
  }
}

Future<void> sharePostFlow(BuildContext context, String postId) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text(tr('Share this post to your timeline?')),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Cancel'))),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Share'))),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  var ok = false;
  try {
    final r = await sendAPIRequest('feed/post/share',
        method: 'POST', body: {'id': postId, 'message': ''});
    ok = r['statusCode'] == 200;
  } catch (_) {}
  if (!context.mounted) return;
  showSnack(context,
      ok ? tr('Post shared to your timeline') : tr('Could not share the post'),
      retry: ok ? null : () => sharePostFlow(context, postId));
}

String decodeHtml(String t) {
  const named = {
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
    'hearts': '\u2665',
    'nbsp': ' '
  };
  return t.replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'), (m) {
    final e = m.group(1)!;
    if (e.startsWith('#x') || e.startsWith('#X')) {
      final v = int.tryParse(e.substring(2), radix: 16);
      return v == null ? m.group(0)! : String.fromCharCode(v);
    }
    if (e.startsWith('#')) {
      final v = int.tryParse(e.substring(1));
      return v == null ? m.group(0)! : String.fromCharCode(v);
    }
    return named[e] ?? m.group(0)!;
  });
}

/// Test seam for the replies read (default: the site API).
@visibleForTesting
Future<Map<String, dynamic>> Function(String commentId) commentRepliesFetcher =
    (id) => sendAPIRequest('feed/replies', queryParameters: {'id': id});

/// Comments bottom sheet for any post id: read, write, replies, like,
/// edit and delete (own comments, as the server allows).
void showCommentsSheet(BuildContext context, String postId,
    {VoidCallback? onPosted, String? focusCommentId}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    clipBehavior: Clip.antiAlias,
    builder: (_) => _CommentsSheet(
        postId: postId, onPosted: onPosted, focusCommentId: focusCommentId),
  );
}

class _CommentsSheet extends ConsumerStatefulWidget {
  final String postId;
  final VoidCallback? onPosted;

  /// Comment a notification pointed at: shown first and highlighted when it is in the loaded page.
  final String? focusCommentId;
  const _CommentsSheet(
      {required this.postId, this.onPosted, this.focusCommentId});

  @override
  ConsumerState<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<_CommentsSheet> {
  final TextEditingController _text = TextEditingController();
  bool _sending = false;
  String? _error;
  String? _replyToId; /* parent comment id when replying */
  String? _replyToName;
  String? _editId; /* comment id being edited */
  final Map<String, List<dynamic>> _replies = {};
  final Set<String> _loadingReplies = {};
  final DraggableScrollableController _sheetCtl =
      DraggableScrollableController();
  bool _kbOpen = false;

  @override
  void dispose() {
    _sheetCtl.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _loadReplies(String commentId) async {
    setState(() => _loadingReplies.add(commentId));
    try {
      final r = await commentRepliesFetcher(commentId);
      if (r['statusCode'] == 200 && mounted) {
        _replies[commentId] = List<dynamic>.from(r['body']['data'] ?? []);
      } else if (mounted) {
        showSnack(context, tr('Could not load replies'),
            retry: () => _loadReplies(commentId));
      }
    } catch (_) {
      if (mounted)
        showSnack(context, tr('Could not load replies'),
            retry: () => _loadReplies(commentId));
    }
    if (mounted) setState(() => _loadingReplies.remove(commentId));
  }

  Future<void> _send() async {
    final message = _text.text.trim();
    if (message.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    var ok = false;
    try {
      final r = _editId != null
          ? await sendAPIRequest('feed/comment/edit',
              method: 'POST', body: {'id': _editId!, 'message': message})
          : await sendAPIRequest('feed/comment',
              method: 'POST',
              body: _replyToId != null
                  ? {
                      'id': widget.postId,
                      'reply_to': _replyToId!,
                      'message': message
                    }
                  : {'id': widget.postId, 'message': message});
      ok = r['statusCode'] == 200;
    } catch (_) {}
    if (!mounted) return;
    if (ok) {
      final parent = _replyToId;
      _text.clear();
      setState(() {
        _sending = false;
        _replyToId = null;
        _replyToName = null;
        _editId = null;
      });
      ref.invalidate(postCommentsProvider(widget.postId));
      if (parent != null) _loadReplies(parent);
      widget.onPosted?.call();
    } else {
      setState(() {
        _sending = false;
        _error = tr(
            'Could not post your comment. Your text is kept, tap send to retry.');
      });
    }
  }

  Future<void> _delete(Map c, {String? parentId}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(tr('Delete this comment?')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Delete'))),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    var ok = false;
    try {
      final r = await sendAPIRequest('feed/comment/delete',
          method: 'POST', body: {'id': c['comment_id'].toString()});
      ok = r['statusCode'] == 200;
    } catch (_) {}
    if (!mounted) return;
    if (ok) {
      if (parentId != null) {
        setState(() => _replies[parentId]?.removeWhere(
            (e) => e['comment_id'].toString() == c['comment_id'].toString()));
      }
      ref.invalidate(postCommentsProvider(widget.postId));
    } else {
      showSnack(context, tr('Could not delete the comment'),
          retry: () => _delete(c, parentId: parentId));
    }
  }

  Widget _tile(Map c, {String? parentId}) {
    final id = c['comment_id'].toString();
    final name =
        (c['author_name'] ?? c['comment_author_name'] ?? '').toString();
    final pic =
        (c['author_picture'] ?? c['comment_author_picture'] ?? '').toString();
    final body = decodeHtml((c['text_plain'] ?? c['text'] ?? '').toString());
    final repliesCount = int.tryParse('${c['replies'] ?? 0}') ?? 0;
    final loaded = _replies[id];
    final lineColor = Theme.of(context).colorScheme.outlineVariant;
    Widget threaded(Widget w) => parentId == null
        ? w
        : Container(
            key: ValueKey('thread-$id'),
            margin: const EdgeInsetsDirectional.only(start: 34),
            decoration: BoxDecoration(
                border: BorderDirectional(
                    start: BorderSide(color: lineColor, width: 2))),
            child: w);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      threaded(Padding(
        padding:
            EdgeInsetsDirectional.fromSTEB(parentId == null ? 12 : 14, 6, 4, 0),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(
              radius: parentId == null ? 18 : 14,
              backgroundImage:
                  pic.isEmpty ? null : CachedNetworkImageProvider(pic)),
          const SizedBox(width: 8),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Flexible(
                    child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                      color:
                          Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14)),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 13)),
                        if (body.isNotEmpty) Text(body),
                      ]),
                )),
                if (isTrue(c['edit_comment']) || isTrue(c['delete_comment']))
                  IconButton(
                    key: ValueKey('cm-$id'),
                    visualDensity: VisualDensity.compact,
                    constraints:
                        const BoxConstraints.tightFor(width: 36, height: 36),
                    padding: EdgeInsets.zero,
                    icon: const Icon(Icons.more_horiz, size: 22),
                    onPressed: () async {
                      final choice = await showModalBottomSheet<String>(
                        context: context,
                        builder: (ctx) => SafeArea(
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            if (isTrue(c['edit_comment']))
                              ListTile(
                                  key: const ValueKey('cm-edit'),
                                  leading: const Icon(Icons.edit_outlined),
                                  title: Text(tr('Edit')),
                                  onTap: () => Navigator.pop(ctx, 'edit')),
                            if (isTrue(c['delete_comment']))
                              ListTile(
                                  key: const ValueKey('cm-delete'),
                                  leading: const Icon(Icons.delete_outline),
                                  title: Text(tr('Delete')),
                                  onTap: () => Navigator.pop(ctx, 'delete')),
                          ]),
                        ),
                      );
                      if (!mounted || choice == null) return;
                      if (choice == 'edit') {
                        setState(() {
                          _editId = id;
                          _replyToId = null;
                          _replyToName = null;
                          _text.text = body;
                        });
                      } else {
                        _delete(c, parentId: parentId);
                      }
                    },
                  ),
              ]),
              _CommentActions(
                key: ValueKey('ca-$id'),
                comment: c,
                onReply: () => setState(() {
                  _replyToId = parentId ??
                      id; /* replies are one level deep, as on the site */
                  _replyToName = name;
                  _editId = null;
                }),
              ),
            ]),
          ),
        ]),
      )),
      if (parentId == null && repliesCount > 0 && loaded == null)
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 66),
          child: TextButton(
            key: ValueKey('vr-$id'),
            onPressed:
                _loadingReplies.contains(id) ? null : () => _loadReplies(id),
            child: Text('${tr('View replies')} ($repliesCount)'),
          ),
        ),
      if (loaded != null)
        for (final r in loaded) _tile(Map.from(r as Map), parentId: id),
    ]);
  }

  final List<dynamic> _moreComments = [];
  int _commentPage = 0;
  bool _noMoreComments = false, _loadingMoreComments = false;

  Future<void> _loadMoreComments() async {
    setState(() => _loadingMoreComments = true);
    try {
      final r = await sendAPIRequest('feed/comments', queryParameters: {
        'id': widget.postId,
        'offset': '${_commentPage + 1}'
      });
      if (r['statusCode'] == 200) {
        final got = List<dynamic>.from(r['body']['data'] ?? []);
        _commentPage += 1;
        if (got.isEmpty) {
          _noMoreComments = true;
        } else {
          _moreComments.addAll(got);
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _loadingMoreComments = false);
  }

  String get _meName {
    try {
      return (ref.read(userProvider)['user_fullname'] ?? '').toString();
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final comments = ref.watch(postCommentsProvider(widget.postId));
    /* The keyboard inset is taken OUTSIDE the draggable sheet and the sheet grows to fill what is left,
       so the comments stay readable above the composer instead of the 70% sheet being squeezed by the keyboard. */
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    if (keyboard > 0 != _kbOpen) {
      _kbOpen = keyboard > 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_sheetCtl.isAttached) return;
        _sheetCtl.animateTo(_kbOpen ? 1.0 : 0.7,
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      });
    }
    return Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: DraggableScrollableSheet(
          controller: _sheetCtl,
          expand: false,
          initialChildSize: _kbOpen ? 1.0 : 0.7,
          builder: (context, scroll) => Padding(
            padding: EdgeInsets.zero,
            child: Column(children: [
              Expanded(
                child: comments.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(child: Text('$e')),
                  data: (items) {
                    if (items.isEmpty)
                      return Center(child: Text(tr('No comments yet')));
                    final seen = items
                        .map((e) => (e as Map)['comment_id'].toString())
                        .toSet();
                    var all = [
                      ...items,
                      ...(_moreComments.where(
                          (e) => seen.add((e as Map)['comment_id'].toString())))
                    ];
                    final f = widget.focusCommentId;
                    if (f != null) {
                      final at = all.indexWhere(
                          (e) => (e as Map)['comment_id'].toString() == f);
                      if (at > 0)
                        all = [
                          all[at],
                          ...all.sublist(0, at),
                          ...all.sublist(at + 1)
                        ];
                    }
                    return ListView.builder(
                      controller: scroll,
                      itemCount: all.length + 1,
                      itemBuilder: (context, i) {
                        if (i < all.length) {
                          final t = _tile(Map.from(all[i] as Map));
                          if (widget.focusCommentId != null &&
                              (all[i] as Map)['comment_id'].toString() ==
                                  widget.focusCommentId) {
                            return Container(
                                key: const ValueKey('focused-comment'),
                                color: Theme.of(context)
                                    .colorScheme
                                    .primary
                                    .withValues(alpha: 0.12),
                                child: t);
                          }
                          return t;
                        }
                        if (!_noMoreComments) {
                          return Center(
                              child: TextButton(
                                  onPressed: _loadingMoreComments
                                      ? null
                                      : _loadMoreComments,
                                  child: Text(tr('Load more'))));
                        }
                        return const SizedBox(height: 12);
                      },
                    );
                  },
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: Text(_error!,
                      style: const TextStyle(color: Colors.red, fontSize: 12)),
                ),
              if (_replyToId != null || _editId != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
                  child: Row(children: [
                    Expanded(
                      child: Text(
                          _editId != null
                              ? tr('Editing comment')
                              : '${tr('Replying to')} $_replyToName',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.grey)),
                    ),
                    IconButton(
                      key: const ValueKey('cancel-compose'),
                      icon: const Icon(Icons.close, size: 16),
                      onPressed: () => setState(() {
                        _replyToId = null;
                        _replyToName = null;
                        _editId = null;
                        _text.clear();
                      }),
                    ),
                  ]),
                ),
              const Divider(height: 1),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _text,
                      decoration: InputDecoration(
                          hintText: _meName.isEmpty
                              ? tr('Write a comment')
                              : '${tr('Comment as')} $_meName',
                          filled: true,
                          fillColor: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide.none),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 10),
                          isDense: true),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('send-comment'),
                    icon: _sending
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.send),
                    onPressed: _sending ? null : _send,
                  ),
                ]),
              ),
            ]),
          ),
        ));
  }
}

/// Like / Reply row under a comment, with an optimistic like.
class _CommentActions extends StatefulWidget {
  final Map comment;
  final VoidCallback onReply;
  const _CommentActions(
      {super.key, required this.comment, required this.onReply});

  @override
  State<_CommentActions> createState() => _CommentActionsState();
}

class _CommentActionsState extends State<_CommentActions> {
  late bool _liked = isTrue(widget.comment['i_react']);
  late int _count =
      int.tryParse('${widget.comment['reactions_total_count'] ?? 0}') ?? 0;
  bool _busy = false;

  Future<void> _toggle() async {
    if (_busy) return;
    final snapL = _liked, snapC = _count;
    setState(() {
      _busy = true;
      _liked = !snapL;
      _count = snapL ? (snapC > 0 ? snapC - 1 : 0) : snapC + 1;
    });
    var ok = false;
    try {
      final r =
          await sendAPIRequest('feed/comment/react', method: 'POST', body: {
        'id': widget.comment['comment_id'].toString(),
        'reaction': 'like',
        if (snapL) 'remove': '1'
      });
      ok = r['statusCode'] == 200;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) {
        _liked = snapL;
        _count = snapC;
      }
    });
    if (!ok)
      showSnack(context, tr('Could not save your reaction'), retry: _toggle);
  }

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      TextButton(
        key: ValueKey('cl-${widget.comment['comment_id']}'),
        onPressed: _toggle,
        style: TextButton.styleFrom(
            minimumSize: const Size(0, 28),
            padding: const EdgeInsets.symmetric(horizontal: 8)),
        child: Text(_count > 0 ? '${tr('Like')} · $_count' : tr('Like'),
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _liked ? const Color(0xFF1877F2) : Colors.grey)),
      ),
      TextButton(
        key: ValueKey('cr-${widget.comment['comment_id']}'),
        onPressed: widget.onReply,
        style: TextButton.styleFrom(
            minimumSize: const Size(0, 28),
            padding: const EdgeInsets.symmetric(horizontal: 8)),
        child: Text(tr('Reply'),
            style: const TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey)),
      ),
      const Spacer(),
      if (_count > 0)
        CommentReactionSummary(
          key: ValueKey('crs-${widget.comment['comment_id']}'),
          comment: widget.comment,
          total: _count,
        ),
    ]);
  }
}

const _commentReactionOrder = [
  'like',
  'love',
  'haha',
  'yay',
  'wow',
  'sad',
  'angry'
];

/// Per-type reaction counts of one comment: up to three picture chips of the most used types
/// and the total. Reads the site's own `reaction_<type>_count` fields; when the server sends
/// none, only the total is shown with the Like picture (it never invents types).
List<MapEntry<String, int>> commentReactionTypes(Map comment) {
  final out = <MapEntry<String, int>>[];
  for (final t in _commentReactionOrder) {
    final n = int.tryParse('${comment['reaction_${t}_count'] ?? 0}') ?? 0;
    if (n > 0) out.add(MapEntry(t, n));
  }
  out.sort((a, b) => b.value.compareTo(a.value));
  return out;
}

class CommentReactionSummary extends StatelessWidget {
  final Map comment;
  final int total;
  const CommentReactionSummary(
      {super.key, required this.comment, required this.total});

  @override
  Widget build(BuildContext context) {
    var types =
        commentReactionTypes(comment).map((e) => e.key).take(3).toList();
    if (types.isEmpty) types = ['like'];
    return Semantics(
      label: '$total',
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final t in types)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 2),
            child: Image.memory(reactionPngBytes(t)!,
                key: ValueKey('crs-icon-$t'),
                width: 16,
                height: 16,
                gaplessPlayback: true),
          ),
        const SizedBox(width: 2),
        Text('$total',
            key: const ValueKey('crs-total'),
            style: const TextStyle(fontSize: 12, color: Colors.grey)),
        const SizedBox(width: 8),
      ]),
    );
  }
}
