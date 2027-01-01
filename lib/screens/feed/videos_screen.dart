import '../../widgets/tab_navigator.dart' show mediaRoute;
import 'package:cached_network_image/cached_network_image.dart';
import '../../widgets/like_burst.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:video_player/video_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/feed_provider.dart';
import '../../widgets/ad_card.dart';
import '../../utilities/feed_slots.dart';
import '../../providers/user_provider.dart';

import '../../utilities/functions.dart';
import '../../widgets/post_engagement.dart';
import '../../widgets/reaction_strip.dart' show reactionFace;
import 'profile_screen.dart';
import 'reels_screen.dart';
import '../../widgets/family_badge.dart';
import '../../widgets/empty_state.dart';

/// Watch: browsable list of video posts (feed/posts?filter=video), with a
/// Reels shortcut. Tapping a video opens the native player page.
/// Tests replace this; production calls the site API.
Future<Map<String, dynamic>> Function(String, {Map<String, dynamic>? queryParameters}) videosListSend =
    (path, {queryParameters}) => sendAPIRequest(path, queryParameters: queryParameters);

class VideosScreen extends StatefulWidget {
  const VideosScreen({super.key});

  @override
  State<VideosScreen> createState() => _VideosScreenState();
}

class _VideosScreenState extends State<VideosScreen> {
  List<dynamic> _posts = [];
  bool _loading = true;
  bool _error = false;
  bool _hasMore = false;
  bool _more = false;
  int _page = 0;
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) _loadMore();
    });
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final r = await videosListSend('feed/posts', queryParameters: {'filter': 'video'});
      if (r['statusCode'] != 200) throw 'status';
      if (!mounted) return;
      setState(() {
        _posts = List<dynamic>.from(r['body']['data'] ?? []);
        _hasMore = r['body']['has_more'] == true;
        _page = 0;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = true;
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_more || !_hasMore) return;
    _more = true;
    try {
      final r = await videosListSend('feed/posts', queryParameters: {'filter': 'video', 'offset': '${_page + 1}'});
      if (r['statusCode'] == 200 && mounted) {
        final known = _posts.map((p) => p['post_id'].toString()).toSet();
        final more = List<dynamic>.from(r['body']['data'] ?? []).where((p) => !known.contains(p['post_id'].toString()));
        setState(() {
          _posts = [..._posts, ...more];
          _hasMore = r['body']['has_more'] == true;
          _page += 1;
        });
      }
    } catch (_) {}
    _more = false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Videos')),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(mediaRoute((_) => const ReelsScreen())),
            icon: const Icon(Icons.movie_filter_outlined),
            label: Text(tr('Reels')),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(tr('Could not load videos')),
                    const SizedBox(height: 8),
                    OutlinedButton(onPressed: _load, child: Text(tr('Retry'))),
                  ]),
                )
              : _posts.isEmpty
                  ? EmptyState(
                      key: const Key('videos_empty'),
                      icon: Icons.ondemand_video_outlined,
                      title: tr('No videos yet'),
                      hint: tr('Videos you and the pages you follow post show up here.'))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: Consumer(builder: (context, ref, _) {
                        /* The server has no "videos" placement. The list reuses the newsfeed
                           placement, so it shows ads only when that placement is live (ADS_LIVE
                           build flag) and returns ads, and never for an ads-free user. */
                        final ads = ref.watch(feedAdsProvider);
                        final showAds = ads.isNotEmpty && !isAdsFreeUser(ref.watch(userProvider));
                        return ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.only(bottom: 96),
                          itemCount: feedSlotCount(_posts.length, showAds),
                          itemBuilder: (context, i) {
                            final slot = feedSlotAt(i, showAds);
                            if (slot.isAd) {
                              return AdCard(key: const Key('video_list_ad'), ad: ads[slot.index % ads.length]);
                            }
                            return _VideoCard(post: _posts[slot.index]);
                          },
                        );
                      }),
                    ),
    );
  }
}

class _VideoCard extends StatelessWidget {
  final dynamic post;
  const _VideoCard({required this.post});

  @override
  Widget build(BuildContext context) {
    final media = postMedia(post);
    final thumb = (media?['thumbnail'] ?? '').toString();
    final text = (post['text_plain'] ?? '').toString();
    return InkWell(
      onTap: () => Navigator.of(context).push(mediaRoute((_) => WatchScreen(post: post))),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(fit: StackFit.expand, children: [
              Container(color: Colors.black),
              if (thumb.isNotEmpty) CachedNetworkImage(imageUrl: thumb, memCacheWidth: 1080, errorWidget: (_, __, ___) => siteImageFallback(icon: Icons.play_circle_outline, size: 32), fit: BoxFit.cover),
              const Center(child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 56)),
            ]),
          ),
          ListTile(
            leading: CircleAvatar(backgroundImage: CachedNetworkImageProvider(post['post_author_picture']?.toString() ?? '',
              maxWidth: 192)),
            title: Text(text.isEmpty ? cleanServerText(post['post_author_name']) : text, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text('${cleanServerText(post['post_author_name'])} · ${post['views'] ?? 0} ${tr('views')}'),
          ),
        ]),
      ),
    );
  }
}

/// Native video player page for one video post, with react / comment / share.
class WatchScreen extends StatefulWidget {
  final dynamic post;
  const WatchScreen({super.key, required this.post});

  @override
  State<WatchScreen> createState() => _WatchScreenState();
}

class _WatchScreenState extends State<WatchScreen> with WidgetsBindingObserver {
  VideoPlayerController? _c;
  bool _failed = false;
  bool _muted = false;
  bool _reacted = false;
  int _count = 0;
  int _comments = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reacted = isTrue(widget.post['i_react']);
    _count = int.tryParse('${widget.post['reactions_total_count'] ?? 0}') ?? 0;
    _comments = int.tryParse('${widget.post['comments'] ?? 0}') ?? 0;
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    if (state != AppLifecycleState.resumed) c.pause(); /* background: stop video and audio */
  }

  Future<void> _init() async {
    final urls = pickVideoSources(postMedia(widget.post));
    if (urls.isEmpty) {
      setState(() => _failed = true);
      return;
    }
    setState(() => _failed = false);
    /* each rendition the site lists, smallest first, with a time limit per try */
    for (final url in urls) {
      if (!mounted) return;
      final uri = videoUri(url);
      if (uri == null) continue;
      final c = VideoPlayerController.networkUrl(uri);
      _c = c;
      try {
        await c.initialize().timeout(const Duration(seconds: 20));
        if (!mounted) return;
        setState(() {});
        await c.play();
        return;
      } catch (_) {
        if (_c == c) _c = null;
        try {
          await c.dispose();
        } catch (_) {}
      }
    }
    if (mounted) setState(() => _failed = true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _c?.dispose();
    super.dispose();
  }

  Future<void> _like() async {
    if (_busy) return;
    final snapR = _reacted, snapC = _count;
    setState(() {
      _busy = true;
      _reacted = !snapR;
      _count = snapR ? (snapC > 0 ? snapC - 1 : 0) : snapC + 1;
    });
    final id = widget.post['post_id'].toString();
    final outcome = await apiReactOutcome(id, remove: snapR);
    if (!mounted) return;
    if (outcome == ReactOutcome.ok) {
      setState(() => _busy = false);
      return;
    }
    if (outcome == ReactOutcome.rejected) {
      setState(() {
        _busy = false;
        _reacted = snapR;
        _count = snapC;
      });
      showSnack(context, tr('Could not save your reaction'), retry: _like);
      return;
    }
    /* unknown: the server may hold it. Keep the choice shown, never resend, and read the real state back */
    showSnack(context, tr('Reaction not confirmed. Checking the post.'));
    final truth = await readReactionTruth(id);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (truth != null) {
        _reacted = truth.reacted;
        _count = truth.count;
      }
    });
    if (truth == null) {
      showSnack(context, tr('Reaction not confirmed. Could not check the post.'));
    } else {
      final saved = truth.reacted == !snapR;
      showSnack(context, saved ? tr('Reaction saved') : tr('Your reaction is not currently shown on the post. It may still be saved.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final c = _c;
    final ready = c != null && c.value.isInitialized;
    final username = post['user_name']?.toString();
    return Scaffold(
      appBar: AppBar(title: Text(tr('Videos'))),
      body: ListView(children: [
        AspectRatio(
          aspectRatio: ready ? c.value.aspectRatio : 16 / 9,
          child: Container(
            color: Colors.black,
            child: _failed
                ? Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(tr('Could not play this video'), style: const TextStyle(color: Colors.white)),
                      const SizedBox(height: 8),
                      OutlinedButton(key: const Key('video_retry'), style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white70)), onPressed: () { _c?.dispose(); _c = null; _init(); }, child: Text(tr('Retry'), style: const TextStyle(color: Colors.white))),
                    ]),
                  )
                : !ready
                    ? const Center(child: CircularProgressIndicator(color: Colors.white))
                    : Stack(fit: StackFit.expand, children: [
                        GestureDetector(
                          onTap: () => setState(() => c.value.isPlaying ? c.pause() : c.play()),
                          child: VideoPlayer(c),
                        ),
                        if (!c.value.isPlaying)
                          const IgnorePointer(child: Center(child: Icon(Icons.play_arrow_rounded, color: Colors.white70, size: 80))),
                        Positioned(
                          left: 0, right: 0, bottom: 0,
                          child: Row(children: [
                            IconButton(
                              key: const ValueKey('watch-playpause'),
                              icon: Icon(c.value.isPlaying ? Icons.pause : Icons.play_arrow, color: Colors.white),
                              onPressed: () => setState(() => c.value.isPlaying ? c.pause() : c.play()),
                            ),
                            Expanded(child: VideoProgressIndicator(c, allowScrubbing: true)),
                            IconButton(
                              icon: Icon(_muted ? Icons.volume_off : Icons.volume_up, color: Colors.white),
                              onPressed: () {
                                setState(() => _muted = !_muted);
                                c.setVolume(_muted ? 0 : 1);
                              },
                            ),
                          ]),
                        ),
                      ]),
          ),
        ),
        ListTile(
          onTap: username == null || username.isEmpty
              ? null
              : () async {
                  await c?.pause();
                  if (!context.mounted) return;
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfileScreen(username: username)));
                },
          leading: CircleAvatar(backgroundImage: CachedNetworkImageProvider(post['post_author_picture']?.toString() ?? '',
              maxWidth: 192)),
          title: AuthorLine(
            name: (post['post_author_name'] ?? '').toString(),
            verified: isTrue(post['post_author_verified']),
            family: familyFlagOf(post),
            style: const TextStyle(fontWeight: FontWeight.w600),
            badgeSize: 16,
            tickSize: 14,
          ),
          subtitle: Text('${post['views'] ?? 0} ${tr('views')}'),
        ),
        if ((post['text_plain'] ?? '').toString().isNotEmpty)
          Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text(cleanServerText(post['text_plain']))),
        const Divider(height: 1),
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          /* the burst leaves the button the finger pressed, not the middle of the screen */
          Builder(builder: (bctx) => TextButton.icon(
            key: const ValueKey('watch-like'),
            onPressed: () {
              if (!_reacted) {
                showLikeBurst(context, burstPointFrom(bctx),
                    size: 120,
                    reacting: true,
                    icon: reactionFace('like', 120,
                        play: true,
                        fallback: const Icon(Icons.thumb_up,
                            size: 120, color: Color(0xFF1877F2))));
              }
              _like();
            },
            icon: _reacted
                ? reactionFace('like', 18,
                    fallback: const Icon(Icons.thumb_up, size: 18))
                : const Icon(Icons.thumb_up_outlined, size: 18),
            label: Text('$_count'),
          )),
          TextButton.icon(
            key: const ValueKey('watch-comment'),
            onPressed: () => showCommentsSheet(context, post['post_id'].toString(),
                totalComments: int.tryParse('${post['comments'] ?? ''}'),
                onPosted: () {
              if (mounted) setState(() => _comments += 1);
            }),
            icon: const Icon(Icons.mode_comment_outlined, size: 18),
            label: Text('$_comments'),
          ),
          TextButton.icon(
            key: const ValueKey('watch-share'),
            onPressed: () => sharePostFlow(context, post['post_id'].toString()),
            icon: const Icon(Icons.share_outlined, size: 18),
            label: Text(tr('Share')),
          ),
        ]),
      ]),
    );
  }
}
