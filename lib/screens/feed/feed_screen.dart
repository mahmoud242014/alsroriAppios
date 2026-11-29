import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../main/main_screen.dart' show dockSelect, DockItem;
import '../../widgets/photo_grid.dart';
import '../../widgets/reaction_strip.dart';
import '../../widgets/ad_card.dart';
import '../../utilities/feed_slots.dart';
import 'package:easy_localization/easy_localization.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/tab_navigator.dart';
import '../../widgets/story_cards.dart';

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timeago_flutter/timeago_flutter.dart' as timeago;

// Import App Files
import '../../providers/feed_provider.dart';
import '../../providers/system_provider.dart';
import '../../utilities/functions.dart';
import 'story_composer_screen.dart';
import 'post_composer_screen.dart';
import 'profile_screen.dart';
import '../../widgets/post_engagement.dart';
import 'reels_screen.dart';
import 'videos_screen.dart';
import '../../providers/user_provider.dart';
import '../../routes/router.gr.dart';

@RoutePage()
class FeedScreen extends StatelessWidget {
  static const routeName = 'feed';

  const FeedScreen({super.key});

  @override
  Widget build(BuildContext context) => TabNavigator(
      navigatorKey: homeNavigatorKey, root: (_) => const FeedHome());
}

/// The feed itself, hosted inside the home tab's own navigator.
class FeedHome extends ConsumerStatefulWidget {
  const FeedHome({super.key});

  @override
  ConsumerState<FeedHome> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedHome> {
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(() {
      if (_scrollController.position.pixels >=
          _scrollController.position.maxScrollExtent - 400) {
        ref.read(feedProvider.notifier).loadMore();
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final feed = ref.watch(feedProvider);
    final ads = ref.watch(feedAdsProvider);
    final user = ref.watch(userProvider);
    final showAds = ads.isNotEmpty && !isAdsFreeUser(user);
    final slots = feedSlotCount(feed.posts.length, showAds);
    return Scaffold(
      appBar: buildFeedAppBar(context, user),
      body: RefreshIndicator(
        onRefresh: () async {
          await ref.read(feedProvider.notifier).refresh();
          // ignore: unused_result
          ref.refresh(storiesProvider);
        },
        child: ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.only(bottom: 96),
          /* clear the floating dock */
          itemCount: slots + 2,
          itemBuilder: (context, index) {
            if (index == 0)
              return const Column(children: [PostComposerBar(), StoryTray()]);
            final total = slots;
            final slot = index <= total ? feedSlotAt(index - 1, showAds) : null;
            if (slot != null && slot.isAd)
              return AdCard(ad: ads[slot.index % ads.length]);
            if (index == total + 1) {
              if (feed.isLoadingMore) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (feed.posts.isEmpty && feed.error != null) {
                return Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(child: Text(feed.error.toString())),
                );
              }
              return const SizedBox.shrink();
            }
            return PostCard(post: feed.posts[slot!.index]);
          },
        ),
      ),
    );
  }
}

/// The iPhone-style feed header: menu, wordmark, then create / search / messages.
PreferredSizeWidget buildFeedAppBar(
    BuildContext context, Map<String, dynamic> user) {
  return AppBar(
    leading: IconButton(
      key: const Key('header_menu'),
      tooltip: tr('Menu'),
      icon: const Icon(Icons.menu),
      onPressed: () => dockSelect(DockItem.account),
    ),
    title: const BrandLogo(height: 30),
    centerTitle: false,
    actions: [
      _HeaderButton(
        key: const Key('header_add'),
        tooltip: tr('Create'),
        icon: Icons.add,
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => const PostComposerScreen(),
            fullscreenDialog: true)),
      ),
      _HeaderButton(
        key: const Key('header_search'),
        tooltip: tr('Search'),
        icon: Icons.search,
        onTap: () => AutoTabsRouter.of(context).setActiveIndex(3),
      ),
      _HeaderButton(
        key: const Key('header_messages'),
        tooltip: tr('Messages'),
        icon: Icons.chat_bubble_outline,
        count: int.tryParse(
                (user['user_live_messages_counter'] ?? '0').toString()) ??
            0,
        onTap: () => dockSelect(DockItem.chats),
      ),
      const SizedBox(width: 8),
    ],
  );
}

/// Round icon button of the feed header, with an optional real unread count.
class _HeaderButton extends StatelessWidget {
  const _HeaderButton(
      {super.key,
      required this.icon,
      required this.tooltip,
      required this.onTap,
      this.count = 0});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final int count;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 8),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Badge(
            isLabelVisible: count > 0,
            label: Text(count > 99 ? '99+' : '$count'),
            child: CircleAvatar(
              radius: 19,
              backgroundColor:
                  dark ? const Color(0xFF3A3B3C) : const Color(0xFFE4E6EB),
              child: Icon(icon,
                  size: 22, color: dark ? Colors.white : Colors.black87),
            ),
          ),
        ),
      ),
    );
  }
}

/// "What's on your mind?" bar at the top of the feed.
class PostComposerBar extends ConsumerWidget {
  const PostComposerBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProvider);
    final picture = (user['user_picture'] ?? '').toString();
    Future<void> open([String? action]) async {
      final result = await Navigator.of(context).push<String>(
        MaterialPageRoute(
            builder: (_) => PostComposerScreen(initialAction: action),
            fullscreenDialog: true),
      );
      if (result != null && context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(result == 'pending'
                ? tr('Your post is waiting for approval')
                : tr('Post published')),
          ));
      }
    }

    final dark = Theme.of(context).brightness == Brightness.dark;
    final pill = dark ? Colors.white12 : const Color(0xFFF0F2F5);
    Widget quick(String key, IconData icon, Color color, String label) =>
        Expanded(
          child: InkWell(
            key: Key('composer_quick_$key'),
            onTap: () => open(key),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child:
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, color: color, size: 22),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              ]),
            ),
          ),
        );
    return Container(
      key: const Key('composer_card'),
      color: Theme.of(context).colorScheme.surface,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Row(
              children: [
                CircleAvatar(
                    radius: 20,
                    backgroundImage: picture.isEmpty
                        ? null
                        : CachedNetworkImageProvider(picture)),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: open,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 11),
                      decoration: BoxDecoration(
                          color: pill, borderRadius: BorderRadius.circular(24)),
                      child: Text(tr("What's on your mind?"),
                          style: TextStyle(
                              color:
                                  dark ? Colors.white60 : Colors.grey.shade700,
                              fontSize: 15)),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Row(children: [
            quick('photo', Icons.photo_library, const Color(0xFF45BD62),
                tr('Photo')),
            quick(
                'video', Icons.videocam, const Color(0xFFF3425F), tr('Video')),
            quick('poll', Icons.poll, const Color(0xFF1877F2), tr('Poll')),
          ]),
        ],
      ),
    );
  }
}

/// Horizontal stories row, own story first.
class StoryTray extends ConsumerWidget {
  const StoryTray({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stories = ref.watch(storiesProvider);
    return stories.when(
      loading: () => const SizedBox(height: StoryCardsRow.cardHeight + 16),
      error: (_, __) => const SizedBox.shrink(),
      data: (groups) {
        return StoryCardsRow(
          groups: groups,
          userPicture:
              (ref.watch(userProvider)['user_picture'] ?? '').toString(),
          onCreate: () => Navigator.of(context).push(
            MaterialPageRoute(
                builder: (_) => const StoryComposerScreen(),
                fullscreenDialog: true),
          ),
          onOpen: (i) => context.router
              .push(StoryViewerRoute(initialGroup: i, groups: groups)),
        );
      },
    );
  }
}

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
  if (mine != null && order.contains(mine) && !counts.containsKey(mine)) counts[mine] = 1;
  final types = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  if (types.isEmpty && (int.tryParse('${post['reactions_total_count'] ?? 0}') ?? 0) > 0) return ['like'];
  return types.take(3).toList();
}

/// Reaction icon/label/color matching the website's reaction set.
(IconData, String, Color) _reactionVisuals(String? reaction) {
  switch (reaction) {
    case 'love':
      return (Icons.favorite, tr('Love'), const Color(0xFFF3425F));
    case 'haha':
      return (Icons.emoji_emotions, tr('Haha'), const Color(0xFFF7B125));
    case 'yay':
      return (
        Icons.sentiment_very_satisfied,
        tr('Yay'),
        const Color(0xFFF7B125)
      );
    case 'wow':
      return (
        Icons.sentiment_very_satisfied_outlined,
        tr('Wow'),
        const Color(0xFFF7B125)
      );
    case 'sad':
      return (Icons.sentiment_dissatisfied, tr('Sad'), const Color(0xFFF7B125));
    case 'angry':
      return (Icons.mood_bad, tr('Angry'), const Color(0xFFE9710F));
    case 'like':
      return (Icons.thumb_up, tr('Like'), const Color(0xFF1877F2));
    default:
      return (Icons.thumb_up_outlined, tr('Like'), const Color(0xFF1877F2));
  }
}

/// One newsfeed post: header, text, photos, counts, actions.
class PostCard extends ConsumerStatefulWidget {
  final dynamic post;
  final PhotoBuilder? photoBuilder; // tests render with offline images
  final ImageProvider Function(String url)? galleryProvider; // same, for the full screen viewer

  const PostCard({super.key, required this.post, this.photoBuilder, this.galleryProvider});

  /// Sends the wanted reaction (null removes it) and returns the HTTP status. Tests replace it.
  static Future<int?> Function(String postId, String? reaction) reactRequest = (id, r) async {
    final response = r == null
        ? await sendAPIRequest('feed/post/unreact', method: 'POST', body: {'id': id})
        : await sendAPIRequest('feed/post/react', method: 'POST', body: {'id': id, 'reaction': r});
    return response['statusCode'] as int?;
  };
  static Duration reactTimeout = const Duration(seconds: 20);

  @override
  ConsumerState<PostCard> createState() => _PostCardState();
}

class _PostCardState extends ConsumerState<PostCard> {
  dynamic get post => widget.post;

  /* optimistic reaction state, re-synced whenever the server post changes */
  bool _reacted = false;
  String? _reaction;
  int _count = 0;
  bool _reactBusy = false;
  bool _burst = false;

  /* Double tap on a photo adds a Like like Facebook. It never removes a reaction the viewer already has
     (a stray double tap must not undo it); the heart only confirms. */
  void _doubleTapReact() {
    if (!_reacted) _react('like');
    setState(() => _burst = true);
    Future.delayed(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _burst = false);
    });
  }
  bool _shareBusy = false;

  @override
  void initState() {
    super.initState();
    _syncFromPost();
  }

  @override
  void didUpdateWidget(covariant PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_reactBusy && _late == null) _syncFromPost();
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

  void _toast(String message, {VoidCallback? retry}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(message),
      action: retry == null
          ? null
          : SnackBarAction(label: tr('Retry'), onPressed: retry),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final photos = (post['photos'] as List?) ?? const [];
    final text = decodeHtml((post['text_plain'] ?? '').toString());
    final timeRaw = post['time']?.toString() ?? '';
    DateTime? time;
    try {
      time = convertedTime(timeRaw); /* the site stores UTC */
    } catch (_) {}

    return Card(
      margin: const EdgeInsets.only(top: 8),
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            onTap: _authorUsername() == null
                ? null
                : () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) =>
                        ProfileScreen(username: _authorUsername()!))),
            leading: CircleAvatar(
              radius: 20,
              backgroundImage: CachedNetworkImageProvider(
                  post['post_author_picture']?.toString() ?? ''),
            ),
            title: Row(
              children: [
                Flexible(
                  child: Text(
                    post['post_author_name']?.toString() ?? '',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (post['post_author_verified']?.toString() == '1')
                  const Padding(
                    padding: EdgeInsets.only(left: 4),
                    child: Icon(Icons.verified,
                        size: 15, color: Color(0xFF1877F2)),
                  ),
              ],
            ),
            trailing: isTrue(post['manage_post'])
                ? PopupMenuButton<String>(
                    icon: const Icon(Icons.more_horiz),
                    onSelected: (v) => v == 'edit'
                        ? _editPost(context, ref)
                        : _deletePost(context, ref),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                          value: 'edit', child: Text(tr('Edit post'))),
                      PopupMenuItem(
                          value: 'delete', child: Text(tr('Delete post'))),
                    ],
                  )
                : null,
            subtitle: Row(
              children: [
                if (time != null)
                  Flexible(
                    child: Text(
                        timeago.format(time,
                            locale: Localizations.localeOf(context).languageCode),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12)),
                  ),
                const SizedBox(width: 4),
                Icon(
                  post['privacy'] == 'public'
                      ? Icons.public
                      : (post['privacy'] == 'friends'
                          ? Icons.group
                          : Icons.lock),
                  size: 12,
                  color: Colors.grey,
                ),
              ],
            ),
          ),
          if (text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Text(text,
                  style: (photos.isEmpty &&
                          text.length <= 85 &&
                          !text.contains('\n'))
                      ? const TextStyle(fontSize: 22, height: 1.3)
                      : const TextStyle(fontSize: 15.5, height: 1.35)),
            ),
          if (photos.isNotEmpty)
            Stack(alignment: Alignment.center, children: [
              PostPhotosGrid(photos: photos, photoBuilder: widget.photoBuilder, onDoubleTap: _doubleTapReact, galleryProvider: widget.galleryProvider, galleryFooter: _viewerFooter, galleryListenable: _viewerTick),
              IgnorePointer(
                child: AnimatedScale(
                  scale: _burst ? 1.0 : 0.4,
                  duration: const Duration(milliseconds: 220),
                  child: AnimatedOpacity(
                    opacity: _burst ? 1 : 0,
                    duration: const Duration(milliseconds: 220),
                    child: reactionFace(_reaction ?? 'like', 96, key: const Key('post_double_tap_burst')),
                  ),
                ),
              ),
            ]),
          if (postMedia(post) != null &&
              (post['post_type'] == 'reel' ||
                  post['post_type'] == 'video' ||
                  post['post_type'] == 'combo'))
            InkWell(
              key: ValueKey('post-video-${post['post_id']}'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => post['post_type'] == 'reel'
                      ? ReelsScreen(startPostId: post['post_id'].toString())
                      : WatchScreen(post: post))),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(fit: StackFit.expand, children: [
                  Container(color: Colors.black),
                  if ((postMedia(post)?['thumbnail'] ?? '')
                      .toString()
                      .isNotEmpty)
                    CachedNetworkImage(
                        imageUrl: postMedia(post)!['thumbnail'].toString(),
                        fit: BoxFit.cover),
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
                for (final r in postReactionTypes(post, _reaction))
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 2),
                    child: SizedBox(
                      key: Key('post_reaction_badge_$r'),
                      width: 18,
                      height: 18,
                      child: reactionFace(r, 18,
                          fallback: Container(
                              decoration: BoxDecoration(color: _reactionVisuals(r).$3, shape: BoxShape.circle),
                              child: Icon(_reactionVisuals(r).$1, size: 10, color: Colors.white))),
                    ),
                  ),
                const SizedBox(width: 4),
                Text('$_count',
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                      '${post['comments'] ?? 0} ${tr('comments')} · ${post['shares'] ?? 0} ${tr('shares')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontSize: 12, color: Colors.grey)),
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
                    : (Icons.sentiment_satisfied_alt_outlined, tr('React'), Colors.grey.shade600);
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
                    onPressed: () => _react(reaction ?? 'like'),
                    icon: reacted ? reactionFace(reaction ?? 'like', 22, fallback: Icon(visuals.$1, size: 20)) : Icon(visuals.$1, size: 20),
                    label: Text(visuals.$2),
                    style: TextButton.styleFrom(
                      foregroundColor:
                          reacted ? visuals.$3 : Colors.grey.shade600,
                    ),
                  ),
                );
              })),
              Expanded(
                child: TextButton.icon(
                  onPressed: () => _showComments(context, ref),
                  style: TextButton.styleFrom(
                      foregroundColor: Colors.grey.shade600),
                  icon: const Icon(Icons.mode_comment_outlined, size: 20),
                  label: Text(tr('Comment')),
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  onPressed: _shareBusy ? null : () => _sharePost(context, ref),
                  style: TextButton.styleFrom(
                      foregroundColor: Colors.grey.shade600),
                  icon: const Icon(Icons.share_outlined, size: 20),
                  label: Text(tr('Share')),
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
  Future<int?>? _late;
  String? _lateTarget;
  ({bool reacted, String? reaction, int count}) _lateBefore = (reacted: false, reaction: null, count: 0);

  int _countAfter(bool beforeReacted, int beforeCount, String? target) {
    if (!beforeReacted && target != null) return beforeCount + 1;
    if (beforeReacted && target == null) return beforeCount > 0 ? beforeCount - 1 : 0;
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
    if (_late != null) {
      _toast(tr('Reaction not confirmed yet'));
      return;
    }
    await _flush(retryWith: reaction);
  }

  Future<void> _flush({String? retryWith}) async {
    if (_reactBusy || _late != null || !mounted) return;
    _reactBusy = true;
    var failed = false, unsure = false;
    while (mounted) {
      final want = _wanted;
      if (want == _srvReaction && (want != null) == _srvReacted) break;
      final before = (reacted: _srvReacted, reaction: _srvReaction, count: _srvCount);
      final req = PostCard.reactRequest(post['post_id'].toString(), want);
      try {
        final r = await req.timeout(PostCard.reactTimeout);
        if (r == 200) {
          _srvReacted = want != null;
          _srvReaction = want;
          _srvCount = _countAfter(before.reacted, before.count, want);
        } else {
          failed = true;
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
        failed = true;
        break;
      }
    }
    _reactBusy = false;
    if (!mounted) return;
    if (failed) {
      setState(() {
        _reacted = _srvReacted;
        _reaction = _srvReaction;
        _count = _srvCount;
        _wanted = _srvReaction;
      });
      _toast(tr('Could not save your reaction'), retry: retryWith == null ? null : () => _react(retryWith));
    } else if (unsure) {
      _toast(tr('Reaction not confirmed yet'));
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

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _viewerTick.value++;
  }

  /// The post bar of the full screen photo viewer: same data and the same actions as the card.
  Widget _viewerFooter(BuildContext ctx) {
    final visuals = _reacted ? _reactionVisuals(_reaction) : (Icons.sentiment_satisfied_alt_outlined, tr('React'), Colors.white);
    final caption = decodeHtml((post['text_plain'] ?? '').toString());
    Widget action(IconData icon, String label, VoidCallback? onTap, {Color color = Colors.white, Widget? lead}) => TextButton.icon(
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
          child: Text(post['post_author_name']?.toString() ?? '',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 16)),
        ),
        if (caption.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
            child: Text(caption, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 14)),
          ),
        const Spacer(),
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
                child: action(visuals.$1, '$_count', () => _react(_reaction ?? 'like'), color: _reacted ? visuals.$3 : Colors.white, lead: _reacted ? reactionFace(_reaction ?? 'like', 24, fallback: Icon(visuals.$1, size: 22)) : null),
              );
            }),
            action(Icons.mode_comment_outlined, '${post['comments'] ?? 0}', () => _showComments(ctx, ref)),
            action(Icons.share_outlined, '${post['shares'] ?? 0}', _shareBusy ? null : () => _sharePost(ctx, ref)),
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
    var types = const ['like', 'love', 'haha', 'wow', 'sad', 'angry', 'yay'];
    Map? enabled;
    try {
      final sys = ref.read(systemProvider);
      if (sys['reactions_enabled'] is Map) enabled = sys['reactions_enabled'] as Map;
    } catch (_) {}
    if (enabled != null && enabled.isNotEmpty) {
      final keys = [for (final k in enabled.keys) k.toString()];
      if (keys.every((k) => const ['like', 'love', 'haha', 'yay', 'wow', 'sad', 'angry'].contains(k))) types = keys;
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
      imageUrl: (t) => enabled?[t] is Map ? '${enabled![t]['image_url'] ?? ''}' : '',
      onPick: _react,
    );
  }

  bool _manageBusy = false;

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
      final response = await sendAPIRequest('feed/post/delete',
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
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/widgets/reaction_art.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';

/// Readable renders (real Tajawal + Material icon fonts, real shadows, local sample photos).
/// Run: flutter test test/strip_viewer_render_test.dart --update-goldens   (then inspect the PNGs)
Future<void> _loadFonts() async {
  final root =
      '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts';
  Future<ByteData> bd(String f) async =>
      ByteData.sublistView(await File('$root/$f').readAsBytes());
  await (FontLoader('Roboto')
        ..addFont(bd('Roboto-Regular.ttf'))
        ..addFont(bd('Roboto-Medium.ttf'))
        ..addFont(bd('Roboto-Bold.ttf')))
      .load();
  await (FontLoader('MaterialIcons')..addFont(bd('MaterialIcons-Regular.otf')))
      .load();
  final f = FontLoader('Tajawal');
  for (final e in Directory('assets/fonts')
      .listSync(recursive: true)
      .whereType<File>()
      .where((e) => e.path.contains('Tajawal') && e.path.endsWith('.ttf'))) {
    f.addFont(Future.value(ByteData.sublistView(e.readAsBytesSync())));
  }
  await f.load();
}

Map<String, dynamic> post() => {
      'post_id': '9',
      'post_type': 'photos',
      'privacy': 'public',
      'time': DateTime.now()
          .toUtc()
          .subtract(const Duration(hours: 3))
          .toString()
          .split('.')
          .first,
      'text_plain': 'صورة من رحلة أمس إلى الإسكندرية',
      'post_author_name': 'سارة أحمد',
      'post_author_picture': '',
      'reactions_total_count': 12,
      'reaction_love_count': 7,
      'reaction_like_count': 5,
      'comments': '5',
      'shares': '2',
      'i_react': false,
      'photos': [
        {'source': 'photos/a.jpg'},
        {'source': 'photos/b.jpg'}
      ],
    };

final _p0 = MemoryImage(File('test/fixtures/photo0.jpg').readAsBytesSync());
final _p1 = MemoryImage(File('test/fixtures/photo1.jpg').readAsBytesSync());

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    await _loadFonts();
  });
  setUp(() {
    debugDisableShadows = false;
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.exceptionAsString().contains('statusCode') && !d.exceptionAsString().contains('HttpException')) prev?.call(d);
    };
    addTearDown(() => FlutterError.onError = prev);
    PostCard.reactRequest = (id, r) async => 200;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });
  tearDown(() => debugDisableShadows = true);

  testWidgets('render: strip open + viewer, Arabic 320 px, light and dark',
      (t) async {
    final prevErr = FlutterError.onError;
    FlutterError.onError = (d) {
      final m = d.exceptionAsString();
      if (!m.contains('statusCode') && !m.contains('HttpException')) prevErr?.call(d);
    };
    t.view.devicePixelRatio = 3;
    t.view.physicalSize = const Size(320 * 3.0, 700 * 3.0);
    addTearDown(t.view.reset);
    final dark = ValueNotifier(false);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(
        builder: (context) => ProviderScope(
          overrides: [
            systemProvider.overrideWith((ref) => {'system_uploads': 'u'})
          ],
          child: ValueListenableBuilder<bool>(
            valueListenable: dark,
            builder: (context, d, _) => MaterialApp(
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              debugShowCheckedModeBanner: false,
              theme: ThemeData(
                fontFamily: 'Tajawal',
                useMaterial3: true,
                brightness: d ? Brightness.dark : Brightness.light,
                scaffoldBackgroundColor:
                    d ? const Color(0xFF18191A) : const Color(0xFFF0F2F5),
              ),
              home: Scaffold(
                body: ListView(children: [
                  PostCard(
                    post: post(),
                    photoBuilder: (u) => Image(
                        image: u.contains('a.jpg') ? _p0 : _p1,
                        fit: BoxFit.cover,
                        gaplessPlayback: true),
                    galleryProvider: (u) => u.contains('a.jpg') ? _p0 : _p1,
                  ),
                ]),
import 'package:flutter/material.dart';
import 'reaction_art.dart';

/// What one reaction looks like in the strip.
typedef ReactionLook = ({IconData icon, Color color, String label});

/// Floating reaction strip: a rounded pill above the action row. Hold the button, slide over a
/// reaction (it grows) and release to choose it, or lift the finger and tap one. A tap anywhere else
/// closes it. Items are laid out in reading order for the current direction (RTL puts the first
/// reaction at the right), like the website.
class ReactionStripController {
  OverlayEntry? _entry;
  final ValueNotifier<int?> hover = ValueNotifier<int?>(null);
  Rect _pill = Rect.zero;
  List<String> _order = const [];
  late void Function(String) _onPick;

  static const double maxItemW = 46, padH = 8, pillH = 58;
  double itemW = maxItemW;

  bool get isOpen => _entry != null;

  /// [anchor] is the global rect of the button the strip floats above.
  void show(
    BuildContext context, {
    required Rect anchor,
    required List<String> types,
    required String? selected,
    required ReactionLook Function(String) look,
    String Function(String)? imageUrl,
    required void Function(String) onPick,
  }) {
    dismiss();
    final overlay = Overlay.of(context, rootOverlay: true);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    _order = rtl ? types.reversed.toList() : List.of(types);
    _onPick = onPick;
    final screen = MediaQuery.of(context).size;
    itemW =
        ((screen.width - 16 - padH * 2) / _order.length).clamp(30.0, maxItemW);
    final w = _order.length * itemW + padH * 2;
    var left = anchor.center.dx - w / 2;
    left = left.clamp(8.0, (screen.width - w - 8).clamp(8.0, double.infinity));
    final top = (anchor.top - pillH - 6)
        .clamp(MediaQuery.of(context).padding.top + 4, double.infinity);
    _pill = Rect.fromLTWH(left, top, w, pillH);
    hover.value = null;
    _entry = OverlayEntry(builder: (ctx) {
      return Stack(children: [
        Positioned.fill(
          child: GestureDetector(
              key: const Key('reaction_strip_barrier'),
              behavior: HitTestBehavior.translucent,
              onTap: dismiss,
              child: const SizedBox.expand()),
        ),
        Positioned(
          left: _pill.left,
          top: _pill.top,
          width: _pill.width,
          height: _pill.height,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Material(
              key: const Key('reaction_strip'),
              elevation: 8,
              color: Theme.of(ctx).brightness == Brightness.dark
                  ? const Color(0xFF2C2C2E)
                  : Colors.white,
              borderRadius: BorderRadius.circular(pillH / 2),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: padH),
                child: ValueListenableBuilder<int?>(
                  valueListenable: hover,
                  builder: (_, h, __) => Row(children: [
                    for (var i = 0; i < _order.length; i++)
                      _Item(
                        key: Key('reaction_item_${_order[i]}'),
                        type: _order[i],
                        look: look(_order[i]),
                        imageUrl: imageUrl?.call(_order[i]) ?? '',
                        hovered: h == i,
                        selected: selected == _order[i],
                        width: itemW,
                        onTap: () => _pick(_order[i]),
                      ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ]);
    });
    overlay.insert(_entry!);
  }

  int? _indexAt(Offset p) {
    if (_entry == null) return null;
    final band = _pill.inflate(24);
    if (!band.contains(p)) return null;
    final i = ((p.dx - _pill.left - padH) / itemW).floor();
    return i >= 0 && i < _order.length ? i : null;
  }

  /// Finger moved while holding the button.
  void moveTo(Offset global) => hover.value = _indexAt(global);

  /// Finger lifted after holding: choose what it is over, otherwise stay open for a tap.
  void release(Offset global) {
    final i = _indexAt(global);
    if (i != null) {
      _pick(_order[i]);
    } else {
      hover.value = null;
    }
  }

  void _pick(String type) {
    final cb = _onPick;
    dismiss();
    cb(type);
  }

  void dismiss() {
    _entry?.remove();
    _entry = null;
    hover.value = null;
  }
}

class _Item extends StatelessWidget {
  final String type, imageUrl;
  final ReactionLook look;
  final bool hovered, selected;
  final double width;
  final VoidCallback onTap;
  const _Item(
      {super.key,
      required this.type,
      required this.look,
      required this.imageUrl,
      required this.hovered,
      required this.selected,
      required this.width,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final face = imageUrl.isNotEmpty
        ? CachedNetworkImage(
            imageUrl: imageUrl,
            width: width - 10,
            height: width - 10,
            errorWidget: (_, __, ___) => _icon())
        : reactionFace(type, width - 10, fallback: _icon());
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: width,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          AnimatedScale(
              scale: hovered ? 1.35 : 1.0,
              duration: const Duration(milliseconds: 120),
              child: Semantics(label: look.label, button: true, child: face)),
          SizedBox(
              height: 6,
              child: selected
                  ? Icon(Icons.circle,
                      size: 5, color: Theme.of(context).colorScheme.primary)
                  : null),
        ]),
      ),
    );
  }

  Widget _icon() => Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(color: look.color, shape: BoxShape.circle),
        child: Icon(look.icon, size: 20, color: Colors.white),
      );
}

/// The site's own reaction picture for [type] (bundled copy of content/uploads/reactions), with a
/// colored icon if the file is missing.
Widget reactionFace(String type, double size, {Widget? fallback, Key? key}) {
  final bytes = reactionPngBytes(type);
  if (bytes == null) return fallback ?? SizedBox(key: key, width: size, height: size);
  return Image.memory(
    bytes,
    key: key,
    gaplessPlayback: true,
    width: size,
    height: size,
    errorBuilder: (_, __, ___) =>
        fallback ?? SizedBox(width: size, height: size),
  );
}
