import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../widgets/photo_grid.dart';
import '../../widgets/ad_card.dart';
import '../../utilities/feed_slots.dart';
import 'package:easy_localization/easy_localization.dart';
import '../../widgets/brand_logo.dart';

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timeago_flutter/timeago_flutter.dart' as timeago;

// Import App Files
import '../../providers/feed_provider.dart';
import '../../utilities/functions.dart';
import 'story_composer_screen.dart';
import 'post_composer_screen.dart';
import 'profile_screen.dart';
import '../../widgets/post_engagement.dart';
import 'friends_screen.dart';
import 'directory_screen.dart';
import 'explore_screen.dart';
import 'reels_screen.dart';
import 'videos_screen.dart';
import '../../providers/user_provider.dart';
import '../../routes/router.gr.dart';

@RoutePage()
class FeedScreen extends ConsumerStatefulWidget {
  static const routeName = 'feed';

  const FeedScreen({super.key});

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(() {
      if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 400) {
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
    final showAds = ads.isNotEmpty && user['user_ads_free']?.toString() != '1';
    final slots = feedSlotCount(feed.posts.length, showAds);
    return Scaffold(
      appBar: AppBar(
        title: const BrandLogo(height: 32),
        centerTitle: false,
        actions: [
          IconButton(
            tooltip: tr('Reels'),
            icon: const Icon(Icons.movie_filter_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReelsScreen())),
          ),
          IconButton(
            tooltip: tr('Videos'),
            icon: const Icon(Icons.video_library_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const VideosScreen())),
          ),
          IconButton(
            tooltip: tr('Discover'),
            icon: const Icon(Icons.explore_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DirectoryScreen())),
          ),
          IconButton(
            tooltip: tr('Explore'),
            icon: const Icon(Icons.grid_view_rounded),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ExploreScreen())),
          ),
          IconButton(
            tooltip: tr('Friends'),
            icon: const Icon(Icons.group_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FriendsScreen())),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await ref.read(feedProvider.notifier).refresh();
          // ignore: unused_result
          ref.refresh(storiesProvider);
        },
        child: ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.only(bottom: 96), /* clear the floating dock */
          itemCount: slots + 2,
          itemBuilder: (context, index) {
            if (index == 0) return const Column(children: [PostComposerBar(), StoryTray()]);
            final total = slots;
            final slot = index <= total ? feedSlotAt(index - 1, showAds) : null;
            if (slot != null && slot.isAd) return AdCard(ad: ads[slot.index % ads.length]);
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

/// "What's on your mind?" bar at the top of the feed.
class PostComposerBar extends ConsumerWidget {
  const PostComposerBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProvider);
    final picture = (user['user_picture'] ?? '').toString();
    Future<void> open([String? action]) async {
      final result = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => PostComposerScreen(initialAction: action), fullscreenDialog: true),
      );
      if (result != null && context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(result == 'pending' ? tr('Your post is waiting for approval') : tr('Post published')),
          ));
      }
    }

    final dark = Theme.of(context).brightness == Brightness.dark;
    final pill = dark ? Colors.white12 : const Color(0xFFF0F2F5);
    Widget quick(String key, IconData icon, Color color, String label) => Expanded(
          child: InkWell(
            key: Key('composer_quick_$key'),
            onTap: () => open(key),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, color: color, size: 22),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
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
                    radius: 20, backgroundImage: picture.isEmpty ? null : CachedNetworkImageProvider(picture)),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: open,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                      decoration: BoxDecoration(color: pill, borderRadius: BorderRadius.circular(24)),
                      child: Text(tr("What's on your mind?"),
                          style: TextStyle(color: dark ? Colors.white60 : Colors.grey.shade700, fontSize: 15)),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Row(children: [
            quick('photo', Icons.photo_library, const Color(0xFF45BD62), tr('Photo')),
            quick('video', Icons.videocam, const Color(0xFFF3425F), tr('Video')),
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
      loading: () => const SizedBox(height: 96),
      error: (_, __) => const SizedBox.shrink(),
      data: (groups) {
        if (groups.isEmpty) return const SizedBox.shrink();
        return SizedBox(
          height: 108,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            itemCount: groups.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return GestureDetector(
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const StoryComposerScreen(),
                        fullscreenDialog: true,
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: Column(
                      children: [
                        Container(
                          width: 65,
                          height: 65,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white12,
                            border: Border.all(width: 2, color: Colors.white24),
                          ),
                          child: const Icon(Icons.add, size: 30),
                        ),
                        const SizedBox(height: 4),
                        SizedBox(
                          width: 68,
                          child: Text(
                            tr('Create story'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final group = groups[index - 1];
              final seen = group['seen'] == true;
              return GestureDetector(
                onTap: () {
                  context.router.push(StoryViewerRoute(initialGroup: index - 1, groups: groups));
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(2.5),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            width: 2.5,
                            color: seen ? Colors.grey : const Color(0xFF1877F2),
                          ),
                        ),
                        child: CircleAvatar(
                          radius: 30,
                          backgroundImage: CachedNetworkImageProvider(group['photo'] ?? ''),
                        ),
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        width: 68,
                        child: Text(
                          group['is_me'] == true
                              ? tr('Your story')
                              : group['is_ad'] == true
                                  ? tr('Sponsored')
                                  : (group['name'] ?? ''),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}


/// Reaction icon/label/color matching the website's reaction set.
(IconData, String, Color) _reactionVisuals(String? reaction) {
  switch (reaction) {
    case 'love':
      return (Icons.favorite, tr('Love'), const Color(0xFFF3425F));
    case 'haha':
      return (Icons.emoji_emotions, tr('Haha'), const Color(0xFFF7B125));
    case 'yay':
      return (Icons.sentiment_very_satisfied, tr('Yay'), const Color(0xFFF7B125));
    case 'wow':
      return (Icons.sentiment_very_satisfied_outlined, tr('Wow'), const Color(0xFFF7B125));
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

  const PostCard({super.key, required this.post, this.photoBuilder});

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
  bool _shareBusy = false;

  @override
  void initState() {
    super.initState();
    _syncFromPost();
  }

  @override
  void didUpdateWidget(covariant PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_reactBusy) _syncFromPost();
  }

  void _syncFromPost() {
    _reacted = post['i_react'] == true;
    _reaction = _reacted ? (post['i_reaction']?.toString() ?? 'like') : null;
    _count = int.tryParse('${post['reactions_total_count'] ?? 0}') ?? 0;
  }

  void _toast(String message, {VoidCallback? retry}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(message),
      action: retry == null ? null : SnackBarAction(label: tr('Retry'), onPressed: retry),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final photos = (post['photos'] as List?) ?? const [];
    final text = decodeHtml((post['text_plain'] ?? '').toString());
    final timeRaw = post['time']?.toString() ?? '';
    DateTime? time;
    try {
      time = DateTime.parse(timeRaw);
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
                : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfileScreen(username: _authorUsername()!))),
            leading: CircleAvatar(
              radius: 20,
              backgroundImage: CachedNetworkImageProvider(post['post_author_picture']?.toString() ?? ''),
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
                    child: Icon(Icons.verified, size: 15, color: Color(0xFF1877F2)),
                  ),
              ],
            ),
            trailing: isTrue(post['manage_post'])
                ? PopupMenuButton<String>(
                    icon: const Icon(Icons.more_horiz),
                    onSelected: (v) => v == 'edit' ? _editPost(context, ref) : _deletePost(context, ref),
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'edit', child: Text(tr('Edit post'))),
                      PopupMenuItem(value: 'delete', child: Text(tr('Delete post'))),
                    ],
                  )
                : null,
            subtitle: Row(
              children: [
                if (time != null) Text(timeago.format(time, locale: Localizations.localeOf(context).languageCode), style: const TextStyle(fontSize: 12)),
                const SizedBox(width: 4),
                Icon(
                  post['privacy'] == 'public' ? Icons.public : (post['privacy'] == 'friends' ? Icons.group : Icons.lock),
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
                  style: (photos.isEmpty && text.length <= 85 && !text.contains('\n'))
                      ? const TextStyle(fontSize: 22, height: 1.3)
                      : const TextStyle(fontSize: 15.5, height: 1.35)),
            ),
          if (photos.isNotEmpty) PostPhotosGrid(photos: photos, photoBuilder: widget.photoBuilder),
          if (postMedia(post) != null && (post['post_type'] == 'reel' || post['post_type'] == 'video' || post['post_type'] == 'combo'))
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
                  if ((postMedia(post)?['thumbnail'] ?? '').toString().isNotEmpty)
                    CachedNetworkImage(imageUrl: postMedia(post)!['thumbnail'].toString(), fit: BoxFit.cover),
                  const Center(child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 56)),
                ]),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: const BoxDecoration(color: Color(0xFF1877F2), shape: BoxShape.circle),
                  child: const Icon(Icons.thumb_up, size: 10, color: Colors.white),
                ),
                const SizedBox(width: 6),
                Text('$_count', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                const Spacer(),
                Text('${post['comments'] ?? 0} ${tr('comments')} · ${post['shares'] ?? 0} ${tr('shares')}',
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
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
                final visuals = _reactionVisuals(reaction);
                return GestureDetector(
                  onLongPress: () => _showReactionPicker(context, ref),
                  child: TextButton.icon(
                    onPressed: () => _react(reaction ?? 'like'),
                    icon: Icon(visuals.$1, size: 20),
                    label: Text(visuals.$2),
                    style: TextButton.styleFrom(
                      foregroundColor: reacted ? visuals.$3 : Colors.grey.shade600,
                    ),
                  ),
                );
              })),
              Expanded(
                child: TextButton.icon(
                  onPressed: () => _showComments(context, ref),
                  style: TextButton.styleFrom(foregroundColor: Colors.grey.shade600),
                  icon: const Icon(Icons.mode_comment_outlined, size: 20),
                  label: Text(tr('Comment')),
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  onPressed: _shareBusy ? null : () => _sharePost(context, ref),
                  style: TextButton.styleFrom(foregroundColor: Colors.grey.shade600),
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

  /* optimistic: add (none -> r), change (r1 -> r2), remove (tap the current reaction).
     The server owns the toggle; on any failure we restore the snapshot and offer Retry. */
  Future<void> _react(String reaction) async {
    if (_reactBusy) return;
    final snapReacted = _reacted, snapReaction = _reaction, snapCount = _count;
    setState(() {
      _reactBusy = true;
      if (snapReacted && snapReaction == reaction) {
        _reacted = false;
        _reaction = null;
        _count = snapCount > 0 ? snapCount - 1 : 0;
      } else if (snapReacted) {
        _reaction = reaction;
      } else {
        _reacted = true;
        _reaction = reaction;
        _count = snapCount + 1;
      }
    });
    var ok = false;
    try {
      /* server react_post SWITCHES the reaction (never toggles off); removal is its own endpoint */
      final isRemove = snapReacted && snapReaction == reaction;
      final response = isRemove
          ? await sendAPIRequest('feed/post/unreact', method: 'POST', body: {'id': post['post_id'].toString()})
          : await sendAPIRequest('feed/post/react',
              method: 'POST', body: {'id': post['post_id'].toString(), 'reaction': reaction});
      ok = response['statusCode'] == 200;
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() {
      _reactBusy = false;
      if (!ok) {
        _reacted = snapReacted;
        _reaction = snapReaction;
        _count = snapCount;
      }
    });
    if (!ok) _toast(tr('Could not save your reaction'), retry: () => _react(reaction));
  }

  void _showReactionPicker(BuildContext context, WidgetRef ref) {
    const reactions = ['like', 'love', 'haha', 'yay', 'wow', 'sad', 'angry'];
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(40)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final r in reactions)
                IconButton(
                  icon: Icon(_reactionVisuals(r).$1, color: _reactionVisuals(r).$3),
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _react(r);
                  },
                ),
            ],
          ),
        ),
      ),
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
    final seg = Uri.tryParse(url)?.pathSegments.where((e) => e.isNotEmpty).toList() ?? const [];
    return seg.isEmpty ? null : seg.last;
  }

  Future<void> _editPost(BuildContext context, WidgetRef ref) async {
    if (_manageBusy) return;
    final controller = TextEditingController(text: (post['text_plain'] ?? '').toString());
    final edited = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Edit post')),
        content: TextField(controller: controller, autofocus: true, minLines: 3, maxLines: 8),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: Text(tr('Save'))),
        ],
      ),
    );
    if (edited == null || edited == (post['text_plain'] ?? '').toString()) return;
    setState(() => _manageBusy = true);
    var ok = false;
    try {
      final response = await sendAPIRequest('feed/post/edit',
          method: 'POST', body: {'id': post['post_id'].toString(), 'message': edited});
      ok = response['statusCode'] == 200;
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() => _manageBusy = false);
    if (ok) {
      ref.read(feedProvider.notifier).updatePostText(post['post_id'].toString(), edited);
      ref.invalidate(profileProvider);
      _toast(tr('Post updated'));
    } else {
      _toast(tr('Could not update the post'), retry: () => _editPost(context, ref));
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
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Delete'))),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _manageBusy = true);
    var ok = false;
    try {
      final response = await sendAPIRequest('feed/post/delete', method: 'POST', body: {'id': post['post_id'].toString()});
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
      _toast(tr('Could not delete the post'), retry: () => _deletePost(context, ref));
    }
  }

  Future<void> _sharePost(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Share')),
        content: Text(tr('Share this post to your timeline?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Share'))),
        ],
      ),
    );
    if (confirmed != true) return;
    if (_shareBusy) return;
    setState(() => _shareBusy = true);
    var ok = false;
    try {
      final response = await sendAPIRequest('feed/post/share',
          method: 'POST', body: {'id': post['post_id'].toString(), 'message': ''});
      ok = response['statusCode'] == 200;
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() => _shareBusy = false);
    if (ok) {
      _toast(tr('Post shared to your timeline'));
      ref.invalidate(feedProvider);
    } else {
      _toast(tr('Could not share the post'), retry: () => _sharePost(context, ref));
    }
  }

  void _showComments(BuildContext context, WidgetRef ref) {
    showCommentsSheet(context, post['post_id'].toString(), onPosted: () => ref.invalidate(feedProvider));
  }
}

/// FB-style photo layout: 1 full, 2 side-by-side, 3+ grid with overflow badge.
