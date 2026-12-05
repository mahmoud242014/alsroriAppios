import 'reactors_sheet.dart';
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
import '../../modals/report_modal.dart';
import '../../utilities/functions.dart';
import '../../utilities/pending_posts.dart';
import 'story_composer_screen.dart';
import 'post_composer_screen.dart';
import 'profile_screen.dart';
import 'site_search_screen.dart';
import '../../widgets/post_engagement.dart';
import '../../widgets/feed_video_preview.dart';
import '../../widgets/shared_post_origin.dart';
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
    /* watch only what the screen draws: the rest of the user map changes on its own
       (wallet, counters elsewhere) and used to rebuild the whole feed for nothing */
    final adsFree = ref.watch(userProvider.select(isAdsFreeUser));
    final messages = ref.watch(userProvider
        .select((u) => (u['user_live_messages_counter'] ?? '0').toString()));
    final showAds = ads.isNotEmpty && !adsFree;
    /* the site restarts the feed ad counter on every loaded page (ads after its 3rd, 6th ... post) */
    final pages = feed.pageSizes.isEmpty ? <int>[feed.posts.length] : feed.pageSizes;
    final slots = feedPageSlotCount(pages, showAds);
    return Scaffold(
      appBar: buildFeedAppBar(context, messages),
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
              return Column(children: [
                const PostComposerBar(),
                const StoryTray(),
                for (final pending in ref.watch(pendingPostsProvider))
                  PendingPostCard(key: ValueKey(pending.id), post: pending.post),
              ]);
            final total = slots;
            final slot = index <= total ? feedPageSlotAt(pages, index - 1, showAds) : null;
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
              /* first load: show a spinner instead of a blank page under the composer */
              if (feed.posts.isEmpty && feed.loading) {
                return const Padding(
                  key: Key('feed_initial_loading'),
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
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
    BuildContext context, Object? liveMessages) {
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
        onTap: () async {
          final r = await Navigator.of(context).push<String>(MaterialPageRoute(
              builder: (_) => const PostComposerScreen(),
              fullscreenDialog: true));
          if (r != null && context.mounted) _publishSnack(context, r);
        },
      ),
      _HeaderButton(
        key: const Key('header_search'),
        tooltip: tr('Search'),
        icon: Icons.search,
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SiteSearchScreen())),
      ),
      _HeaderButton(
        key: const Key('header_messages'),
        tooltip: tr('Messages'),
        icon: Icons.chat_bubble_outline,
        count: int.tryParse((liveMessages ?? '0').toString()) ?? 0,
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
/// What to tell the author after the composer closes. A video post the server accepted while it is
/// still converting must not read as a finished post: it is published, but only the author can see
/// it until the conversion clears.
void _publishSnack(BuildContext context, String result) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(result == 'pending'
          ? tr('Your post is waiting for approval')
          : result == 'processing'
              ? tr('Published, still processing. It will show when it is ready.')
              : result == 'scheduled'
                  ? tr('Post scheduled')
                  : tr('Post published')),
    ));
}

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
      if (result != null && context.mounted) _publishSnack(context, result);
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
                        : CachedNetworkImageProvider(picture,
                            maxWidth: 192)), /* decode at avatar size, not at the photo's full size */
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
        final adsFree = ref.watch(userProvider.select(isAdsFreeUser));
        final ads = adsFree ? const <Map>[] : ref.watch(storiesAdsProvider);
        final entries = storyTrayEntries(groups, ads);
        return StoryCardsRow(
          groups: entries,
          userPicture:
              (ref.watch(userProvider)['user_picture'] ?? '').toString(),
          onCreate: () => Navigator.of(context).push(
            MaterialPageRoute(
                builder: (_) => const StoryComposerScreen(),
                fullscreenDialog: true),
          ),
          /* the tray order is the viewer order, so the tapped tile is the page to open */
          onOpen: (i) => context.router.push(
              StoryViewerRoute(initialGroup: 0, initialPage: i, groups: groups)),
        );
      },
    );
  }
}

/// Story tray entries in display order.
///
/// The site has no stories ad interval: each stories campaign is one sponsored story group,
/// spliced in at tray index 1 (right after the viewer's own story), or from index 0 when the
/// tray has no stories yet. Ad entries are shaped like a story group so the same card renders
/// them, with `is_ad` true for the Sponsored label.
List<Map> storyTrayEntries(List<dynamic> groups, List<Map> ads) {
  final out = <Map>[for (final g in groups) if (g is Map) Map<String, dynamic>.from(g)];
  if (ads.isEmpty) return out;
  final start = out.isEmpty ? 0 : 1;
  for (var i = 0; i < ads.length; i++) {
    final ad = ads[i];
    final image = (ad['image'] ?? '').toString();
    final name = (ad['advertiser_name'] ?? ad['title'] ?? '').toString();
    out.insert(start + i, <String, dynamic>{
      'is_ad': true,
      'ad_index': i,
      'name': name.isEmpty ? tr('Sponsored') : name,
      'photo': image,
      'items': image.isEmpty ? const [] : [{'type': 'photo', 'src': image}],
    });
  }
  return out;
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
/// Icon, label and colour of a reaction type (shared with the reels screen).
(IconData, String, Color) reactionVisuals(String? reaction) => _reactionVisuals(reaction);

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

/// The author's own placeholder for a post the server accepted but is still converting. The site
/// hides such a post everywhere until it is ready, so without this the publish looks lost.
class PendingPostCard extends StatelessWidget {
  final Map<String, dynamic> post;
  const PendingPostCard({super.key, required this.post});

  @override
  Widget build(BuildContext context) {
    final text = (post['text_plain'] ?? '').toString();
    final grey = Theme.of(context).brightness == Brightness.dark ? Colors.white60 : Colors.grey.shade600;
    return Card(
      margin: const EdgeInsets.only(top: 8),
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.hourglass_top, size: 16, color: grey),
            const SizedBox(width: 6),
            Text((post['post_author_name'] ?? '').toString(),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(width: 8),
            Container(
              key: const Key('pending_post_label'),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8)),
              child: Text(tr('Processing'),
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
            ),
          ]),
          if (text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(tr('It will show when it is ready.'),
                style: TextStyle(fontSize: 12, color: grey)),
          ),
        ]),
      ),
    );
  }
}

/// One newsfeed post: header, text, photos, counts, actions.
class PostCard extends ConsumerStatefulWidget {
  final dynamic post;
  final PhotoBuilder? photoBuilder; // tests render with offline images
  final ImageProvider Function(String url)? galleryProvider; // same, for the full screen viewer

  const PostCard({super.key, required this.post, this.photoBuilder, this.galleryProvider});

  /// Sends the wanted reaction (null removes it). Returns 200 only for HTTP 200 with status "success",
  /// the API's own rejection code (400/401/403/404 with status "error"), or 0 for anything else
  /// (5xx, malformed or non-API body): then the server's state is UNKNOWN. Tests replace it.
  static Future<int?> Function(String postId, String? reaction) reactRequest = (id, r) async {
    final response = r == null
        ? await sendAPIRequest('feed/post/unreact', method: 'POST', body: {'id': id})
        : await sendAPIRequest('feed/post/react', method: 'POST', body: {'id': id, 'reaction': r});
    final code = response['statusCode'];
    final b = response['body'];
    final st = b is Map ? b['status'] : null;
    if (code == 200 && st == 'success') return 200;
    if (code is int && const [400, 401, 403, 404].contains(code) && st == 'error') return code;
    return 0;
  };

  /// Re-reads one post (GET feed/post) so the real reaction state replaces an unconfirmed one.
  /// Returns the post map, or null when it could not be read or is not the post asked for.
  static Future<Map<String, dynamic>?> Function(String postId) readRequest = (id) => postStateReader(id);
  static Duration reactTimeout = const Duration(seconds: 20);

  /// Post menu actions (save, hide, pin, comments). Same outcome model as reactions: 200 with status
  /// success is ok (data returned), 400/401/403/404 with status error is a known refusal (its message
  /// is shown), anything else is UNKNOWN: the screen keeps its state, says it is not confirmed and
  /// offers an explicit retry. Nothing is ever resent automatically. Tests replace it.
  static Future<PostActionResult> Function(String endpoint, Map<String, dynamic> body) menuRequest = (endpoint, body) async {
    try {
      final r = await sendAPIRequest(endpoint, method: 'POST', body: body);
      final code = r['statusCode'];
      final b = r['body'];
      final st = b is Map ? b['status'] : null;
      if (code == 200 && st == 'success') return PostActionResult.ok(b['data'] is Map ? Map<String, dynamic>.from(b['data'] as Map) : const {});
      if (code is int && const [400, 401, 403, 404].contains(code) && st == 'error') {
        return PostActionResult.refused(b['message'] is String ? b['message'] as String : '');
      }
    } catch (_) {}
    return const PostActionResult.unknown();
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
  Future<void> _menuAction(String endpoint, Map<String, dynamic> body, bool Function(Map<String, dynamic> data) onOk,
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
          _toast(tr('Not confirmed. The site did not answer clearly. Check before trying again.'),
              retry: () => _menuAction(endpoint, body, onOk, okMessage: okMessage));
        }
      case PostActionKind.refused:
        _toast(res.message.isNotEmpty ? res.message : tr('Could not complete the action'));
      case PostActionKind.unknown:
        _toast(tr('Not confirmed. The site did not answer clearly. Check before trying again.'),
            retry: () => _menuAction(endpoint, body, onOk, okMessage: okMessage));
    }
  }

  void _toggleSave() {
    final want = !_saved;
    _menuAction('feed/post/save', {'post_id': '${post['post_id']}', 'save': want ? 1 : 0}, (d) {
          if (d['i_save'] != want) return false;
          _saved = want;
          return true;
        },
        okMessage: want ? 'Post saved' : 'Post removed from saved');
  }

  void _togglePin() {
    final want = !_pinned;
    _menuAction('feed/post/pin', {'post_id': '${post['post_id']}', 'pin': want ? 1 : 0}, (d) {
          if (d['pinned'] != want) return false;
          _pinned = want;
          return true;
        },
        okMessage: want ? 'Post pinned' : 'Post unpinned');
  }

  void _toggleComments() {
    final enable = _commentsOff;
    _menuAction('feed/post/comments_toggle', {'post_id': '${post['post_id']}', 'enable': enable ? 1 : 0},
        (d) {
          final off = d['comments_disabled'] == true || d['comments_disabled'] == '1' || d['comments_disabled'] == 1;
          if (off == enable) return false;
          _commentsOff = off;
          return true;
        },
        okMessage: enable ? 'Comments turned on' : 'Comments turned off');
  }

  void _hidePost() {
    _menuAction('feed/post/hide', {'post_id': '${post['post_id']}'}, (d) {
          if (d['hidden'] != true) return false;
          _hidden = true;
          return true;
        },
        okMessage: 'Post hidden');
  }

  @override
  void initState() {
    super.initState();
    _syncFromPost();
    _syncMeta();
  }

  @override
  void didUpdateWidget(covariant PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_menuBusy &&
        (oldWidget.post['i_save'] != post['i_save'] || oldWidget.post['pinned'] != post['pinned'] || oldWidget.post['comments_disabled'] != post['comments_disabled'])) {
      _syncMeta();
    }
    if (!_reactBusy && _late == null && !_srvUnknown) _syncFromPost();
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

  void _toast(String message, {VoidCallback? retry, String retryLabel = 'Retry'}) {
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
    final text = decodeHtml((post['text_plain'] ?? '').toString());
    final timeRaw = post['time']?.toString() ?? '';
    DateTime? time;
    try {
      time = convertedTime(timeRaw); /* the site stores UTC */
    } catch (_) {}

    if (_hidden) return const SizedBox.shrink(key: Key('post_hidden'));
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
                  post['post_author_picture']?.toString() ?? '',
                  maxWidth: 192), /* decode at avatar size, not at the photo's full size */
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
                if (isTrue(post['post_author_verified']))
                  const Padding(
                    padding: EdgeInsets.only(left: 4),
                    child: Icon(Icons.verified,
                        size: 15, color: Color(0xFF1877F2)),
                  ),
              ],
            ),
            trailing: PopupMenuButton<String>(
              key: const Key('post_menu'),
              icon: const Icon(Icons.more_horiz),
              enabled: !_menuBusy,
              onSelected: (v) {
                switch (v) {
                  case 'edit':
                    _editPost(context, ref);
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
                PopupMenuItem(value: 'save', child: Text(_saved ? tr('Unsave post') : tr('Save post'))),
                if (isTrue(post['manage_post'])) ...[
                  PopupMenuItem(value: 'pin', child: Text(_pinned ? tr('Unpin post') : tr('Pin post'))),
                  PopupMenuItem(value: 'comments', child: Text(_commentsOff ? tr('Turn on comments') : tr('Turn off comments'))),
                  PopupMenuItem(value: 'edit', child: Text(tr('Edit post'))),
                  PopupMenuItem(value: 'delete', child: Text(tr('Delete post'))),
                ] else
                  PopupMenuItem(value: 'hide', child: Text(tr('Hide post'))),
                PopupMenuItem(value: 'report', key: const Key('post_report'), child: Text(tr('Report'))),
              ],
            ),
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
                if (_pinned) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.push_pin, key: Key('post_pinned_icon'), size: 12, color: Colors.grey)),
                if (_saved) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.bookmark, key: Key('post_saved_icon'), size: 12, color: Colors.grey)),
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
          if (post['post_type'] == 'shared')
            /* A share carries the original post in `origin` (absolute URLs);
               without it the card showed only the sharer's line. The site
               drops the share when the original is gone or invisible, so a
               missing origin here is unexpected: show a quiet notice. */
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
                        color: Colors.grey.shade100,
                        border: Border.all(color: Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(tr('This post is not available'),
                          style: const TextStyle(
                              fontSize: 13, color: Colors.grey)),
                    ),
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
            AspectRatio(
              key: ValueKey('post-video-${post['post_id']}'),
              aspectRatio: 16 / 9,
              child: pickVideoSource(postMedia(post)) != null
                  /* Facebook-style muted autoplay preview; the poster stays
                     behind it so the frame is never a flat black box. */
                  ? FeedVideoPreview(
                      videoUrl: pickVideoSource(postMedia(post))!,
                      posterUrl: (postMedia(post)?['thumbnail'] ?? '').toString().isNotEmpty
                          ? postMedia(post)!['thumbnail'].toString()
                          : null,
                      onTap: () => Navigator.of(context).push(mediaRoute(
                          (_) => post['post_type'] == 'reel'
                              ? ReelsScreen(startPostId: post['post_id'].toString())
                              : WatchScreen(post: post))),
                    )
                  : InkWell(
                      onTap: () => Navigator.of(context).push(mediaRoute(
                          (_) => post['post_type'] == 'reel'
                              ? ReelsScreen(startPostId: post['post_id'].toString())
                              : WatchScreen(post: post))),
                      child: Stack(fit: StackFit.expand, children: [
                        Container(color: Colors.black),
                        if ((postMedia(post)?['thumbnail'] ?? '')
                            .toString()
                            .isNotEmpty)
                          CachedNetworkImage(
                              imageUrl: postMedia(post)!['thumbnail'].toString(),
                              memCacheWidth: 1080,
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
                GestureDetector(
                  key: const Key('post_reactors_open'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _count > 0 ? () => showReactorsSheet(context, post) : null,
                  child: Row(children: [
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
                  ]),
                ),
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
  /* The server's reaction state is UNKNOWN after a 5xx, malformed answer or exception: the choice stays on
     screen as unconfirmed, nothing is resent by itself, and the post is re-read. A read that answers late or
     after a newer choice never overwrites it. */
  bool _srvUnknown = false;
  String? _unknownTarget;
  int _readSeq = 0;
  bool _reading = false;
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
    if (_late != null || _srvUnknown) {
      _toast(tr('Reaction not confirmed yet'), retry: _srvUnknown && !_reading ? _readBack : null, retryLabel: 'Check again');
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
      final before = (reacted: _srvReacted, reaction: _srvReaction, count: _srvCount);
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
      _toast(tr('Could not save your reaction'), retry: retryWith == null ? null : () => _react(retryWith));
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
      p = await PostCard.readRequest(post['post_id'].toString()).timeout(PostCard.reactTimeout);
    } catch (_) {
      p = null;
    }
    _reading = false;
    /* stale: a newer read started, or the card is gone */
    if (!mounted || seq != _readSeq || !_srvUnknown) return;
    if (p == null) {
      setState(() {});
      _toast(tr('Reaction not confirmed. Could not check the post.'), retry: _readBack, retryLabel: 'Check again');
      return;
    }
    final truthReacted = p['i_react'] == true;
    final truthReaction = truthReacted ? (p['i_reaction']?.toString() ?? 'like') : null;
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
      final saved = (target == truthReaction) && ((target != null) == truthReacted);
      /* no resend action: the earlier write may still land, the user can pick again on purpose */
      _toast(saved ? tr('Reaction saved') : tr('Your reaction is not currently shown on the post. It may still be saved.'));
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
                        child: reactionFace(r, 18, fallback: Icon(_reactionVisuals(r).$1, size: 16, color: _reactionVisuals(r).$3))),
                  const SizedBox(width: 4),
                  Text('$_count', style: const TextStyle(color: Colors.white70, fontSize: 13)),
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

  void _showComments(BuildContext context, WidgetRef ref) {
    showCommentsSheet(context, post['post_id'].toString(),
        onPosted: () => ref.invalidate(feedProvider));
  }
}

/// FB-style photo layout: 1 full, 2 side-by-side, 3+ grid with overflow badge.
