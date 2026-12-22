import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../utilities/functions.dart'
    show decodeHtmlEntities, isTrue, sendAPIRequest;
import 'post_card.dart' show postReactionTypes, reactionVisuals;
import 'post_engagement.dart'
    show apiReactOutcome, ReactOutcome, showCommentsSheet, sharePostFlow;
import 'reaction_strip.dart' show ReactionStripController, reactionFace;
import '../screens/feed/reactors_sheet.dart' show showReactorsSheet;

/// The post bar under a photo in the full-screen viewer, usable outside a feed
/// card: author, caption that opens, the reaction faces (tap for the list), and
/// react / comment / share.
///
/// It only shows what the resolved post carries. Nothing is invented when the
/// post cannot be resolved: the caller then passes no footer at all.
class GalleryPostFooter extends StatefulWidget {
  final Map post;

  const GalleryPostFooter({super.key, required this.post});

  @override
  State<GalleryPostFooter> createState() => _GalleryPostFooterState();
}

class _GalleryPostFooterState extends State<GalleryPostFooter> {
  final ReactionStripController _strip = ReactionStripController();
  bool _captionOpen = false;
  bool _busy = false;
  late String? _reaction =
      isTrue(widget.post['i_react']) ? (widget.post['i_reaction']?.toString() ?? 'like') : null;
  late int _count = int.tryParse('${widget.post['reactions_total_count'] ?? 0}') ?? 0;

  String get _postId => (widget.post['post_id'] ?? '').toString();

  @override
  void dispose() {
    _strip.dismiss();
    super.dispose();
  }

  Future<void> _react(String type) async {
    if (_busy || _postId.isEmpty) return;
    final wasMine = _reaction;
    final wasCount = _count;
    final remove = wasMine == type;
    // The face and the count move now, before the request: the tap is the
    // user's, and waiting for the round trip made it feel stuck. The server
    // reply only decides whether this stands or is put back.
    setState(() {
      _busy = true;
      if (remove) {
        _count = _count > 0 ? _count - 1 : 0;
        _reaction = null;
      } else {
        if (wasMine == null) _count += 1;
        _reaction = type;
      }
    });
    final outcome = await apiReactOutcome(_postId, remove: remove, reaction: type);
    if (!mounted) return;
    if (outcome == ReactOutcome.ok) {
      setState(() => _busy = false);
      return;
    }
    // Not confirmed: put the strip back the way it was, and say so plainly.
    setState(() {
      _busy = false;
      _reaction = wasMine;
      _count = wasCount;
    });
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(tr('Reaction not confirmed. Checking the post.'))));
  }

  void _openStrip(BuildContext context, Rect anchor) {
    _strip.show(context,
        anchor: anchor,
        types: postReactionTypes(widget.post, _reaction),
        selected: _reaction,
        look: (t) {
          final v = reactionVisuals(t);
          return (icon: v.$1, color: v.$3, label: v.$2);
        },
        onPick: _react);
  }

  @override
  Widget build(BuildContext context) {
    final caption = decodeHtmlEntities((widget.post['text_plain'] ?? '').toString());
    final visuals =
        _reaction != null ? reactionVisuals(_reaction!) : (Icons.sentiment_satisfied_alt_outlined, tr('React'), Colors.white);
    Widget action(IconData icon, String label, VoidCallback? onTap,
            {Color color = Colors.white, Widget? lead}) =>
        TextButton.icon(
          onPressed: onTap,
          style: TextButton.styleFrom(foregroundColor: color),
          icon: lead ?? Icon(icon, size: 22),
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        );
    return SafeArea(
      top: false,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text((widget.post['post_author_name'] ?? '').toString(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w600, fontSize: 16)),
        ),
        if (caption.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
            child: GestureDetector(
              key: const Key('viewer_caption'),
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _captionOpen = !_captionOpen),
              child: Text(
                  _captionOpen
                      ? caption
                      : '$caption${caption.length > 60 ? ' … ${tr('more')}' : ''}',
                  key: const Key('viewer_caption_text'),
                  maxLines: _captionOpen ? null : 2,
                  overflow: _captionOpen ? null : TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 14)),
            ),
          ),
        const Spacer(),
        if (_count > 0)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: GestureDetector(
              key: const Key('viewer_reactors_open'),
              behavior: HitTestBehavior.opaque,
              onTap: () => showReactorsSheet(context, widget.post),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final r in postReactionTypes(widget.post, _reaction))
                    Padding(
                        padding: const EdgeInsetsDirectional.only(end: 2),
                        child: reactionFace(r, 18,
                            fallback: Icon(reactionVisuals(r).$1,
                                size: 16, color: reactionVisuals(r).$3))),
                  const SizedBox(width: 4),
                  Text('$_count',
                      style: const TextStyle(color: Colors.white70, fontSize: 13)),
                ]),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(children: [
            Builder(builder: (bctx) {
              Rect anchor() {
                final box = bctx.findRenderObject() as RenderBox;
                return box.localToGlobal(Offset.zero) & box.size;
              }

              return GestureDetector(
                key: const Key('viewer_react_button'),
                onLongPressStart: (_) => _openStrip(bctx, anchor()),
                onLongPressMoveUpdate: (d) => _strip.moveTo(d.globalPosition),
                onLongPressEnd: (d) => _strip.release(d.globalPosition),
                child: action(visuals.$1, '$_count', () => _react(_reaction ?? 'like'),
                    color: _reaction != null ? visuals.$3 : Colors.white,
                    lead: _reaction != null
                        ? reactionFace(_reaction!, 24,
                            play: _reaction == 'like',
                            fallback: Icon(visuals.$1, size: 22))
                        : null),
              );
            }),
            action(Icons.mode_comment_outlined,
                '${widget.post['comments'] ?? 0}', () {
              /* a smaller sheet in the photo viewer: the picture stays visible above it (M71-O) */
              if (_postId.isNotEmpty)
                showCommentsSheet(context, _postId, initialSize: 0.55);
            }),
            action(Icons.share_outlined, '${widget.post['shares'] ?? 0}', () {
              if (_postId.isNotEmpty) sharePostFlow(context, _postId);
            }),
          ]),
        ),
      ]),
    );
  }
}

/// The same post bar, for a viewer opened from somewhere that names the post
/// but does not carry it (a photo notification): it reads the post first.
///
/// Nothing is drawn until the post is in hand, and a failed read draws nothing
/// at all, so the bar never invents an author, a caption or a count.
Future<Map<String, dynamic>> Function(String postId) galleryPostFetcher =
    (postId) =>
        sendAPIRequest('feed/post', queryParameters: {'id': postId});

class ResolvedGalleryFooter extends StatefulWidget {
  final String postId;

  const ResolvedGalleryFooter({super.key, required this.postId});

  @override
  State<ResolvedGalleryFooter> createState() => _ResolvedGalleryFooterState();
}

class _ResolvedGalleryFooterState extends State<ResolvedGalleryFooter> {
  Map<String, dynamic>? _post;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await galleryPostFetcher(widget.postId);
      if (!mounted) return;
      final b = r['body'];
      final d = r['statusCode'] == 200 && b is Map ? b['data'] : null;
      if (d is Map) {
        setState(() => _post = Map<String, dynamic>.from(d));
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final post = _post;
    if (post == null) return const SizedBox.shrink();
    return GalleryPostFooter(post: post);
  }
}
