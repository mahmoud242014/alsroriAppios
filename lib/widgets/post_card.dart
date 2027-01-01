import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utilities/relative_time.dart';
import '../providers/feed_provider.dart';
import '../providers/user_provider.dart';
import '../providers/system_provider.dart';
import '../screens/feed/profile_screen.dart';
import '../modals/report_modal.dart';
import '../screens/feed/reactors_sheet.dart';
import '../screens/feed/reels_screen.dart';
import '../screens/feed/product_write_screen.dart';
import '../screens/feed/videos_screen.dart' show WatchScreen;
import '../utilities/functions.dart';
import '../screens/feed/blog_write_screen.dart' show BlogWriteScreen;
import 'purchases_soon.dart';
import '../providers/identity_provider.dart';
import '../utilities/purchases_api.dart'
    show postPurchaseBody, postPurchaseRequest, purchasesLive;
import 'purchase_sheet.dart'
    show PurchaseAsk, purchaseRefusalText, runWalletPurchase;
import '../utilities/post_pattern.dart';
import 'feed_video_preview.dart';
import '../utilities/dock_metrics.dart' show kDockBarHeight;
import 'like_burst.dart';
import 'photo_grid.dart';
import '../screens/feed/review_sheet.dart';
import 'post_engagement.dart';
import 'reaction_strip.dart'
    show
        ReactionStripController,
        anyVerifiedReaction,
        reactionFace,
        reactionLabel;
import 'reaction_sync.dart';
import '../utilities/ar_count.dart';
import 'tab_navigator.dart' show mediaRoute;
import 'shared_post_origin.dart';
import 'site_reaction_art.dart';
import 'family_badge.dart';

/// One newsfeed post: header, text, photos, counts, actions.

/// The stats the site prints under a post, in its own order, using the
/// formatted strings the post object carries when the site sent them.
/// Reactions stay on the left of the row, where the icons are.
String postStatsLine(Map post, String Function(String) tr, {bool arabic = false}) {
  String pick(String formatted, String raw) {
    final f = '${post[formatted] ?? ''}'.trim();
    if (f.isNotEmpty) return f;
    final r = '${post[raw] ?? ''}'.trim();
    return r.isEmpty ? '0' : r;
  }

  /* Arabic counts a noun three ways and has its own zero, so «2 التعليقات» is wrong in a way that
     reads as machine translation. A plain number goes through arCount; a shorthand the site has
     already formatted (1.2K) is kept as it is, because counting it again would print 12. */
  String count(String formatted, String raw,
      {required String one,
      required String two,
      required String few,
      required String many,
      required String plural,
      required String none}) {
    final f = pick(formatted, raw);
    final plain = RegExp(r'^\d+$').hasMatch(f) ? int.tryParse(f) : null;
    if (plain == null) return '$f $plural';
    return arCount(plain,
        arabic: arabic, one: one, two: two, few: few, many: many, plural: plural, zero: none);
  }

  return [
    count('comments_formatted', 'comments',
        one: tr('comment one'),
        two: tr('comment two'),
        few: tr('comment few'),
        many: tr('comment many'),
        plural: tr('Comments'),
        none: tr('comment none')),
    count('views_formatted', 'views',
        one: tr('view one'),
        two: tr('view two'),
        few: tr('view few'),
        many: tr('view many'),
        plural: tr('Views'),
        none: tr('view none')),
    count('reviews_count_formatted', 'reviews_count',
        one: tr('review one'),
        two: tr('review two'),
        few: tr('review few'),
        many: tr('review many'),
        plural: tr('Reviews'),
        none: tr('review none')),
  ].join(' · ');
}

/// Whether a shared post's original has anything of its own to show: text, a picture, or a
/// video. A box with only an author line is the sharer's own header again.
bool _originHasContent(Map origin) {
  if (decodeHtml('${origin['text_plain'] ?? ''}').trim().isNotEmpty) return true;
  final photos = origin['photos'];
  if (photos is List && photos.isNotEmpty) return true;
  if (origin['media'] is Map) return true;
  if ('${origin['video'] ?? ''}'.trim().isNotEmpty) return true;
  return false;
}

class PostCard extends ConsumerStatefulWidget {
  final dynamic post;
  final PhotoBuilder? photoBuilder; // tests render with offline images
  final ImageProvider Function(String url)?
      galleryProvider; // same, for the full screen viewer

  const PostCard(
      {super.key, required this.post, this.photoBuilder, this.galleryProvider});

  /// Test seam: how the author's avatar is drawn. Null keeps the network provider, so the app
  /// itself is unchanged; the store screenshots set it to hand in an offline picture.
  @visibleForTesting
  static Widget Function(String url)? debugAvatarBuilder;

  /// Sends the wanted reaction (null removes it). Returns 200 only for HTTP 200 with status "success",
  /// the API's own rejection code (400/401/403/404 with status "error"), or 0 for anything else
  /// (5xx, malformed or non-API body): then the server's state is UNKNOWN. Tests replace it.
  static Future<int?> Function(String postId, String? reaction) reactRequest =
      (id, r) async {
    final response = r == null
        ? await sendAPIRequest('feed/post/unreact',
            method: 'POST', body: {'id': id, ...identityFields()})
        : await sendAPIRequest('feed/post/react',
            method: 'POST', body: {'id': id, 'reaction': r, ...identityFields()});
    final code = response['statusCode'];
    final b = response['body'];
    final st = b is Map ? b['status'] : null;
    if (code == 200 && st == 'success') return 200;
    if (code is int &&
        const [400, 401, 403, 404].contains(code) &&
        st == 'error') return code;
    return 0;
  };

  /// Re-reads one post (GET feed/post) so the real reaction state replaces an unconfirmed one.
  /// Returns the post map, or null when it could not be read or is not the post asked for.
  static Future<Map<String, dynamic>?> Function(String postId) readRequest =
      (id) => postStateReader(id);
  static Duration reactTimeout = const Duration(seconds: 20);

  /// Post menu actions (save, hide, pin, comments). Same outcome model as reactions: 200 with status
  /// success is ok (data returned), 400/401/403/404 with status error is a known refusal (its message
  /// is shown), anything else is UNKNOWN: the screen keeps its state, says it is not confirmed and
  /// offers an explicit retry. Nothing is ever resent automatically. Tests replace it.
  static Future<PostActionResult> Function(
          String endpoint, Map<String, dynamic> body) menuRequest =
      (endpoint, body) async {
    try {
      final r = await sendAPIRequest(endpoint, method: 'POST', body: body);
      final code = r['statusCode'];
      final b = r['body'];
      final st = b is Map ? b['status'] : null;
      if (code == 200 && st == 'success')
        return PostActionResult.ok(b['data'] is Map
            ? Map<String, dynamic>.from(b['data'] as Map)
            : const {});
      if (code is int &&
          const [400, 401, 403, 404].contains(code) &&
          st == 'error') {
        return PostActionResult.refused(
            b['message'] is String ? b['message'] as String : '');
      }
    } catch (_) {}
    return const PostActionResult.unknown();
  };

  /// The product categories the edit form offers, read from feed/modules.
  @visibleForTesting
  static Future<List<Map>> Function() productCategoriesReader = () async {
    final r = await sendAPIRequest('feed/modules');
    final d = r['statusCode'] == 200 && r['body'] is Map ? (r['body'] as Map)['data'] : null;
    if (d is! Map) return const [];
    return [for (final x in (d['market_categories'] as List? ?? const [])) if (x is Map) Map.from(x)];
  };

  /// The article categories the edit form offers, read from feed/modules.
  @visibleForTesting
  static Future<List<Map>> Function() articleCategoriesReader = () async {
    final r = await sendAPIRequest('feed/modules');
    final d = r['statusCode'] == 200 && r['body'] is Map ? (r['body'] as Map)['data'] : null;
    if (d is! Map) return const [];
    return [for (final x in (d['blog_categories'] as List? ?? const [])) if (x is Map) Map.from(x)];
  };

  @override
  ConsumerState<PostCard> createState() => _PostCardState();
}

enum PostActionKind { ok, refused, unknown }

class PostActionResult {
  final PostActionKind kind;
  final Map<String, dynamic> data;
  final String message;
  const PostActionResult.ok(this.data)
      : kind = PostActionKind.ok,
        message = '';
  const PostActionResult.refused(this.message)
      : kind = PostActionKind.refused,
        data = const {};
  const PostActionResult.unknown()
      : kind = PostActionKind.unknown,
        data = const {},
        message = '';
}

class _PostCardState extends ConsumerState<PostCard> {
  dynamic get post => widget.post;

  /* optimistic reaction state, re-synced whenever the server post changes */
  bool _reacted = false;
  String? _reaction;

  /// The viewer's own verification, which decides the skin on their own reaction state: the skin
  /// belongs to the member who reacted, and on your own reaction that member is you.
  bool get _iAmVerified =>
      isTrue(ref.read(userProvider)['user_verified']);

  int _count = 0;
  bool _reactBusy = false;

  /* Double tap on a photo adds a Like like Facebook. It never removes a reaction the viewer already has
     (a stray double tap must not undo it); the heart only confirms. The burst starts at the finger. */
  void _doubleTapReact(Offset at) {
    final wasReacted = _reacted;
    if (!wasReacted) _react('like');
    showLikeBurst(context, at,
        size: 120,
        reacting: wasReacted || _reacted,
        icon: reactionFace(_reaction ?? 'like', 120,
            verified: _iAmVerified, play: true));
  }

  /// The burst out of a reaction button the finger just pressed, starting at that button.
  ///
  /// A press that takes a reaction off draws nothing, the same way the site only celebrates the one
  /// that goes on.
  void _reactFromButton(BuildContext button, String type) {
    /* while the strip is up it owns the button: a tap that lands as the finger lifts from a long
       press must not toggle the reaction and rebuild the card under the open strip */
    if (_strip.isOpen) return;
    if (!_reacted) {
      showLikeBurst(context, burstPointFrom(button),
          size: 120,
          reacting: true,
          icon: reactionFace(type, 120, verified: _iAmVerified, play: true));
    }
    _react(type);
  }

  bool _shareBusy = false;

  /* post menu state: confirmed server values only (set from the post, then from a 200 answer) */
  bool _saved = false;
  bool _pinned = false;
  bool _commentsOff = false;
  bool _hidden = false;
  bool _menuBusy = false;

  void _syncMeta() {
    _saved = isTrue(post['i_save']);
    _pinned = isTrue(post['pinned']);
    _commentsOff = isTrue(post['comments_disabled']);
  }

  /* one menu request at a time per card; the caller supplies what to do with a confirmed answer */
  Future<void> _menuAction(String endpoint, Map<String, dynamic> body,
      bool Function(Map<String, dynamic> data) onOk,
      {required String okMessage}) async {
    if (_menuBusy) return;
    setState(() => _menuBusy = true);
    final res = await PostCard.menuRequest(endpoint, body);
    if (!mounted) return;
    setState(() => _menuBusy = false);
    switch (res.kind) {
      case PostActionKind.ok:
        /* a 200 whose data does not show the asked state is not a confirmation */
        var confirmed = false;
        setState(() => confirmed = onOk(res.data));
        if (confirmed) {
          _toast(tr(okMessage));
        } else {
          _toast(
              tr(
                  'Not confirmed. The site did not answer clearly. Check before trying again.'),
              retry: () =>
                  _menuAction(endpoint, body, onOk, okMessage: okMessage));
        }
      case PostActionKind.refused:
        _toast(res.message.isNotEmpty
            ? res.message
            : tr('Could not complete the action'));
      case PostActionKind.unknown:
        _toast(
            tr(
                'Not confirmed. The site did not answer clearly. Check before trying again.'),
            retry: () =>
                _menuAction(endpoint, body, onOk, okMessage: okMessage));
    }
  }

  void _toggleSave() {
    final want = !_saved;
    _menuAction('feed/post/save',
        {'post_id': '${post['post_id']}', 'save': want ? 1 : 0}, (d) {
      if (d['i_save'] != want) return false;
      _saved = want;
      return true;
    }, okMessage: want ? 'Post saved' : 'Post removed from saved');
  }

  void _togglePin() {
    final want = !_pinned;
    _menuAction(
        'feed/post/pin', {'post_id': '${post['post_id']}', 'pin': want ? 1 : 0},
        (d) {
      if (d['pinned'] != want) return false;
      _pinned = want;
      return true;
    }, okMessage: want ? 'Post pinned' : 'Post unpinned');
  }

  void _toggleComments() {
    final enable = _commentsOff;
    _menuAction('feed/post/comments_toggle',
        {'post_id': '${post['post_id']}', 'enable': enable ? 1 : 0}, (d) {
      final off = d['comments_disabled'] == true ||
          d['comments_disabled'] == '1' ||
          d['comments_disabled'] == 1;
      if (off == enable) return false;
      _commentsOff = off;
      return true;
    }, okMessage: enable ? 'Comments turned on' : 'Comments turned off');
  }

  void _hidePost() {
    _menuAction('feed/post/hide', {'post_id': '${post['post_id']}'}, (d) {
      if (d['hidden'] != true) return false;
      _hidden = true;
      return true;
    }, okMessage: 'Post hidden');
  }

  @override
  void initState() {
    /* a colored post may arrive before the composer was ever opened, so the pattern list is
       read once here; until it lands the post draws as its text, then repaints with its background */
    if (postPatternOf(widget.post) == null &&
        postPatternId(widget.post) > 0 &&
        postPatterns.isEmpty) {
      ensurePostPatterns().then((_) {
        if (mounted) setState(() {});
      });
    }
    super.initState();
    _syncFromPost();
    _syncMeta();
  }

  @override
  void didUpdateWidget(covariant PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_menuBusy &&
        (oldWidget.post['i_save'] != post['i_save'] ||
            oldWidget.post['pinned'] != post['pinned'] ||
            oldWidget.post['comments_disabled'] != post['comments_disabled'])) {
      _syncMeta();
    }
    /* only a post whose own reaction fields changed may replace a confirmed reaction: see
       shouldTakeReactionFromPost for why a plain rebuild must not */
    if (shouldTakeReactionFromPost(
      oldReacted: oldWidget.post['i_react'] == true,
      oldReaction: oldWidget.post['i_reaction']?.toString(),
      newReacted: post['i_react'] == true,
      newReaction: post['i_reaction']?.toString(),
      busy: _reactBusy,
      late: _late != null,
      unknown: _srvUnknown,
    )) {
      _syncFromPost();
    }
  }

  void _syncFromPost() {
    _reacted = post['i_react'] == true;
    _reaction = _reacted ? (post['i_reaction']?.toString() ?? 'like') : null;
    _count = int.tryParse('${post['reactions_total_count'] ?? 0}') ?? 0;
    _srvReacted = _reacted;
    _srvReaction = _reaction;
    _srvCount = _count;
    _wanted = _reaction;
  }

  void _toast(String message,
      {VoidCallback? retry, String retryLabel = 'Retry'}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(message),
      action: retry == null
          ? null
          : SnackBarAction(label: tr(retryLabel), onPressed: retry),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final photos = (post['photos'] as List?) ?? const [];
    final text = _paidLocked
        ? ''
        : decodeHtml('${_paid?['paid_text'] ?? post['text_plain'] ?? ''}');
    final timeRaw = post['time']?.toString() ?? '';
    DateTime? time;
    try {
      time = convertedTime(timeRaw); /* the site stores UTC */
    } catch (_) {}

    if (_hidden) return const SizedBox.shrink(key: Key('post_hidden'));
    return Card(
      /* one card shape for the app: the same 14 the settings tiles use, and the gap the feed's
         own spacers use, so a post and a tile are the same object at different sizes */
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            onTap: _authorUsername() == null
                ? null
                : () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) =>
                        ProfileScreen(
                            username: _authorUsername()!,
                            userId: '${post['post_author_id'] ?? post['user_id'] ?? ''}'))),
            leading: PostCard.debugAvatarBuilder != null
                ? PostCard.debugAvatarBuilder!(
                    post['post_author_picture']?.toString() ?? '')
                : Builder(builder: (context) {
                    final picture = post['post_author_picture']?.toString() ?? '';
                    final name = post['post_author_name']?.toString().trim() ?? '';
                    return CircleAvatar(
                      radius: 20,
                      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                      backgroundImage: picture.isEmpty
                          ? null
                          : CachedNetworkImageProvider(picture,
                              maxWidth: 192), /* decode at avatar size, not at the photo's full size */
                      /* a member with no picture: their first letter, the same way the page header
                         and the chat list draw one. An empty circle reads as a failed image. */
                      child: picture.isNotEmpty
                          ? null
                          : name.isEmpty
                              /* no name to take a letter from: a person, not a symbol. '#' reads as
                                 a hashtag, not as somebody. */
                              ? Icon(Icons.person,
                                  size: 22,
                                  color: Theme.of(context).colorScheme.onPrimaryContainer)
                              : Text(
                                  name.characters.first.toUpperCase(),
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      color: Theme.of(context).colorScheme.onPrimaryContainer),
                                ),
                    );
                  }),
            /* the site's order: the A badge, then the name, then the blue check */
            title: AuthorLine(
              name: post['post_author_name']?.toString() ?? '',
              verified: isTrue(post['post_author_verified']),
              family: familyFlagOf(post),
              style: const TextStyle(fontWeight: FontWeight.w600),
              badgeSize: 18,
              tickSize: 15,
            ),
            trailing: PopupMenuButton<String>(
              key: const Key('post_menu'),
              icon: const Icon(Icons.more_horiz),
              enabled: !_menuBusy,
              onSelected: (v) {
                switch (v) {
                  case 'edit':
                    _editPost(context, ref);
                  case 'product_edit':
                    _editProduct(context);
                  case 'blog_edit':
                    _editArticle(context);
                  case 'delete':
                    _deletePost(context, ref);
                  case 'save':
                    _toggleSave();
                  case 'hide':
                    _hidePost();
                  case 'pin':
                    _togglePin();
                  case 'comments':
                    _toggleComments();
                  case 'report':
                    _reportPost(context, post);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                    value: 'save',
                    child: Text(_saved ? tr('Unsave post') : tr('Save post'))),
                if (isTrue(post['manage_post'])) ...[
                  PopupMenuItem(
                      value: 'pin',
                      child: Text(_pinned ? tr('Unpin post') : tr('Pin post'))),
                  PopupMenuItem(
                      value: 'comments',
                      child: Text(_commentsOff
                          ? tr('Turn on comments')
                          : tr('Turn off comments'))),
                  PopupMenuItem(value: 'edit', child: Text(tr('Edit post'))),
                  if (_article != null)
                    PopupMenuItem(
                        key: const Key('post_edit_article'),
                        value: 'blog_edit',
                        child: Text(tr('Edit article'))),
                  if (_product != null)
                    PopupMenuItem(
                        key: const Key('post_edit_product'),
                        value: 'product_edit',
                        child: Text(tr('Edit product'))),
                  PopupMenuItem(
                      value: 'delete', child: Text(tr('Delete post'))),
                ] else
                  PopupMenuItem(value: 'hide', child: Text(tr('Hide post'))),
                PopupMenuItem(
                    value: 'report',
                    key: const Key('post_report'),
                    child: Text(tr('Report'))),
              ],
            ),
            subtitle: Row(
              children: [
                if (time != null)
                  Flexible(
                    child: Text(
                        relativeTime(context, time),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12)),
                  ),
                if (_pinned)
                  Padding(
                      padding: EdgeInsets.only(left: 4),
                      child: Icon(Icons.push_pin,
                          key: Key('post_pinned_icon'),
                          size: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant)),
                if (_saved)
                  Padding(
                      padding: EdgeInsets.only(left: 4),
                      child: Icon(Icons.bookmark,
                          key: Key('post_saved_icon'),
                          size: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(width: 4),
                if ('${post['privacy'] ?? ''}'.isNotEmpty)
                  Icon(
                    post['privacy'] == 'public'
                        ? Icons.public
                        : (post['privacy'] == 'friends' ? Icons.group : Icons.lock),
                    size: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
              ],
            ),
          ),
          if (text.isNotEmpty)
            /* a colored post keeps its background: the site stores the pattern with the post,
               and drawing the text alone is what made it look like a plain post */
            if (postPatternOf(post) != null)
              ColoredPostBody(pattern: postPatternOf(post)!, text: text)
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Text(text,
                    style: (photos.isEmpty &&
                            text.length <= 85 &&
                            !text.contains('\n'))
                        ? const TextStyle(fontSize: 22, height: 1.3)
                        : const TextStyle(fontSize: 15.5, height: 1.35)),
              ),
          if (_paidLocked)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: Container(
                key: const Key('post_paid_locked'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.lock_outline, size: 26),
                  const SizedBox(height: 6),
                  Text(tr('This content is paid.'), textAlign: TextAlign.center),
                  const SizedBox(height: 10),
                  if (purchasesLive)
                    FilledButton(
                        key: const Key('post_unlock'),
                        onPressed: _unlockPost,
                        child: Text(tr('Unlock with the wallet')))
                  else
                    PurchasesSoon(label: tr('Unlock with the wallet'), name: 'post_unlock'),
                ]),
              ),
            ),
          if (!_paidLocked && '${_paid?['paid_image'] ?? ''}'.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: widget.photoBuilder?.call('${_paid!['paid_image']}') ??
                  CachedNetworkImage(
                      imageUrl: '${_paid!['paid_image']}',
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => const SizedBox(
                          height: 160, child: ColoredBox(color: Color(0xFF20242C))),
                    ),
            ),
          if (post['post_type'] == 'shared')
            /* A share carries the original post in `origin` (absolute URLs);
               without it the card showed only the sharer's line. The site
               drops the share when the original is gone or invisible, so a
               missing origin here is unexpected: show a quiet notice. */
            /* A share whose original carries nothing but the author line drew a bordered box with
               an avatar, a name and a time and no post inside it - it read as a second author card
               under the sharer's own. A preview needs something to preview. */
            if (post['origin'] is Map && _originHasContent(post['origin'] as Map))
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: post['origin'] is Map
                  ? SharedPostOrigin(
                      origin: post['origin'] as Map,
                      photoBuilder: widget.photoBuilder)
                  : Container(
                      key: const Key('shared_origin_missing'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainerHighest,
                        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(tr('This post is not available'),
                          style: TextStyle(
                              fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    ),
            ),
          if (photos.isNotEmpty)
            Stack(alignment: Alignment.center, children: [
              PostPhotosGrid(
                  photos: photos,
                  photoBuilder: widget.photoBuilder,
                  onDoubleTap: _doubleTapReact,
                  galleryProvider: widget.galleryProvider,
                  galleryFooter: _viewerFooter,
                  galleryListenable: _viewerTick),
            ]),
          if (postMedia(post) != null &&
              (post['post_type'] == 'reel' ||
                  post['post_type'] == 'video' ||
                  post['post_type'] == 'combo'))
            AspectRatio(
              key: ValueKey('post-video-${post['post_id']}'),
              /* a reel is tall: the wide 16:9 frame it used to share with ordinary videos made
                 every reel on the feed look like a landscape clip */
              aspectRatio: post['post_type'] == 'reel' ? 9 / 16 : 16 / 9,
              child: pickVideoSource(postMedia(post)) != null
                  /* Facebook-style muted autoplay preview; the poster stays
                     behind it so the frame is never a flat black box. */
                  ? FeedVideoPreview(
                      videoUrl: pickVideoSource(postMedia(post))!,
                      posterUrl: (postMedia(post)?['thumbnail'] ?? '')
                              .toString()
                              .isNotEmpty
                          ? postMedia(post)!['thumbnail'].toString()
                          : null,
                      onTap: () => Navigator.of(context).push(mediaRoute((_) =>
                          post['post_type'] == 'reel'
                              ? ReelsScreen(
                                  startPostId: post['post_id'].toString())
                              : WatchScreen(post: post))),
                    )
                  : InkWell(
                      onTap: () => Navigator.of(context).push(mediaRoute((_) =>
                          post['post_type'] == 'reel'
                              ? ReelsScreen(
                                  startPostId: post['post_id'].toString())
                              : WatchScreen(post: post))),
                      child: Stack(fit: StackFit.expand, children: [
                        Container(color: Colors.black),
                        if ((postMedia(post)?['thumbnail'] ?? '')
                            .toString()
                            .isNotEmpty)
                          CachedNetworkImage(
                              imageUrl:
                                  postMedia(post)!['thumbnail'].toString(),
                              memCacheWidth: 1080,
                              fit: BoxFit.cover,
                              errorWidget: (_, __, ___) =>
                                  const ColoredBox(color: Colors.black)),
                        const Center(
                            child: Icon(Icons.play_circle_fill,
                                color: Colors.white70, size: 56)),
                      ]),
                    ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                GestureDetector(
                  key: const Key('post_reactors_open'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _count > 0
                      ? () => showReactorsSheet(context, post)
                      : null,
                  child: Row(children: [
                    for (final r in postReactionTypes(post, _reaction))
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 2),
                        child: KeyedSubtree(
                          key: Key('post_reaction_badge_$r'),
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: reactionFace(r, 18,
                                verified: anyVerifiedReaction(post, r),
                                fallback: Container(
                                    decoration: BoxDecoration(
                                        color: _reactionVisuals(r).$3,
                                        shape: BoxShape.circle),
                                    child: Icon(_reactionVisuals(r).$1,
                                        size: 10, color: Colors.white))),
                          ),
                        ),
                      ),
                    /* no count when nobody reacted: a lone "0" beside the row read as a fourth
                       figure with no label of its own */
                    if (_count > 0) ...[
                      const SizedBox(width: 4),
                      Text('$_count',
                          style:
                              TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    ],
                  ]),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(postStatsLine(post, tr,
                      arabic: Localizations.localeOf(context).languageCode == 'ar'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Row(
            key: const Key('post_actions'),
            children: [
              Expanded(child: Builder(builder: (context) {
                final reacted = _reacted;
                final reaction = _reaction;
                final visuals = reacted
                    ? _reactionVisuals(reaction)
                    : (
                        /* the same family as the reaction that replaces it: a thumbs-up, empty and
                           grey until the member reacts */
                        Icons.thumb_up_outlined,
                        tr('React'),
                        Theme.of(context).colorScheme.onSurfaceVariant
                      );
                Rect anchor() {
                  final box = context.findRenderObject() as RenderBox;
                  return box.localToGlobal(Offset.zero) & box.size;
                }

                return GestureDetector(
                  key: const Key('post_react_button'),
                  onLongPressStart: (_) => _openStrip(context, anchor()),
                  onLongPressMoveUpdate: (d) => _strip.moveTo(d.globalPosition),
                  onLongPressEnd: (d) => _strip.release(d.globalPosition),
                  child: TextButton.icon(
                    onPressed: () => _reactFromButton(context, reaction ?? 'like'),
                    /* Before the member reacts the button shows the neutral outline, never the
                       love picture: a filled heart beside a zero count read as "I already reacted"
                       on every post in the feed. */
                    icon: reaction == null
                        ? Icon(visuals.$1, size: 20, color: visuals.$3)
                        : reactionFace(reaction, 22,
                            verified: _iAmVerified,
                            fallback: Icon(visuals.$1, size: 20),
                            play: reaction == 'like'),
                    /* one line: at 360dp the old word broke after "تفاع" and left a bare "ل" */
                    /* a narrow phone gives four actions one row: the word shrinks to fit instead of being
                       cut to «مشارك…» */
                    /* «أحبته» is the word for a reaction already given; on a post nobody reacted
                       to it read as "I already did this". The button says the action until the
                       member takes it, then their own reaction's word. */
                    label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(reaction == null ? tr('Like') : reactionActionLabel(reaction),
                            maxLines: 1, softWrap: false)),
                    style: TextButton.styleFrom(
                      foregroundColor: reacted
                          ? visuals.$3
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      minimumSize: const Size(0, 40),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                );
              })),
              /* the review control is not drawn on your own post, and not on a node whose
                 reviews are off: the site's own rule, and the reason a refusal sheet could
                 open on his own post at all */
              if (!isTrue(post['manage_post']) &&
                  (post['can_review'] == null || isTrue(post['can_review'])))
              Expanded(
                child: TextButton.icon(
                  key: const Key('post_review_button'),
                  onPressed: () => _openReview(context),
                  /* four actions share one row on a narrow phone: no side padding to speak of,
                     and a label that stays on one line instead of wrapping a letter at a time */
                  style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      minimumSize: const Size(0, 40),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  icon: const Icon(Icons.rate_review_outlined, size: 20),
                  /* the site's own word for this action, not the wallet/tips "Review" */
                  label: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Rate'), maxLines: 1, softWrap: false)),
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  onPressed: () => _showComments(context, ref),
                  /* four actions share one row on a narrow phone: no side padding to speak of,
                     and a label that stays on one line instead of wrapping a letter at a time */
                  style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      minimumSize: const Size(0, 40),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  icon: const Icon(Icons.mode_comment_outlined, size: 20),
                  label: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Comment'), maxLines: 1, softWrap: false)),
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  onPressed: _shareBusy ? null : () => _sharePost(context, ref),
                  /* four actions share one row on a narrow phone: no side padding to speak of,
                     and a label that stays on one line instead of wrapping a letter at a time */
                  style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      minimumSize: const Size(0, 40),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  icon: const Icon(Icons.share_outlined, size: 20),
                  label: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Share'), maxLines: 1, softWrap: false)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /* Optimistic and latest-choice-wins. The screen changes at once. One request is in flight at a time;
     taps made meanwhile only change the wanted state, which is sent when the current request ends
     (react switches the type, unreact removes: both set a state, so none of this toggles by accident).
     A definite failure restores the last confirmed state and offers Retry. A request with no answer
     within the timeout is "not confirmed": the choice stays on screen, is never resent by itself,
     and the user is told. */
  String? _wanted; // reaction the user wants now (null = none)
  bool _srvReacted = false;
  String? _srvReaction;
  int _srvCount = 0;

  /* A request that got no answer in time is still alive: it may land after anything we send next.
     So nothing else is sent until it settles; newer choices stay on screen and are sent right after. */
  /* The server's reaction state is UNKNOWN after a 5xx, malformed answer or exception: the choice stays on
     screen as unconfirmed, nothing is resent by itself, and the post is re-read. A read that answers late or
     after a newer choice never overwrites it. */
  bool _srvUnknown = false;
  String? _unknownTarget;
  int _readSeq = 0;
  bool _reading = false;
  Future<int?>? _late;
  String? _lateTarget;
  ({bool reacted, String? reaction, int count}) _lateBefore =
      (reacted: false, reaction: null, count: 0);

  int _countAfter(bool beforeReacted, int beforeCount, String? target) {
    if (!beforeReacted && target != null) return beforeCount + 1;
    if (beforeReacted && target == null)
      return beforeCount > 0 ? beforeCount - 1 : 0;
    return beforeCount;
  }

  Future<void> _react(String reaction) async {
    final nowSame = _reacted && _reaction == reaction;
    setState(() {
      if (nowSame) {
        _wanted = null;
        _reacted = false;
        _reaction = null;
        _count = _count > 0 ? _count - 1 : 0;
      } else {
        _wanted = reaction;
        if (!_reacted) _count += 1;
        _reacted = true;
        _reaction = reaction;
      }
    });
    if (_late != null || _srvUnknown) {
      _toast(tr('Reaction not confirmed yet'),
          retry: _srvUnknown && !_reading ? _readBack : null,
          retryLabel: 'Check again');
      return;
    }
    await _flush(retryWith: reaction);
  }

  Future<void> _flush({String? retryWith}) async {
    if (_reactBusy || _late != null || _srvUnknown || !mounted) return;
    _reactBusy = true;
    var failed = false, unsure = false, unknown = false;
    String? unknownWant;
    while (mounted) {
      final want = _wanted;
      if (want == _srvReaction && (want != null) == _srvReacted) break;
      final before =
          (reacted: _srvReacted, reaction: _srvReaction, count: _srvCount);
      final req = PostCard.reactRequest(post['post_id'].toString(), want);
      try {
        final r = await req.timeout(PostCard.reactTimeout);
        if (r == 200) {
          _srvReacted = want != null;
          _srvReaction = want;
          _srvCount = _countAfter(before.reacted, before.count, want);
        } else if (r != null && const [400, 401, 403, 404].contains(r)) {
          failed = true;
          break;
        } else {
          unknown = true;
          unknownWant = want;
          break;
        }
      } on TimeoutException {
        unsure = true;
        _late = req;
        _lateTarget = want;
        _lateBefore = before;
        req.then<void>((r) => _lateDone(r), onError: (_) => _lateDone(null));
        break;
      } catch (_) {
        unknown = true;
        unknownWant = want;
        break;
      }
    }
    _reactBusy = false;
    if (!mounted) return;
    if (unknown) {
      _markUnknown(unknownWant);
      return;
    }
    if (failed) {
      setState(() {
        _reacted = _srvReacted;
        _reaction = _srvReaction;
        _count = _srvCount;
        _wanted = _srvReaction;
      });
      _toast(tr('Could not save your reaction'),
          retry: retryWith == null ? null : () => _react(retryWith));
    } else if (unsure) {
      _toast(tr('Reaction not confirmed yet'));
    }
  }

  /// The answer proved nothing about what the server holds: say so, never resend, and re-read the post.
  void _markUnknown(String? target) {
    if (!mounted) return;
    setState(() {
      _srvUnknown = true;
      _unknownTarget = target;
    });
    _toast(tr('Reaction not confirmed. Checking the post.'));
    _readBack();
  }

  Future<void> _readBack() async {
    if (_reading) return;
    _reading = true;
    final seq = ++_readSeq;
    Map<String, dynamic>? p;
    try {
      p = await PostCard.readRequest(post['post_id'].toString())
          .timeout(PostCard.reactTimeout);
    } catch (_) {
      p = null;
    }
    _reading = false;
    /* stale: a newer read started, or the card is gone */
    if (!mounted || seq != _readSeq || !_srvUnknown) return;
    if (p == null) {
      setState(() {});
      _toast(tr('Reaction not confirmed. Could not check the post.'),
          retry: _readBack, retryLabel: 'Check again');
      return;
    }
    final truthReacted = p['i_react'] == true;
    final truthReaction =
        truthReacted ? (p['i_reaction']?.toString() ?? 'like') : null;
    final truthCount = int.tryParse('${p['reactions_total_count'] ?? 0}') ?? 0;
    final target = _unknownTarget;
    final noNewerChoice = _wanted == target;
    setState(() {
      _srvReacted = truthReacted;
      _srvReaction = truthReaction;
      _srvCount = truthCount;
      _srvUnknown = false;
      _unknownTarget = null;
      if (noNewerChoice) {
        /* no newer choice: show what the server really holds */
        _reacted = truthReacted;
        _reaction = truthReaction;
        _count = truthCount;
        _wanted = truthReaction;
      } else {
        /* a newer choice was made while unsure: keep it on screen, it is sent next */
        _reacted = _wanted != null;
        _reaction = _wanted;
        _count = _countAfter(truthReacted, truthCount, _wanted);
      }
    });
    if (noNewerChoice) {
      final saved =
          (target == truthReaction) && ((target != null) == truthReacted);
      /* no resend action: the earlier write may still land, the user can pick again on purpose */
      _toast(saved
          ? tr('Reaction saved')
          : tr(
              'Your reaction is not currently shown on the post. It may still be saved.'));
    } else {
      await _flush();
    }
  }

  /// The timed-out request finally answered: now we know what the server holds.
  void _lateDone(int? status) {
    final target = _lateTarget, before = _lateBefore;
    _late = null;
    _lateTarget = null;
    if (!mounted) return;
    if (status == 200) {
      _srvReacted = target != null;
      _srvReaction = target;
      _srvCount = _countAfter(before.reacted, before.count, target);
    } else if (status == null || !const [400, 401, 403, 404].contains(status)) {
      _markUnknown(target);
      return;
    } else {
      _srvReacted = before.reacted;
      _srvReaction = before.reaction;
      _srvCount = before.count;
      if (_wanted == target) {
        setState(() {
          _reacted = _srvReacted;
          _reaction = _srvReaction;
          _count = _srvCount;
          _wanted = _srvReaction;
        });
        _toast(tr('Could not save your reaction'));
      }
    }
    _flush();
  }

  final ReactionStripController _strip = ReactionStripController();
  final ValueNotifier<int> _viewerTick = ValueNotifier<int>(0);
  bool _viewerCaptionOpen = false;

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _viewerTick.value++;
  }

  /// The post bar of the full screen photo viewer: same data and the same actions as the card.
  void _reportPost(BuildContext context, Map post) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (_, controller) =>
            ReportContentModal(id: '${post['post_id']}', handle: 'post'),
      ),
    );
  }

  Widget _viewerFooter(BuildContext ctx) {
    final visuals = _reacted
        ? _reactionVisuals(_reaction)
        : (Icons.sentiment_satisfied_alt_outlined, tr('React'), Colors.white);
    final caption = decodeHtml((post['text_plain'] ?? '').toString());
    /* Flexible: the four controls share the bar with the reaction face, and on a narrow screen the
       row used to overflow instead of giving the labels room to shrink (seen on a 304dp surface). */
    Widget action(IconData icon, String label, VoidCallback? onTap,
            {Color color = Colors.white, Widget? lead}) =>
        TextButton.icon(
          onPressed: onTap,
          style: TextButton.styleFrom(
              foregroundColor: color,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              minimumSize: const Size(0, 44),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap),
          icon: lead ?? Icon(icon, size: 22),
          label: Text(label,
              maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false),
        );
    return SafeArea(
      top: false,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(post['post_author_name']?.toString() ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 16)),
        ),
        if (caption.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
            child: GestureDetector(
              key: const Key('viewer_caption'),
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _viewerCaptionOpen = !_viewerCaptionOpen),
              child: Text(
                  _viewerCaptionOpen
                      ? caption
                      : '$caption${caption.length > 60 ? ' … ${tr('more')}' : ''}',
                  key: const Key('viewer_caption_text'),
                  maxLines: _viewerCaptionOpen ? null : 2,
                  overflow: _viewerCaptionOpen ? null : TextOverflow.ellipsis,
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
              onTap: () => showReactorsSheet(ctx, post),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final r in postReactionTypes(post, _reaction))
                    Padding(
                        padding: const EdgeInsetsDirectional.only(end: 2),
                        child: reactionFace(r, 18,
                            verified: anyVerifiedReaction(post, r),
                            fallback: Icon(_reactionVisuals(r).$1,
                                size: 16, color: _reactionVisuals(r).$3))),
                  const SizedBox(width: 4),
                  Text('$_count',
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 13)),
                ]),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(children: [
            Flexible(
                child: Builder(builder: (bctx) {
              Rect anchor() {
                final box = bctx.findRenderObject() as RenderBox;
                return box.localToGlobal(Offset.zero) & box.size;
              }

              return GestureDetector(
                key: const Key('viewer_react_button'),
                onLongPressStart: (_) => _openStrip(bctx, anchor()),
                onLongPressMoveUpdate: (d) => _strip.moveTo(d.globalPosition),
                onLongPressEnd: (d) => _strip.release(d.globalPosition),
                child: action(
                    visuals.$1, reactionActionLabel(_reaction),
                    () => _reactFromButton(bctx, _reaction ?? 'like'),
                    color: _reacted ? visuals.$3 : Colors.white,
                    /* the button carries the site's own word and the site's own picture, before and
                       after: «أحبته» with the purple heart, then the member's own reaction */
                    lead: _reaction == null
                        ? Icon(visuals.$1, size: 22, color: Colors.white)
                        : reactionFace(_reaction!, 24,
                            verified: _iAmVerified,
                            play: _reaction == 'like',
                            fallback: Icon(visuals.$1, size: 22))),
              );
                })),
            /* The site's own rule: the review control is not drawn on your own post at all, and a
               node whose reviews are off does not offer it either. The API's own answer is honoured
               when the payload carries it, so the refusal sheet is a backstop and not a route. */
            if (!isTrue(post['manage_post']) &&
                (post['can_review'] == null || isTrue(post['can_review'])))
              Flexible(
                  child: action(Icons.rate_review_outlined, tr('Rate'),
                      () => _openReview(context))),
            Flexible(
                child: action(Icons.mode_comment_outlined,
                    '${post['comments'] ?? 0}', () => _showComments(ctx, ref))),
            Flexible(
                child: action(Icons.share_outlined, '${post['shares'] ?? 0}',
                    _shareBusy ? null : () => _sharePost(ctx, ref))),
          ]),
        ),
      ]),
    );
  }

  @override
  void dispose() {
    _viewerTick.dispose();
    _strip.dismiss();
    super.dispose();
  }

  /// The site's reaction order and pictures when its settings are loaded, else the built in set.
  void _openStrip(BuildContext context, Rect anchor) {
    var types = siteReactionTypes;
    Map? enabled;
    try {
      final sys = ref.read(systemProvider);
      if (sys['reactions_enabled'] is Map)
        enabled = sys['reactions_enabled'] as Map;
    } catch (_) {}
    if (enabled != null && enabled.isNotEmpty) {
      final keys = [for (final k in enabled.keys) k.toString()];
      if (keys.every((k) => const [
            'like',
            'love',
            'haha',
            'yay',
            'wow',
            'sad',
            'angry'
          ].contains(k))) types = keys;
    }
    _strip.show(
      context,
      anchor: anchor,
      types: types,
      selected: _reacted ? _reaction : null,
      look: (t) {
        final v = _reactionVisuals(t);
        return (icon: v.$1, color: v.$3, label: v.$2);
      },
      /* every type gets the site's own picture: the uploaded file when the site has one, else its
         theme SVG - the picker must look like the website's, not like a set the app chose */
      imageUrl: (t) => siteReactionUrl(t, enabled),
      onPick: _react,
    );
  }

  bool _manageBusy = false;

  /// The site's answer after a paid post is bought: `paid_text`, `paid_image`, `is_paid_locked`.
  /// Kept here so the card shows the content the site just handed back, without refetching.
  Map? _paid;

  /// The site marks a post whose content sits behind a payment. Until it is bought the card draws
  /// a lock instead of the text, and the buy button exists only while the purchase route is live.
  bool get _paidLocked => post['is_paid_locked'] == true && _paid == null;

  Future<void> _unlockPost() async {
    if (_manageBusy || !purchasesLive) return;
    final id = '${post['post_id'] ?? ''}'.trim();
    if (id.isEmpty) return;
    final result = await runWalletPurchase(
      context,
      ask: PurchaseAsk(
        itemName: tr('this post'),
        itemLabel: 'Paid content',
        priceFormatted: '${post['price_formatted'] ?? post['price'] ?? ''}',
      ),
      send: (pin, eventId) => postPurchaseRequest(postPurchaseBody(postId: id, pin: pin, eventId: eventId)),
    );
    if (!mounted) return;
    if (result.ok) {
      setState(() => _paid = result.data);
      return;
    }
    if (!result.cancelled) {
      showSnack(context, purchaseRefusalText(result.outcome));
    }
  }

  /// Username of a user-authored post (pages and groups have no profile screen yet).
  String? _authorUsername() {
    if ((post['user_type'] ?? 'user').toString() != 'user') return null;
    if (isTrue(post['is_anonymous'])) return null;
    final name = post['user_name']?.toString();
    if (name != null && name.isNotEmpty) return name;
    final url = post['post_author_url']?.toString() ?? '';
    final seg =
        Uri.tryParse(url)?.pathSegments.where((e) => e.isNotEmpty).toList() ??
            const [];
    return seg.isEmpty ? null : seg.last;
  }

  /// The product this post sells, when it sells one. Null for every other post, and the edit
  /// entry stays out of the menu then.
  Map? get _product {
    final p = post['product'];
    if (p is! Map) return null;
    final id = '${p['product_id'] ?? p['id'] ?? ''}'.trim();
    return id.isEmpty ? null : p;
  }

  /// The article's own object on the row, when this post is a blog article. It is what the edit
  /// form prefills from, the same way a product's object is.
  /// The site marks an article with `post_type: "article"` and carries its own `blog` object on
  /// the post; both have to be there before this menu offers to edit one.
  Map? get _article {
    if ('${post['post_type'] ?? ''}'.trim() != 'article') return null;
    final a = post['blog'];
    if (a is! Map) return null;
    return '${post['post_id'] ?? ''}'.trim().isEmpty ? null : a;
  }

  /// feed/blog/edit takes the id plus what changed; the site keeps every field left out.
  Future<void> _editArticle(BuildContext context) async {
    if (_manageBusy) return;
    final article = _article;
    if (article == null) return;
    setState(() => _manageBusy = true);
    List<Map> cats = const [];
    try {
      cats = await PostCard.articleCategoriesReader();
    } catch (_) {
      cats = const [];
    }
    if (!mounted) return;
    setState(() => _manageBusy = false);
    final id = '${post['post_id']}';
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => BlogWriteScreen(
            categories: cats,
            existing: Map<String, dynamic>.from(article)..putIfAbsent('post_id', () => id),
            postId: id)));
    if (saved == true && context.mounted) showSnack(context, tr('Article updated'));
  }

  /// The site's product edit takes the text fields only; the form is the same one that publishes,
  /// opened on this product's own values.
  Future<void> _editProduct(BuildContext context) async {
    if (_manageBusy) return;
    final product = _product;
    if (product == null) return;
    setState(() => _manageBusy = true);
    List<Map> cats = const [];
    try {
      cats = await PostCard.productCategoriesReader();
    } catch (_) {
      cats = const [];
    }
    if (!mounted) return;
    setState(() => _manageBusy = false);
    if (cats.isEmpty) {
      showSnack(context, tr('Could not load. Try again later.'));
      return;
    }
    final id = '${product['product_id'] ?? product['id']}';
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => ProductWriteScreen(categories: cats, existing: product, postId: id)));
    if (saved == true && context.mounted) showSnack(context, tr('Product updated'));
  }

  Future<void> _editPost(BuildContext context, WidgetRef ref) async {
    if (_manageBusy) return;
    final controller =
        TextEditingController(text: (post['text_plain'] ?? '').toString());
    final edited = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Edit post')),
        content: TextField(
            controller: controller, autofocus: true, minLines: 3, maxLines: 8),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: Text(tr('Save'))),
        ],
      ),
    );
    if (edited == null || edited == (post['text_plain'] ?? '').toString())
      return;
    setState(() => _manageBusy = true);
    var ok = false;
    try {
      final response = await sendAPIRequest('feed/post/edit',
          method: 'POST',
          body: {'id': post['post_id'].toString(), 'message': edited});
      ok = response['statusCode'] == 200;
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() => _manageBusy = false);
    if (ok) {
      ref
          .read(feedProvider.notifier)
          .updatePostText(post['post_id'].toString(), edited);
      ref.invalidate(profileProvider);
      _toast(tr('Post updated'));
    } else {
      _toast(tr('Could not update the post'),
          retry: () => _editPost(context, ref));
    }
  }

  Future<void> _deletePost(BuildContext context, WidgetRef ref) async {
    if (_manageBusy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Delete post')),
        content: Text(tr('Delete this post? This cannot be undone.')),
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
    if (confirmed != true) return;
    setState(() => _manageBusy = true);
    var ok = false;
    try {
      /* feed/blog/delete for an article, feed/post/delete for anything else. The site refused a
         page-owned article here for a while (400 «This post type is not supported here») and that
         is fixed: an article published as page 13 deletes through this route again. */
      final response = await sendAPIRequest(_article != null ? 'feed/blog/delete' : 'feed/post/delete',
          method: 'POST', body: {'id': post['post_id'].toString()});
      ok = response['statusCode'] == 200;
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() => _manageBusy = false);
    if (ok) {
      ref.read(feedProvider.notifier).removePost(post['post_id'].toString());
      ref.invalidate(profileProvider);
    } else {
      _toast(tr('Could not delete the post'),
          retry: () => _deletePost(context, ref));
    }
  }

  Future<void> _sharePost(BuildContext context, WidgetRef ref) async {
    if (_shareBusy) return;
    setState(() => _shareBusy = true);
    final outcome = await sharePostFlow(context, post['post_id'].toString());
    if (!mounted) return;
    setState(() => _shareBusy = false);
    if (outcome == 'ok' || outcome == 'unknown') {
      ref.invalidate(feedProvider);
    }
  }

  /// The review sheet asks the site first: it shows the form only when the site says
  /// can_review and the viewer is not the author, and shows the site's own sentence otherwise.
  /// The sheet sits above the floating dock, not on top of it: the dock's own height is kept
  /// as a transparent gap, the same height every tab reserves for it, and the gap closes while
  /// the keyboard is up because the dock hides then.
  Future<void> _openReview(BuildContext context) async {
    final id = '${post['post_id'] ?? ''}';
    if (id.isEmpty) return;
    final theme = Theme.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final keyboard = MediaQuery.viewInsetsOf(sheetContext).bottom > 0;
        return Padding(
          padding: EdgeInsets.only(bottom: keyboard ? 0 : kDockBarHeight),
          child: Material(
            key: const Key('review_sheet_surface'),
            color: theme.bottomSheetTheme.backgroundColor ?? theme.cardColor,
            clipBehavior: Clip.antiAlias,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            child: ReviewSheet(nodeId: id, nodeTitle: '${post['text_plain'] ?? ''}'),
          ),
        );
      },
    );
  }

  void _showComments(BuildContext context, WidgetRef ref) {
    showCommentsSheet(context, post['post_id'].toString(),
        totalComments: int.tryParse('${post['comments'] ?? ''}'),
        onPosted: () => ref.invalidate(feedProvider));
  }
}

/// FB-style photo layout: 1 full, 2 side-by-side, 3+ grid with overflow badge.

/// The reaction types to draw in a post's count row: the top three present in the post's own
/// per-type counts, plus the viewer's reaction while the optimistic count has not been reloaded.
/// With no breakdown at all but a positive total it falls back to a single like badge.
List<String> postReactionTypes(Map post, String? mine) {
  const order = ['like', 'love', 'haha', 'yay', 'wow', 'sad', 'angry'];
  final counts = <String, int>{};
  final map = post['reactions'];
  for (final t in order) {
    final v = (map is Map ? map[t] : null) ?? post['reaction_${t}_count'];
    final n = int.tryParse('${v ?? 0}') ?? 0;
    if (n > 0) counts[t] = n;
  }
  if (mine != null && order.contains(mine) && !counts.containsKey(mine))
    counts[mine] = 1;
  final types = counts.keys.toList()
    ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  if (types.isEmpty &&
      (int.tryParse('${post['reactions_total_count'] ?? 0}') ?? 0) > 0)
    return ['like'];
  return types.take(3).toList();
}

/// Reaction icon/label/color matching the website's reaction set.
/// Icon, label and colour of a reaction type (shared with the reels screen).
(IconData, String, Color) reactionVisuals(String? reaction) =>
    _reactionVisuals(reaction);

(IconData, String, Color) _reactionVisuals(String? reaction) {
  switch (reaction) {
    case 'love':
      return (Icons.favorite, reactionLabel('love'), const Color(0xFFF3425F));
    case 'haha':
      return (Icons.emoji_emotions, reactionLabel('haha'), const Color(0xFFF7B125));
    case 'yay':
      return (
        Icons.sentiment_very_satisfied,
        reactionLabel('yay'),
        const Color(0xFFF7B125)
      );
    case 'wow':
      return (
        Icons.sentiment_very_satisfied_outlined,
        reactionLabel('wow'),
        const Color(0xFFF7B125)
      );
    case 'sad':
      return (Icons.sentiment_dissatisfied, reactionLabel('sad'), const Color(0xFFF7B125));
    case 'angry':
      return (Icons.mood_bad, reactionLabel('angry'), const Color(0xFFE9710F));
    case 'like':
      return (Icons.thumb_up, reactionLabel('like'), const Color(0xFF1877F2));
    default:
      return (Icons.thumb_up_outlined, tr('Like'), const Color(0xFF1877F2));
  }
}
