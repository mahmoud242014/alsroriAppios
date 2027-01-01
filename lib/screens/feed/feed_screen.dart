import 'reactors_sheet.dart';
import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../main/main_screen.dart' show dockSelect, DockItem;
import '../../widgets/app_menu_drawer.dart';
import '../../widgets/photo_grid.dart';
import '../../widgets/post_card.dart';
import '../../widgets/feed_greeting.dart';
import '../../widgets/reels_strip.dart';
// the reaction helpers moved to widgets/post_card.dart with PostCard; the screens that used to
// import them from this file keep working through this export.
export '../../widgets/post_card.dart'
    show
        PostActionKind,
        PostActionResult,
        PostCard,
        postReactionTypes,
        reactionVisuals;
import '../../widgets/reaction_strip.dart';
import '../../widgets/ad_card.dart';
import '../../utilities/feed_slots.dart';
import 'package:easy_localization/easy_localization.dart';
import '../../widgets/brand_logo.dart';
import 'live_tab.dart' show LiveHomeScreen, liveDoorShipped;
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
import '../../utilities/speaking_identity.dart';
import '../../routes/router.gr.dart';
import '../../widgets/empty_state.dart';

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
    final pages =
        feed.pageSizes.isEmpty ? <int>[feed.posts.length] : feed.pageSizes;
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
          /* clear the floating dock; one extra slot for the Reels section */
          itemCount: slots + 3,
          itemBuilder: (context, index) {
            /* the Reels section sits inside the stream, after the first two
               slots, the way the site's feed carries it between posts */
            const stripAt = 3;
            if (index == stripAt) return const ReelsStrip();
            final i = index > stripAt ? index - 1 : index;
            if (i == 0)
              return Column(children: [
                /* the greeting names whoever is speaking: the page while one is active, the
                   person otherwise, from the same value the bar and the composer draw */
                FeedGreeting(name: ref.watch(speakingIdentityProvider).name),
                /* the stories strip sits at the top of the site's feed, above the composer: its
                   first tile is the person's own story with the add button, so it is never hidden
                   just because nobody else has posted one */
                const StoryTray(),
                const PostComposerBar(),
                for (final pending in ref.watch(pendingPostsProvider))
                  PendingPostCard(
                      key: ValueKey(pending.id), post: pending.post),
              ]);
            final total = slots;
            final slot =
                i <= total ? feedPageSlotAt(pages, i - 1, showAds) : null;
            if (slot != null && slot.isAd)
              return AdCard(ad: ads[slot.index % ads.length]);
            if (i == total + 1) {
              if (feed.isLoadingMore) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (feed.posts.isEmpty && feed.error != null) {
                /* the route's own text is never shown: it can be a server error page, and a
                   person should read a sentence in their language with a way forward */
                return Padding(
                  key: const Key('feed_error'),
                  padding: const EdgeInsets.all(32),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          context.tr("There is something that went wrong!"),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.tr("Check your connection and try again"),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          key: const Key('feed_retry'),
                          onPressed: () =>
                              ref.read(feedProvider.notifier).refresh(),
                          child: Text(context.tr("Retry")),
                        ),
                      ],
                    ),
                  ),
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
              /* nothing in the feed and nothing loading: the same empty state the other lists use,
                 rather than a page that looks like it failed to draw */
              if (feed.posts.isEmpty) {
                return EmptyState(
                    key: const Key('feed_empty'),
                    icon: Icons.article_outlined,
                    title: context.tr('No posts yet'),
                    hint: context.tr('Posts from the people and pages you follow land here.'));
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
      /* the site's drawer, not the account tab: the menu is where the site puts it, behind the
         same hamburger */
      onPressed: () => showAppMenu(context),
    ),
    /* The wordmark is centered in the bar and drawn smaller. Centering a 118 px mark between a 56 px
       menu and ~192 px of actions does not fit, and the owner asked for it in the middle: the mark
       is 96 wide at its own ratio (96 x 27.6, never stretched) and sits in the bar's own space, so
       the leading and the actions cannot push it off center. */
    title: const SizedBox.shrink(),
    centerTitle: false,
    /* Centered in the space the menu and the actions actually leave, not in the whole bar: centered
       in the bar the mark slid under the first action at 320. Its own ratio is kept, so a narrow
       phone gets a smaller mark, never a stretched one. */
    flexibleSpace: LayoutBuilder(builder: (context, box) {
      const leading = 56.0;
      final actions = 46.0 * (3 + (liveDoorShipped ? 1 : 0));
      final room = box.maxWidth - leading - actions;
      final width = room.clamp(0.0, 96.0);
      /* flexibleSpace spans the bar's whole height, status bar included, so a mark centred in it
         slid up under the clock and the island. SafeArea keeps it in the bar's own band. */
      return SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsetsDirectional.only(start: leading, end: actions),
          child: Center(child: BrandLogo(width: width, height: width * 34 / 118)),
        ),
      );
    }),
    actions: [
      /* the live door: the room list was only reachable from a tab inside Explore, which is where
         he went looking and found nothing. It stays behind its flag until a build has proven a
         publish on a real runtime. */
      if (liveDoorShipped)
        _HeaderButton(
        key: const Key('header_live'),
        tooltip: tr('Live'),
        icon: Icons.sensors,
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const LiveHomeScreen())),
      ),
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
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const SiteSearchScreen())),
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
                  Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Icon(icon,
                  size: 22, color: Theme.of(context).colorScheme.onSurface),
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
      content: Text(result == 'ok_no_music'
          ? tr('Post published, but the track could not be added')
          : result == 'pending'
          ? tr('Your post is waiting for approval')
          : result == 'processing'
              ? tr(
                  'Published, still processing. It will show when it is ready.')
              : result == 'scheduled'
                  ? tr('Post scheduled')
                  : tr('Post published')),
    ));
}

class PostComposerBar extends ConsumerWidget {
  const PostComposerBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    /* the composer's face is the speaker's: a post written as a page is published as it, so the
       row above the input box has to say the same thing */
    final speaker = ref.watch(speakingIdentityProvider);
    final picture = speaker.picture;
    Future<void> open([String? action]) async {
      final result = await Navigator.of(context).push<String>(
        MaterialPageRoute(
            builder: (_) => PostComposerScreen(initialAction: action),
            fullscreenDialog: true),
      );
      if (result != null && context.mounted) _publishSnack(context, result);
    }

    final pill = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget quick(String key, IconData icon, Color color, String label) =>
        Expanded(
          child: InkWell(
            key: Key('composer_quick_$key'),
            /* the story chip opens the story composer, not the post composer */
            onTap: () => key == 'story'
                ? Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const StoryComposerScreen(),
                    fullscreenDialog: true))
                : open(key),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child:
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, color: color, size: 20),
                const SizedBox(width: 4),
                Flexible(
                  /* the four labels share a narrow row: at 13 the longest one («استطلاع») lost its
                     last letters on a 360 phone, which read as a misspelling rather than a cut */
                  child: Text(label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600)),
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
                    backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                    backgroundImage: picture.isEmpty
                        ? null
                        : CachedNetworkImageProvider(picture, maxWidth: 192),
                    /* no picture is a person with no face yet, not an empty ring: the same rule the
                       post cards and the page header follow */
                    child: picture.isNotEmpty || speaker.name.isEmpty
                        ? null
                        : Text(
                            speaker.name.characters.first.toUpperCase(),
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Theme.of(context).colorScheme.onPrimaryContainer),
                          )),
                /* decode at avatar size, not at the photo's full size */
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
                          /* the theme's own secondary ink: 60% of onSurface reads as a ghost on a
                             light card, which is what the light build showed */
                          style: TextStyle(
                              /* the theme's own ink: a secondary tone on a light card reads as a
                                 ghost, and a composer nobody can read is a composer nobody uses */
                              color: Theme.of(context).colorScheme.onSurface,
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
            /* the story belongs with the other three: with no stories from anyone else the strip
               above used to hold a single empty block, which was the first thing on the screen */
            quick('story', Icons.add_circle_outline, const Color(0xFFB23A8A),
                tr('Story')),
          ]),
        ],
      ),
    );
  }
}

/// The story strip, or nothing at all.
///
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
          onOpen: (i) => context.router.push(StoryViewerRoute(
              initialGroup: 0, initialPage: i, groups: groups)),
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
  final out = <Map>[
    for (final g in storyGroupsUnique(groups))
      if (g is Map) Map<String, dynamic>.from(g)
  ];
  /* one entry per campaign: an ad the payload already carries is never spliced in again */
  final splice = storyAdsToSplice(groups, ads);
  if (splice.isEmpty) return out;
  final start = out.isEmpty ? 0 : 1;
  for (var i = 0; i < splice.length; i++) {
    final ad = splice[i];
    final image = (ad['image'] ?? '').toString();
    final video = (ad['video'] ?? '').toString();
    final name = (ad['advertiser_name'] ?? ad['title'] ?? '').toString();
    /* a campaign whose creative is a video sends an empty image: it used to become a tile with no
       picture and nothing to open, which reads as "the ad is not there". The video itself is the
       creative, so the tile carries it and opens on it. */
    final items = <Map>[
      if (image.isNotEmpty) {'type': 'photo', 'src': image},
      if (image.isEmpty && video.isNotEmpty) {'type': 'video', 'src': video},
    ];
    final picture = image.isNotEmpty
        ? image
        : (ad['advertiser_picture'] ?? '').toString();
    out.insert(start + i, <String, dynamic>{
      'is_ad': true,
      'ad_index': i,
      'name': name.isEmpty ? tr('Sponsored') : name,
      'photo': picture,
      'items': items,
    });
  }
  return out;
}

/// The author's own placeholder for a post the server accepted but is still converting. The site
/// hides such a post everywhere until it is ready, so without this the publish looks lost.
class PendingPostCard extends StatelessWidget {
  final Map<String, dynamic> post;
  const PendingPostCard({super.key, required this.post});

  @override
  Widget build(BuildContext context) {
    final text = (post['text_plain'] ?? '').toString();
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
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
            Text(cleanServerText((post['post_author_name'] ?? '').toString()),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(width: 8),
            Container(
              key: const Key('pending_post_label'),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8)),
              child: Text(tr('Processing'),
                  style: const TextStyle(
                      fontSize: 10, fontWeight: FontWeight.w600)),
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

/// The campaign a stories ad belongs to, or '' when it carries no id at all.
String storyAdKey(Map ad) => '${ad['campaign_id'] ?? ad['id'] ?? ''}';

bool storyIsAdGroup(Map g) =>
    g['is_ad'] == true ||
    g['is_ads'] == true ||
    '${g['id'] ?? ''}'.startsWith('ad_');

String _storyAdGroupKey(Map g) =>
    '${g['campaign_id'] ?? g['story_id'] ?? g['id'] ?? ''}';

/// Story groups with a repeated sponsored group removed.
///
/// The site sends sponsored groups inside /feed/stories, and the app also holds the placement
/// ads for the same campaigns from its own ads call. A campaign could therefore reach the tray
/// twice: once from the payload and once spliced in from the ads call. Only sponsored groups are
/// collapsed here; real authors stay exactly as sent, in their own order.
List<dynamic> storyGroupsUnique(List<dynamic> groups) {
  final seen = <String>{};
  final out = <dynamic>[];
  for (final g in groups) {
    if (g is Map && storyIsAdGroup(g)) {
      final key = _storyAdGroupKey(g);
      if (key.isNotEmpty && !seen.add(key)) continue;
    }
    out.add(g);
  }
  return out;
}

/// The placement ads still to splice into the tray and the viewer: each campaign once, and never
/// a campaign the stories payload already carries as its own sponsored group.
List<Map> storyAdsToSplice(List<dynamic> groups, List<Map> ads) {
  if (ads.isEmpty) return const <Map>[];
  final inPayload = <String>{};
  for (final g in groups) {
    if (g is Map && storyIsAdGroup(g)) {
      final key = _storyAdGroupKey(g);
      if (key.isNotEmpty) inPayload.add(key);
    }
  }
  final seen = <String>{};
  final out = <Map>[];
  for (final ad in ads) {
    final key = storyAdKey(ad);
    if (key.isNotEmpty && inPayload.contains(key)) continue;
    final dedupe = key.isNotEmpty
        ? key
        : '${ad['image'] ?? ''}|${ad['advertiser_name'] ?? ''}|${ad['title'] ?? ''}';
    if (!seen.add(dedupe)) continue;
    out.add(ad);
  }
  return out;
}
