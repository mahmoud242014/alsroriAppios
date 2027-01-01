import 'dart:async';
import '../../widgets/live_preview_tile.dart';
import 'reactors_sheet.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import '../../widgets/swipe_down_to_close.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:video_player/video_player.dart';
import 'package:timeago_flutter/timeago_flutter.dart' as timeago;

import '../../utilities/functions.dart';
import '../../modals/report_modal.dart';
import '../../utilities/feed_slots.dart';
import '../../utilities/live_api.dart';
import 'live_watch_screen.dart';
import '../../providers/feed_provider.dart';
import '../../widgets/full_screen_ad.dart';
import '../../utilities/reel_midroll.dart';
import '../../widgets/reel_midroll_ad.dart';
import '../../widgets/post_engagement.dart';
import 'profile_screen.dart';
import 'feed_screen.dart' show reactionVisuals;
import '../../widgets/like_burst.dart';
import '../../widgets/reaction_strip.dart';
import '../../widgets/site_reaction_art.dart';
import '../../providers/system_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderScope, ProviderSubscription;
import '../main/main_screen.dart' show shellTabs;
import '../../widgets/root_dock_overlay.dart' show RootDockOverlay;
import '../../widgets/tab_navigator.dart'
    show HidesDock, homeFullScreen, homeNavigatorKey, mediaRouteOnScreen;
import '../../utilities/converting_posts.dart';
import '../../widgets/family_badge.dart';

/// Facebook-style Reels: full-screen vertical pager, one video plays at a time
/// (the outgoing one is paused), tap to pause, mute toggle, like / comment /
/// share rail, author and caption. All data from feed/posts?filter=reel.
/// Test hook: replaces the network for reel loading.
@visibleForTesting
Future<Map<String, dynamic>> Function(
    String endpoint, Map<String, dynamic>? query)? debugReelsApi;

Future<Map<String, dynamic>> _reelsApi(String endpoint,
        [Map<String, dynamic>? query]) =>
    debugReelsApi != null
        ? debugReelsApi!(endpoint, query)
        : sendAPIRequest(endpoint, queryParameters: query);

/// What the site said about a reel it will not give us yet, in its own words.
///
/// A reel that is still converting comes back without a reel body and with a message explaining
/// that; a reel the site says does not exist is not "pending", so a plain 404 keeps the old line.
@visibleForTesting
String? reelPendingMessage(Map<String, dynamic> r) {
  if (r['statusCode'] == 404) return null;
  final body = r['body'];
  if (body is! Map) return null;
  for (final key in const ['message', 'error', 'msg']) {
    final v = body[key];
    if (v is String && v.trim().isNotEmpty) return v.trim();
  }
  return null;
}

/// The site's own marker for a post that exists but is not finished yet: a 200 whose data carries
/// `processing: true`. The reel is not ready, so it must not be reported as missing.
@visibleForTesting
bool reelStillProcessing(Map<String, dynamic> r) {
  if (r['statusCode'] != 200) return false;
  final body = r['body'];
  if (body is! Map) return false;
  final data = body['data'];
  return data is Map && data['processing'] == true;
}

class ReelsScreen extends StatefulWidget {
  final String? startPostId;

  /// Open the comments sheet for [startPostId] once it is on screen
  /// ([focusCommentId] highlights that comment when it is in the first page).
  final bool openComments;
  final String? focusCommentId;

  /// The Reels section opened from the dock fills the screen with the dock hidden. A reel opened
  /// from a post is already a media route, which hides the dock by itself.
  final bool hideDock;
  const ReelsScreen(
      {super.key,
      this.startPostId,
      this.openComments = false,
      this.focusCommentId,
      this.hideDock = false});

  @override
  State<ReelsScreen> createState() => _ReelsScreenState();
}

class _ReelsScreenState extends State<ReelsScreen> {
  /// True while the whole screen is being pulled down to close, so the pager stays still.
  bool _pulling = false;
  final PageController _pager = PageController();
  List<dynamic> _posts = [];
  ProviderSubscription<List<Map>>? _adsSub;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _error = false;
  int _page = 0; /* server page index */
  int _current = 0;
  bool _muted = false;
  List<Map> _ads = const [];

  /// The rooms that are on air, newest first: the reels pager carries one slide that opens the
  /// first of them, the same way the site surfaces live inside Reels. Empty means no slide.
  List<LiveRoom> _live = const [];

  /* mid-reel in-stream ads: one session per screen, each campaign plays once per the site rule */
  final ReelMidrollSession _midrollSession = ReelMidrollSession();

  /* the site's once_per_campaign_per_session, learned from the first reels config that loads */
  bool _midrollOncePerSession = true;

  /// The next reels ad to arm, or null. Follows the site's once-per-campaign rule.
  Map? _midrollAd() => pickMidrollAd(
        _ads,
        oncePerSession: _midrollOncePerSession,
        shown: _midrollSession.shown,
      );

  /* Reels play only while this screen is really on show: not under another tab of the shell
     (those stay alive offstage), not with TickerMode off, not under a route pushed above it. */
  bool _visible = true;
  bool _tabListening = false;
  Animation<double>? _secAnim;

  bool _computeVisible() {
    if (!mounted) return false;
    final tabs = shellTabs;
    var tabOk = true;
    if (tabs != null) {
      try {
        tabOk = tabs.activeIndex == 0;
      } catch (_) {}
    }
    final route = ModalRoute.of(context);
    return tabOk && TickerMode.of(context) && (route?.isCurrent ?? true);
  }

  void _recheckVisible() {
    final v = _computeVisible();
    if (v != _visible && mounted) setState(() => _visible = v);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ads = adsForContext(context, reelsAdsProvider);
    /* the placement fetch lands after the first frame: subscribe once so late ads still appear */
    _adsSub ??= listenPlacementAds(context, reelsAdsProvider, (ads) {
      if (mounted) setState(() => _ads = ads);
    });
    if (!_tabListening) {
      _tabListening = true;
      try {
        shellTabs?.addListener(_recheckVisible);
      } catch (_) {}
    }
    final v = _computeVisible();
    if (v != _visible) _visible = v;
    /* a route pushed above us (or popped) changes isCurrent without rebuilding us */
    _secAnim?.removeStatusListener(_secStatus);
    _secAnim = ModalRoute.of(context)?.secondaryAnimation;
    _secAnim?.addStatusListener(_secStatus);
  }

  /// Height the floating dock takes at the bottom (0 when the shell's dock is not on screen or the keyboard is open).
  double _dockReserve(BuildContext context) {
    /* Zero only when the dock is really hidden: the shell gate hides it only when a media
       route is ON SCREEN. A live-but-covered media route used to zero the reserve while the
       dock stayed visible, which put bottom content under it. */
    if (shellTabs == null ||
        (homeFullScreen.value && mediaRouteOnScreen()) ||
        MediaQuery.viewInsetsOf(context).bottom > 0) return 0;
    /* Opened on the app root (for example a reel post opened from a notification) while the
       shell exists: the shell dock is under that screen, so there is nothing to clear. */
    if (homeNavigatorKey.currentState != null &&
        Navigator.of(context, rootNavigator: true) == Navigator.of(context)) {
      return 0;
    }
    return RootDockOverlay.barHeight + MediaQuery.viewPaddingOf(context).bottom;
  }

  void _secStatus(AnimationStatus st) => _recheckVisible();

  @override
  void initState() {
    super.initState();
    homeFullScreen.addListener(_dockChanged);
    _load();
    _loadLive();
    /* the rail is asked again while the pager is open: a broadcast that ends takes its tile with it */
    _liveTimer = Timer.periodic(const Duration(seconds: 30), (_) => _loadLive());
  }

  Timer? _liveTimer;

  bool get _hasLive => _live.isNotEmpty;

  /// Best effort and silent: a live rail that cannot be read leaves the pager exactly as it was.
  Future<void> _loadLive() async {
    try {
      final sections = await LiveApi.sections();
      final onAir = sections.liveNow.where((r) => !r.ended).take(3).toList();
      if (!mounted) return;
      if (onAir.isEmpty) {
        /* the broadcast ended: the tile leaves the pager instead of opening a room that is over */
        if (_live.isNotEmpty) setState(() => _live = const []);
        return;
      }
      setState(() => _live = onAir);
      _jumpToStartReel();
    } catch (_) {}
  }

  /// A reel opened from anywhere else lands on its own page; the live slide moves the page numbers,
  /// so this runs again once the slide is known.
  void _jumpToStartReel() {
    final start = widget.startPostId;
    if (start == null || !_pager.hasClients) return;
    final i = _posts.indexWhere((p) => p['post_id'].toString() == start);
    if (i < 0) return;
    final page = reelPageFor(i, _ads.isNotEmpty, hasLive: _hasLive, every: reelAdEvery);
    _pager.jumpToPage(page);
    setState(() => _current = page);
  }

  void _dockChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    _adsSub?.close();
    homeFullScreen.removeListener(_dockChanged);
    _secAnim?.removeStatusListener(_secStatus);
    try {
      shellTabs?.removeListener(_recheckVisible);
    } catch (_) {}
    _pager.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final r = await _reelsApi('feed/posts', {'filter': 'reel'});
      if (r['statusCode'] != 200) throw 'status';
      final list = List<dynamic>.from(r['body']['data'] ?? [])
          .where((p) => pickVideoSource(postMedia(p)) != null)
          .toList();
      if (!mounted) return;
      setState(() {
        _posts = list;
        _hasMore = r['body']['has_more'] == true;
        _page = 0;
        _loading = false;
      });
      final start = widget.startPostId;
      if (start != null) {
        var i = list.indexWhere((p) => p['post_id'].toString() == start);
        if (i < 0) {
          /* not in the first page: fetch that one reel and put it first */
          final one = await _reelsApi('feed/post', {'id': start});
          final d = one['statusCode'] == 200 ? one['body']['data'] : null;
          if (!mounted) return;
          if (d is Map &&
              d['post_type'] == 'reel' &&
              pickVideoSource(postMedia(d)) != null) {
            setState(() => _posts = [d, ..._posts]);
            i = 0;
          } else {
            /* the site answers a converting post with the same 404 as a deleted one; the id of a
               post this device just published is what separates the two */
            final mine = one['statusCode'] == 404 && ConvertingPosts.contains(start);
            final said = one['statusCode'] == 404 ? null : reelPendingMessage(one);
            if (reelStillProcessing(one) || said != null || mine) {
              /* the reel exists but the site will not hand it over yet: say so in the site's own
                 words, then ask again shortly instead of calling it missing */
              showSnack(
                  context,
                  said ??
                      tr('Published, still processing. It will show when it is ready.'));
              _awaitPendingReel(start);
            } else {
              showSnack(context, tr('This reel is not available'));
            }
          }
        }
        if (i > 0) {
          final page = reelPageFor(i, _ads.isNotEmpty, hasLive: _hasLive, every: reelAdEvery);
          WidgetsBinding.instance
              .addPostFrameCallback((_) => _pager.jumpToPage(page));
          _current = page;
        }
        if (i >= 0 && widget.openComments) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted)
              showCommentsSheet(context, start,
                  focusCommentId: widget.focusCommentId);
          });
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = true;
      });
    }
  }

  /// A reel the site knows about but is still working on (converting): it answers with its own
  /// message and no reel. Ask again a few times, then stop, so a reel that never finishes does not
  /// poll forever and a reel that becomes ready opens by itself.
  Future<void> _awaitPendingReel(String id, {int tries = 4}) async {
    for (var n = 0; n < tries; n++) {
      await Future.delayed(const Duration(seconds: 4));
      if (!mounted) return;
      Map<String, dynamic> one;
      try {
        one = await _reelsApi('feed/post', {'id': id});
      } catch (_) {
        return;
      }
      if (!mounted) return;
      final d = one['statusCode'] == 200 ? one['body']['data'] : null;
      if (d is Map &&
          d['post_type'] == 'reel' &&
          pickVideoSource(postMedia(d)) != null) {
        await ConvertingPosts.remove(id);
        if (!mounted) return;
        setState(() => _posts = [d, ..._posts]);
        if (_pager.hasClients) _pager.jumpToPage(_current);
        return;
      }
      if (!reelStillProcessing(one) && reelPendingMessage(one) == null) return;
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    _loadingMore = true;
    try {
      final r = await _reelsApi(
          'feed/posts', {'filter': 'reel', 'offset': '${_page + 1}'});
      if (r['statusCode'] == 200 && mounted) {
        final more = List<dynamic>.from(r['body']['data'] ?? [])
            .where((p) => pickVideoSource(postMedia(p)) != null);
        final known = _posts.map((p) => p['post_id'].toString()).toSet();
        setState(() {
          _posts = [
            ..._posts,
            ...more.where((p) => !known.contains(p['post_id'].toString()))
          ];
          _hasMore = r['body']['has_more'] == true;
          _page += 1;
        });
      }
    } catch (_) {}
    _loadingMore = false;
  }

  /// The screen's own bar (back + "Reels") belongs to the states that have no reel header of their
  /// own: loading, error, an empty list, and an ad slot. A reel page draws its own header, and this
  /// title used to print straight over the author's name (device report, M71-O).
  bool get _screenBarWanted {
    if (_loading || _error || _posts.isEmpty) return true;
    try {
      return reelSlotAt(_current, _ads.isNotEmpty, hasLive: _hasLive, every: reelAdEvery).isAd;
    } catch (_) {
      return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = Scaffold(
      backgroundColor: Colors.black,
      body: Padding(
        key: const Key('reels_dock_reserve'),
        /* the video area ends above the floating dock (not drawn under it) */
        padding: EdgeInsets.only(bottom: _dockReserve(context)),
        child: MediaQuery.removePadding(
          context: context,
          removeBottom: _dockReserve(context) > 0,
          child: SwipeDownToClose(
            key: const Key('reels_swipe_close'),
            /* only the first reel pulls down to close: further in, the same drag belongs to the
               pager that moves between reels */
            enabled: () => _pager.hasClients && (_pager.page ?? 0) < 0.02,
            onEngage: (pulling) {
              if (pulling != _pulling) setState(() => _pulling = pulling);
            },
            child: Stack(children: [
            if (_loading)
              const Center(
                  child: CircularProgressIndicator(color: Colors.white))
            else if (_error)
              Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(tr('Could not load reels'),
                      style: const TextStyle(color: Colors.white)),
                  const SizedBox(height: 8),
                  OutlinedButton(onPressed: _load, child: Text(tr('Retry'))),
                ]),
              )
            else if (_posts.isEmpty)
              Center(
                  child: Text(tr('No reels yet'),
                      style: const TextStyle(color: Colors.white)))
            else
              ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context).copyWith(
                      dragDevices: {
                        PointerDeviceKind.touch,
                        PointerDeviceKind.mouse,
                        PointerDeviceKind.stylus
                      }),
                  child: PageView.builder(
                    controller: _pager,
                    scrollDirection: Axis.vertical,
                    /* while the screen is being pulled down the pager must not also scroll */
                    physics: _pulling ? const NeverScrollableScrollPhysics() : null,
                    /* build the next page early so its video is ready before the swipe */
                    allowImplicitScrolling: true,
                    itemCount: reelSlotCount(_posts.length, _ads.isNotEmpty,
                        hasLive: _hasLive, every: reelAdEvery),
                    onPageChanged: (i) {
                      setState(() => _current = i);
                      final s = reelSlotAt(i, _ads.isNotEmpty,
                          hasLive: _hasLive, every: reelAdEvery);
                      final postIdx = s.isAd || s.isLive ? 0 : s.index;
                      if (s.isLive) return; /* nothing to load more of: the slide is not a reel */
                      if (postIdx >= _posts.length - 4)
                        _loadMore(); /* two reels earlier: the next page lands before the swipe reaches it (M48 lag) */
                    },
                    itemBuilder: (context, i) {
                      final s = reelSlotAt(i, _ads.isNotEmpty,
                          hasLive: _hasLive, every: reelAdEvery);
                      if (s.isLive) {
                        return LiveSlide(
                          key: ValueKey('reel-live-${_live.first.postId}'),
                          room: _live.first,
                          others: _live.length - 1,
                          /* the free Agora minutes go on the tile the person is on, never on a
                             preview they have scrolled past */
                          active: i == _current && _visible,
                          onOpen: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                  builder: (_) =>
                                      LiveWatchScreen(postId: _live.first.postId))),
                        );
                      }
                      if (s.isAd) {
                        return FullScreenAd(
                            key: ValueKey('reel-ad-${s.index}'),
                            active: i == _current && _visible,
                            ad: _ads[s.index % _ads.length],
                            placement: 'reels');
                      }
                      return ReelPage(
                        key: ValueKey('reel-${_posts[s.index]['post_id']}'),
                        post: _posts[s.index],
                        active: i == _current,
                        visible: _visible,
                        preload: i == _current + 1,
                        muted: _muted,
                        onToggleMute: () => setState(() => _muted = !_muted),
                        midrollAd: i == _current ? _midrollAd() : null,
                        onMidrollConfig: (once) {
                          if (_midrollOncePerSession != once)
                            setState(() => _midrollOncePerSession = once);
                        },
                        onMidrollShown: (ad) => _midrollSession
                            .markShown((ad['campaign_id'] ?? '').toString()),
                      );
                    },
                  )),
            if (_screenBarWanted)
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Row(children: [
                    IconButton(
                      key: const Key('reels_back'),
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    Text(tr('Reels'),
                        key: const Key('reels_title'),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.bold)),
                  ]),
                ),
              ),
          ]),
          ),
        ),
      ),
    );
    return widget.hideDock ? HidesDock(child: screen) : screen;
  }
}

/// Test hook: replaces the reaction network call (ok / rejected / unknown).
@visibleForTesting

/// Test hook for the reel menu's save and hide calls.
@visibleForTesting
Future<Map<String, dynamic>> Function(
    String endpoint, Map<String, dynamic> body)? debugReelMenuRequest;

Future<Map<String, dynamic>> _reelMenuRequest(
        String endpoint, Map<String, dynamic> body) =>
    debugReelMenuRequest != null
        ? debugReelMenuRequest!(endpoint, body)
        : sendAPIRequest(endpoint, method: 'POST', body: body);

Future<ReactOutcome> Function(String postId, String? reaction)
    reelReactRequest =
    (id, r) => apiReactOutcome(id, remove: r == null, reaction: r ?? 'like');

/// Time allowed for one rendition to start before the next one is tried.
@visibleForTesting
Duration reelInitTimeout = const Duration(seconds: 20);

/* .mov files can keep their index at the end, so they need longer before a try is given up */
Duration reelInitTimeoutFor(String url) =>
    Uri.tryParse(url)?.path.toLowerCase().endsWith('.mov') == true
        ? reelInitTimeout * 2
        : reelInitTimeout;

class ReelPage extends StatefulWidget {
  final dynamic post;
  final bool active;

  /// The reels screen itself is on show (not under another tab or route).
  final bool visible;

  /// The next reel: prepared (initialised, paused) so the swipe is instant. Never plays.
  final bool preload;
  final bool muted;
  final VoidCallback onToggleMute;

  /// The mid-reel ad this session still owes, when this is the current reel.
  final Map? midrollAd;
  final void Function(bool oncePerSession)? onMidrollConfig;

  /// Called when the mid-roll ad actually starts (the screen marks the campaign shown).
  final void Function(Map ad)? onMidrollShown;
  const ReelPage(
      {super.key,
      required this.post,
      required this.active,
      this.visible = true,
      this.preload = false,
      required this.muted,
      required this.onToggleMute,
      this.midrollAd,
      this.onMidrollShown,
      this.onMidrollConfig});

  @override
  State<ReelPage> createState() => _ReelPageState();
}

class _ReelPageState extends State<ReelPage> with WidgetsBindingObserver {
  VideoPlayerController? _c;
  bool _failed = false;
  ReelMidrollConfig? _midrollCfg;
  bool _midrollDone = false;
  bool _userPaused = false;
  bool _reacted = false;
  String? _reaction;
  String? _want;
  bool _hasWant = false;
  final ReactionStripController _strip = ReactionStripController();
  int _count = 0;
  int _comments = 0;
  bool _busy = false;
  /// Where the last double tap landed, in screen coordinates: the burst starts there.
  Offset? _burstAt;
  bool _saved = false;
  bool _captionOpen = false;

  /// The caption after an edit, until the screen is rebuilt from a fresh read. Null = the site's own.
  String? _captionEdit;

  /// Whether this author is followed, from the site's own profile answer: 'me', 'following',
  /// 'friends', or empty while unknown. The pill is drawn from this and updated by the site's
  /// answer to a tap, never guessed.
  String _friendship = '';
  bool _followBusy = false;
  bool get _on => widget.active && widget.visible;

  @override
  void initState() {
    super.initState();
    _reacted = isTrue(widget.post['i_react']);
    _saved = isTrue(widget.post['i_save']);
    _reaction =
        _reacted ? (widget.post['i_reaction']?.toString() ?? 'like') : null;
    _count = int.tryParse('${widget.post['reactions_total_count'] ?? 0}') ?? 0;
    _comments = int.tryParse('${widget.post['comments'] ?? 0}') ?? 0;
    WidgetsBinding.instance.addObserver(this);
    if (widget.active || widget.preload) _init();
    /* the follow pill needs the author's own state; read it once, on the reel that is on screen */
    if (widget.active) _loadFriendship();
  }

  /* app to background / screen off: stop playback and audio; resume only if the user had not paused */
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    if (state == AppLifecycleState.resumed) {
      if (_on && !_userPaused) c.play();
    } else {
      c.pause();
    }
  }

  Future<void> _openProfile(String username) async {
    final c = _c;
    await c?.pause();
    if (!mounted) return;
    await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ProfileScreen(username: username)));
    if (mounted && _on && !_userPaused) c?.play();
  }

  /* Try each rendition the site lists, smallest first, with a time limit per try. A hung or
     failing source moves on to the next one; only when all fail does the reel show the error. */
  Future<void> _init() async {
    final urls = pickVideoSources(postMedia(widget.post));
    if (urls.isEmpty) {
      setState(() => _failed = true);
      return;
    }
    setState(() => _failed = false);
    for (final url in urls) {
      if (!mounted) return;
      /* a path from the site resolves against it here; nothing hostless reaches the player */
      final uri = videoUri(url);
      if (uri == null) continue;
      final c = VideoPlayerController.networkUrl(uri);
      _c = c;
      try {
        await c.initialize().timeout(reelInitTimeoutFor(url));
        if (!mounted || _c != c) {
          /* left (or dropped) while loading: nothing may keep running */
          if (_c != c) await c.dispose();
          return;
        }
        await c.setLooping(true);
        await c.setVolume(widget.muted ? 0 : 1);
        if (!mounted || _c != c) return;
        setState(() {});
        if (_on && !_userPaused) await c.play();
        _loadMidroll(c);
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

  /* mid-reel ad settings come from the site (reels_config); the video duration gets
     the trigger second precomputed. No config, disabled, no ad owed, or a stale
     controller all leave the reel alone. */
  Future<void> _loadMidroll(VideoPlayerController c) async {
    if (_midrollCfg != null || _midrollDone || widget.midrollAd == null) return;
    final cfg = await reelsAdConfigLoader(c.value.duration.inSeconds);
    if (!mounted || _c != c || cfg == null || !cfg.enabled) return;
    if (widget.midrollAd == null) return;
    setState(() => _midrollCfg = cfg);
    widget.onMidrollConfig?.call(cfg.oncePerCampaignPerSession);
  }

  @override
  void didUpdateWidget(ReelPage old) {
    super.didUpdateWidget(old);
    final c = _c;
    if (widget.active != old.active) {
      if (widget.active) {
        _userPaused = false;
        if (c == null) {
          _init();
        } else if (c.value.isInitialized) {
          c.seekTo(Duration.zero);
          if (widget.visible) c.play();
        }
      } else {
        c?.pause(); /* outgoing reel stops immediately */
      }
    } else if (widget.visible != old.visible && widget.active) {
      /* tab switched / route covered: stop at once, resume where it was when back */
      if (widget.visible) {
        if (c != null && c.value.isInitialized && !_userPaused) c.play();
      } else {
        c?.pause();
      }
    }
    if (widget.midrollAd != old.midrollAd && widget.midrollAd != null) {
      final cc = _c;
      if (cc != null && cc.value.isInitialized) _loadMidroll(cc);
    }
    if (widget.preload && !old.preload && c == null && !widget.active) _init();
    if (!widget.active && !widget.preload && c != null) {
      /* not the current or next reel: free the player (at most two are alive) */
      _c = null;
      c.pause();
      c.dispose();
      if (mounted) setState(() {});
    }
    if (widget.muted != old.muted) c?.setVolume(widget.muted ? 0 : 1);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _strip.dismiss();
    _c?.dispose();
    super.dispose();
  }

  /// Rail tap: remove the current reaction, or Like when there is none.
  void _toggleLike() => _setReaction(_reacted ? null : 'like');

  /// A tap on the rail's heart bursts out of the heart, which is where the finger was.
  void _toggleLikeFromButton(BuildContext button) {
    final wasReacted = _reacted;
    if (!wasReacted) {
      showLikeBurst(context, burstPointFrom(button),
          size: 130,
          reacting: true,
          miniHearts: 6,
          icon: reactionFace('like', 130,
              play: true,
              fallback: const Icon(Icons.thumb_up, size: 130, color: Colors.white)));
    }
    _toggleLike();
  }

  /// Shows the chosen reaction at once. One request at a time, latest choice wins: a choice made
  /// while a request is open is sent after it settles (the server call sets state, so repeats are safe).
  Future<void> _setReaction(String? target) async {
    _want = target;
    _hasWant = true;
    if (_busy) return;
    setState(() => _busy = true);
    while (_hasWant && mounted) {
      final t = _want;
      _hasWant = false;
      final prevR = _reaction, prevC = _count;
      setState(() {
        _reaction = t;
        _reacted = t != null;
        if (prevR == null && t != null) _count = prevC + 1;
        if (prevR != null && t == null) _count = prevC > 0 ? prevC - 1 : 0;
      });
      final id = widget.post['post_id'].toString();
      final outcome = await reelReactRequest(id, t);
      if (!mounted) return;
      if (outcome == ReactOutcome.rejected) {
        setState(() {
          _reaction = prevR;
          _reacted = prevR != null;
          _count = prevC;
        });
        if (!_hasWant) {
          showSnack(context, tr('Could not save your reaction'),
              retry: () => _setReaction(t));
        }
      } else if (outcome == ReactOutcome.unknown) {
        /* the server may hold it: keep the choice shown, never resend it, read the real state back */
        if (!_hasWant)
          showSnack(context, tr('Reaction not confirmed. Checking the post.'));
        final truth = await readReactionTruth(id);
        if (!mounted) return;
        if (truth != null) {
          if (!_hasWant) {
            setState(() {
              _reaction = truth.reaction;
              _reacted = truth.reacted;
              _count = truth.count;
            });
            final saved = truth.reaction == t;
            showSnack(
                context,
                saved
                    ? tr('Reaction saved')
                    : tr(
                        'Your reaction is not currently shown on the post. It may still be saved.'));
          } else {
            /* a newer choice waits: the truth is the base it is applied to */
            setState(() {
              _reaction = truth.reaction;
              _reacted = truth.reacted;
              _count = truth.count;
            });
          }
        } else if (!_hasWant) {
          showSnack(
              context, tr('Reaction not confirmed. Could not check the post.'));
        }
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  void _openStrip(BuildContext btnContext) {
    var types = siteReactionTypes;
    Map? enabled;
    try {
      final sys = ProviderScope.containerOf(context).read(systemProvider);
      if (sys['reactions_enabled'] is Map)
        enabled = sys['reactions_enabled'] as Map;
    } catch (_) {}
    if (enabled != null && enabled.isNotEmpty) {
      final keys = [for (final k in enabled.keys) k.toString()];
      if (keys.every((k) => types.contains(k))) types = keys;
    }
    final box = btnContext.findRenderObject() as RenderBox;
    _strip.show(
      btnContext,
      anchor: box.localToGlobal(Offset.zero) & box.size,
      types: types,
      selected: _reacted ? _reaction : null,
      look: (t) {
        final v = reactionVisuals(t);
        return (icon: v.$1, color: v.$3, label: v.$2);
      },
      imageUrl: (t) => siteReactionUrl(t, enabled),
      onPick: (t) => _setReaction(t),
    );
  }

  void _tap() {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    setState(() {
      if (c.value.isPlaying) {
        c.pause();
        _userPaused = true;
      } else {
        c.play();
        _userPaused = false;
      }
    });
  }

  Widget _rail(IconData icon, String label, VoidCallback onTap,
      {Color color = Colors.white,
      Key? key,
      Widget? lead,
      VoidCallback? onLabel,
      void Function(BuildContext)? onLong,
      void Function(BuildContext)? onTapAt}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Builder(
          builder: (bctx) => GestureDetector(
              onLongPressStart: onLong == null ? null : (_) => onLong(bctx),
              onLongPressMoveUpdate: onLong == null
                  ? null
                  : (d) => _strip.moveTo(d.globalPosition),
              onLongPressEnd: onLong == null
                  ? null
                  : (d) => _strip.release(d.globalPosition),
              child: InkWell(
                key: key,
                onTap: onTapAt == null ? onTap : () => onTapAt(bctx),
                child: Column(children: [
                  lead ?? Icon(icon, color: color, size: 32),
                  if (label.isNotEmpty)
                    GestureDetector(
                      key: onLabel == null
                          ? null
                          : const Key('reel-reactors-open'),
                      behavior: HitTestBehavior.opaque,
                      onTap: onLabel,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                            horizontal: onLabel == null ? 0 : 8,
                            vertical: onLabel == null ? 0 : 2),
                        child: Text(label,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 12)),
                      ),
                    ),
                ]),
              ))),
    );
  }

  Future<void> _loadFriendship() async {
    final handle = widget.post['user_name']?.toString() ?? '';
    if (handle.isEmpty || _friendship.isNotEmpty) return;
    try {
      final r = await sendAPIRequest('feed/profile', queryParameters: {'username': handle, 'offset': '0'});
      if (r['statusCode'] != 200) return;
      final body = r['body'];
      final data = body is Map ? body['data'] : null;
      final profile = data is Map && data['user'] is Map ? data['user'] as Map : data;
      final f = profile is Map ? '${profile['friendship'] ?? ''}' : '';
      if (mounted && f.isNotEmpty) setState(() => _friendship = f);
    } catch (_) {/* an unknown state draws no pill rather than a wrong one */}
  }

  Future<void> _toggleFollow() async {
    if (_followBusy) return;
    final id = '${widget.post['user_id'] ?? ''}';
    if (id.isEmpty) return;
    setState(() => _followBusy = true);
    try {
      final following = _friendship == 'following' || _friendship == 'friends';
      final r = await profileConnect(following ? 'unfollow' : 'follow', id);
      final body = r['body'];
      final data = body is Map ? body['data'] : null;
      final fresh = data is Map ? '${data['friendship'] ?? ''}' : '';
      if (mounted) {
        setState(() => _friendship = fresh.isNotEmpty
            ? fresh
            : (following ? 'none' : 'following'));
      }
    } catch (_) {/* the pill keeps the state it had: the site did not confirm the change */}
    finally {
      if (mounted) setState(() => _followBusy = false);
    }
  }

  /// The follow pill. The site's word is «متابعة» both ways; what changes is the fill, so a
  /// followed account reads as already followed rather than inviting the same tap again.
  Widget _followPill() {
    final following = _friendship == 'following' || _friendship == 'friends';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: following ? Colors.white.withValues(alpha: 0.16) : const Color(0xFFFF2D6E),
        border: Border.all(color: following ? Colors.white.withValues(alpha: 0.5) : const Color(0xFFFF2D6E)),
      ),
      child: Text(tr('Follow'),
          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
    );
  }

  /// The reel's own menu: save, hide and report. Each answer is checked before
  /// anything changes on screen.
  void _openMenu(BuildContext context) {
    final post = widget.post;
    showModalBottomSheet(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            key: const ValueKey('reel-menu-save'),
            leading: Icon(_saved ? Icons.bookmark : Icons.bookmark_border),
            title: Text(_saved ? tr('Unsave post') : tr('Save post')),
            onTap: () {
              Navigator.pop(c);
              _saveReel(!_saved);
            },
          ),
          /* The owner's own reel: the site's own manage flag decides, and delete goes through the
             same route the feed's post menu uses rather than a second path of the app's invention. */
          if (isTrue(post['manage_post'])) ...[
            /* the caption is editable after publishing: POST feed/post/edit {id, message}. The
               site keeps every field the body leaves out, so only the caption is sent. */
            ListTile(
              key: const ValueKey('reel-menu-edit'),
              leading: const Icon(Icons.edit_outlined),
              title: Text(tr('Edit caption')),
              onTap: () {
                Navigator.pop(c);
                _editReel(context);
              },
            ),
            ListTile(
              key: const ValueKey('reel-menu-delete'),
              leading: const Icon(Icons.delete_outline),
              title: Text(tr('Delete post')),
              onTap: () {
                Navigator.pop(c);
                _deleteReel(context);
              },
            ),
          ] else
            ListTile(
              key: const ValueKey('reel-menu-hide'),
              leading: const Icon(Icons.visibility_off_outlined),
              title: Text(tr('Hide post')),
              onTap: () {
                Navigator.pop(c);
                _hideReel();
              },
            ),
          ListTile(
            key: const ValueKey('reel-menu-report'),
            leading: const Icon(Icons.flag_outlined),
            title: Text(tr('Report')),
            onTap: () {
              Navigator.pop(c);
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                builder: (_) => DraggableScrollableSheet(
                  expand: false,
                  initialChildSize: 0.75,
                  minChildSize: 0.5,
                  maxChildSize: 0.95,
                  builder: (_, controller) => ReportContentModal(
                      id: '${post['post_id']}', handle: 'post'),
                ),
              );
            },
          ),
        ]),
      ),
    );
  }

  /// Editing the reel's caption: POST feed/post/edit {id, message}, proven against the live site
  /// (a reel published as 227 answered 200 «تم تحديث المنشور» and the new text read back).
  /// A refused or unconfirmed save keeps the old caption and says so.
  Future<void> _editReel(BuildContext context) async {
    final id = '${widget.post['post_id'] ?? ''}';
    if (id.isEmpty) return;
    final controller = TextEditingController(
        text: (_captionEdit ?? '${widget.post['text_plain'] ?? ''}'));
    final next = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Edit caption')),
        content: TextField(
          key: const ValueKey('reel_edit_caption'),
          controller: controller,
          maxLines: 4,
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
          FilledButton(
            key: const ValueKey('reel_edit_save'),
            onPressed: () => Navigator.pop(c, controller.text.trim()),
            child: Text(tr('Save')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (next == null || !mounted) return;
    if (next == (_captionEdit ?? '${widget.post['text_plain'] ?? ''}')) return;
    try {
      final r = await sendAPIRequest('feed/post/edit',
          method: 'POST', body: {'id': id, 'message': next});
      if (!mounted) return;
      if (r['statusCode'] == 200) {
        setState(() => _captionEdit = next);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(tr('Caption updated'))));
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(refusalText(r))));
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('Not confirmed. Check before trying again.'))));
    }
  }

  /// Deleting the reel he owns: the site's confirm first, then the site's own delete route, and the
  /// screen closes only when the site said it went. A reel that is still there must not look gone.
  Future<void> _deleteReel(BuildContext context) async {
    final id = '${widget.post['post_id'] ?? ''}';
    if (id.isEmpty) return;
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
    var ok = false;
    try {
      final r = await sendAPIRequest('feed/post/delete', method: 'POST', body: {'id': id});
      /* the site answers 200 and puts its verdict in the body's status, so a 200 alone is not a
         delete: the same rule the live screens follow */
      final body = r['body'];
      final refused = body is Map && body['status'] != null && '${body['status']}'.toLowerCase() != 'success' && '${body['status']}' != '1' && '${body['status']}' != '200';
      ok = r['statusCode'] == 200 && !refused;
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    if (ok) {
      /* this screen is a plain State, so the container is read from the context rather than a ref */
      final container = ProviderScope.containerOf(context, listen: false);
      container.read(feedProvider.notifier).removePost(id);
      container.invalidate(profileProvider);
      if (context.mounted) Navigator.of(context).maybePop();
    } else {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('Could not delete the post'))));
    }
  }

  static const String _notConfirmed =
      'Not confirmed. The site did not answer clearly. Check before trying again.';

  Future<void> _saveReel(bool want) async {
    final post = widget.post;
    try {
      final r = await _reelMenuRequest('feed/post/save',
          {'post_id': '${post['post_id']}', 'save': want ? 1 : 0});
      final ok =
          r['statusCode'] == 200 && isTrue(r['body']?['data']?['i_save']) == want;
      if (!mounted) return;
      if (ok) {
        setState(() => _saved = want);
      } else {
        showSnack(context, tr(_notConfirmed));
      }
    } catch (_) {
      if (mounted) showSnack(context, tr(_notConfirmed));
    }
  }

  Future<void> _hideReel() async {
    final post = widget.post;
    try {
      final r = await _reelMenuRequest(
          'feed/post/hide', {'post_id': '${post['post_id']}'});
      final ok =
          r['statusCode'] == 200 && isTrue(r['body']?['data']?['hidden']);
      if (!mounted) return;
      showSnack(context, tr(ok ? 'Post hidden' : _notConfirmed));
    } catch (_) {
      if (mounted) showSnack(context, tr(_notConfirmed));
    }
  }

  void _close() {
    final nav = Navigator.of(context);
    if (nav.canPop()) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final c = _c;
    /* a controller can report initialised before it has a frame size; a zero-sized video is
       drawn as nothing at all, which is the black box he sees on the first moment of a reel.
       Until there is a real size the poster (or the placeholder) stands in for it. */
    final ready = c != null &&
        c.value.isInitialized &&
        c.value.size.width > 0 &&
        c.value.size.height > 0;
    final thumb = (postMedia(post)?['thumbnail'] ?? '').toString();
    final text = _captionEdit ?? (post['text_plain'] ?? '').toString();
    final author = (post['post_author_name'] ?? '').toString();
    final username = post['user_name']?.toString();
    return Stack(fit: StackFit.expand, children: [
      GestureDetector(
        onTap: _tap,
        /* default double-tap reaction is Like, same as on photos; it never removes a reaction.
           The burst starts where the finger landed, not in the middle of the picture. */
        onDoubleTapDown: (d) => _burstAt = d.globalPosition,
        onDoubleTap: () {
          final wasReacted = _reacted;
          if (!_reacted) _setReaction('like');
          showLikeBurst(context, _burstAt,
              size: 130,
              reacting: wasReacted || _reacted,
              miniHearts: 6,
              icon: reactionFace(_reaction ?? 'like', 130,
                  play: true,
                  fallback: const Icon(Icons.thumb_up, size: 130, color: Colors.white)));
        },
        child: Container(
          color: Colors.black,
          child: ready
              ? FittedBox(
                  fit: BoxFit.cover,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(
                      width: c.value.size.width,
                      height: c.value.size.height,
                      child: VideoPlayer(c)),
                )
              : (thumb.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: thumb,
                      memCacheWidth: 1080,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) =>
                          const ColoredBox(color: Colors.black))
                  : const DecoratedBox(
                      decoration: BoxDecoration(
                          gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFF1B2A2F), Color(0xFF05080A)])),
                      child: SizedBox.expand(
                          child: Icon(Icons.play_circle_outline,
                              color: Colors.white24, size: 72)))),
        ),
      ),
      if (!ready && !_failed && widget.active && widget.visible)
        const Center(child: CircularProgressIndicator(color: Colors.white)),
      if (_failed)
        Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr('Could not play this video'),
                style: const TextStyle(color: Colors.white)),
            const SizedBox(height: 8),
            OutlinedButton(
              key: const Key('reel_retry'),
              style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white70)),
              onPressed: () {
                _c?.dispose();
                _c = null;
                _init();
              },
              child: Text(tr('Retry'),
                  style: const TextStyle(color: Colors.white)),
            ),
          ]),
        ),
      if (ready && !c.value.isPlaying && _userPaused)
        const IgnorePointer(
            child: Center(
                child: Icon(Icons.play_arrow_rounded,
                    color: Colors.white70, size: 96))),
      /* top row: who posted, when, the reel menu and a close button */
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: Container(
          padding: EdgeInsets.fromLTRB(
              12, 10 + MediaQuery.paddingOf(context).top, 4, 22),
          decoration: const BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black54, Colors.transparent])),
          child: Row(children: [
            const Spacer(),
            IconButton(
              key: const ValueKey('reel_menu'),
              tooltip: tr('More'),
              icon: const Icon(Icons.more_horiz, color: Colors.white),
              onPressed: () => _openMenu(context),
            ),
            IconButton(
              key: const ValueKey('reel_close'),
              tooltip: tr('Close'),
              icon: const Icon(Icons.close, color: Colors.white),
              onPressed: _close,
            ),
          ]),
        ),
      ),
      /* bottom scrim: caption, then the music line */
      Positioned(
        left: 0,
        right: 72,
        bottom: 0,
        child: Container(
          padding: EdgeInsets.fromLTRB(
              16, 40, 8, 28 + MediaQuery.paddingOf(context).bottom),
          decoration: const BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Colors.black54, Colors.transparent])),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                /* the reference's account row: photo, handle, and the follow pill */
                GestureDetector(
                  onTap: username == null || username.isEmpty ? null : () => _openProfile(username),
                  child: Row(children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundImage: CachedNetworkImageProvider(
                        post['post_author_picture']?.toString() ?? '',
                        maxWidth: 192),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(username == null || username.isEmpty ? author : username,
                        key: const ValueKey('reel_author_handle'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
                  ),
                  if (isTrue(post['post_author_verified'])) ...[
                    const SizedBox(width: 4),
                    const Icon(Icons.verified, color: Color(0xFF4FA3FF), size: 14),
                  ],
                  if (_friendship != 'me' && _friendship.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    GestureDetector(
                      key: const ValueKey('reel_follow'),
                      onTap: _followBusy ? null : _toggleFollow,
                      child: _followPill(),
                    ),
                  ],
                ]),
                ),
                const SizedBox(height: 8),
                if (text.isNotEmpty)
                  GestureDetector(
                    onTap: () => setState(() => _captionOpen = !_captionOpen),
                    child: Text(text,
                        key: const ValueKey('reel_caption'),
                        maxLines: _captionOpen ? 8 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white)),
                  ),
                if (text.isNotEmpty && !_captionOpen)
                  GestureDetector(
                    onTap: () => setState(() => _captionOpen = true),
                    child: Text(tr('... more'),
                        key: const ValueKey('reel_caption_more'),
                        style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ),
              ]),
        ),
      ),
      /* action rail. Landscape leaves only a few hundred pixels of height, and the fixed
         bottom offset used to push this column up past the top edge: the buttons floated into
         the middle of the screen and the top ones were clipped. When the height is tight the
         rail is anchored between the top row and the progress bar and scaled down to the room
         that is left, so it sits where it belongs and no button is ever lost. */
      Positioned(
        right: _compactRail(context) ? 6 : 10,
        /* the author row owns the top of the frame: in landscape the rail starts below it
           (its height plus the safe area) so the two never sit on top of each other */
        top: _compactRail(context)
            ? MediaQuery.paddingOf(context).top + 76
            : null,
        bottom: _compactRail(context)
            ? MediaQuery.paddingOf(context).bottom + 12
            : 40 + MediaQuery.paddingOf(context).bottom,
        child: _RailFit(
            compact: _compactRail(context),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          /* the reference's rail, in its order: heart, comment, send, save. Play/pause and the
             sound toggle are not rail buttons there, and the picture already pauses on a tap. */
          _rail(_reacted ? Icons.favorite : Icons.favorite_border, '$_count',
              _toggleLike,
              onTapAt: _toggleLikeFromButton,
              color: _reacted ? const Color(0xFFFF2D6E) : Colors.white,
              key: const ValueKey('reel-like'),
              onLabel:
                  _count > 0 ? () => showReactorsSheet(context, post) : null,
              lead: _reacted
                  ? reactionFace(_reaction ?? 'like', 34,
                      fallback: Icon(reactionVisuals(_reaction).$1,
                          size: 32, color: reactionVisuals(_reaction).$3))
                  : null,
              onLong: _openStrip),
          _rail(Icons.mode_comment_outlined, '$_comments', () {
            showCommentsSheet(context, post['post_id'].toString(),
                totalComments: int.tryParse('${post['comments'] ?? ''}'),
                onPosted: () {
              if (mounted) setState(() => _comments += 1);
            });
          }, key: const ValueKey('reel-comment')),
          _rail(Icons.send_outlined, '${post['shares'] ?? 0}',
              () => sharePostFlow(context, post['post_id'].toString()),
              key: const ValueKey('reel-share')),
          _rail(_saved ? Icons.bookmark : Icons.bookmark_border, '',
              () => _saveReel(!_saved),
              color: _saved ? const Color(0xFFFFC542) : Colors.white,
              key: const ValueKey('reel-save')),
        ])),
      ),
      if (ready)
        Positioned(
          left: 0,
          right: 0,
          bottom: MediaQuery.paddingOf(context).bottom,
          child: VideoProgressIndicator(c,
              allowScrubbing: true,
              padding: EdgeInsets.zero,
              colors: const VideoProgressColors(
                  playedColor: Colors.white,
                  bufferedColor: Colors.white24,
                  backgroundColor: Colors.white10)),
        ),
      if (_midrollCfg != null &&
          !_midrollDone &&
          widget.midrollAd != null &&
          ready)
        ReelMidrollAd(
          reel: c,
          config: _midrollCfg!,
          ad: widget.midrollAd!,
          placement: 'reels',
          onAdStarted: () => widget.onMidrollShown?.call(widget.midrollAd!),
          onReelPause: () => c.pause(),
          onReelResume: () {
            if (_on && !_userPaused) c.play();
          },
          onFinished: () {
            if (mounted) setState(() => _midrollDone = true);
          },
        ),
    ]);
  }
}

/// True when the screen is too short for the reel's action rail to sit at a fixed bottom offset.
bool _compactRail(BuildContext context) => MediaQuery.sizeOf(context).height < 560;

/// Scales a reel overlay down to the space it has instead of letting it overflow the frame.
class _RailFit extends StatelessWidget {
  const _RailFit({required this.compact, required this.child});
  final bool compact;
  final Widget child;

  @override
  Widget build(BuildContext context) => compact
      ? FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: child,
        )
      : child;
}

/// One reel-shaped slide that opens a room that is on air: the cover fills the frame, the host and
/// the viewer count sit on it, and a red LIVE chip says what it is before anyone taps.
class LiveSlide extends StatelessWidget {
  const LiveSlide({
    super.key,
    required this.room,
    required this.onOpen,
    this.others = 0,
    this.active = true,
  });

  /// True while this tile is the one on screen: the only one that holds a watching connection.
  final bool active;

  final LiveRoom room;
  final VoidCallback onOpen;

  /// How many more rooms are on air behind this one; 0 hides the line.
  final int others;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const Key('reel_live_slide'),
      behavior: HitTestBehavior.opaque,
      onTap: onOpen,
      child: Stack(fit: StackFit.expand, children: [
        /* the room's own stream, running: a live tile with a play button reads as a recording */
        LivePreviewTile(postId: room.postId, cover: room.cover, active: active),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.black45, Colors.transparent, Colors.black87],
              stops: [0, 0.45, 1],
            ),
          ),
        ),
        PositionedDirectional(
          top: 10,
          start: 10,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            /* the site's own badge: a red pill, a blinking white dot, then مباشر */
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFFE2C55),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const _BlinkDot(),
                const SizedBox(width: 6),
                Text(tr('LIVE'),
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2)),
              ]),
            ),
            if (others > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text('+${_arabicDigits(others)}',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700)),
              ),
            ],
          ]),
        ),
        PositionedDirectional(
          start: 16,
          end: 16,
          bottom: 96,
          child: Row(children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: Colors.white24,
              backgroundImage: room.hostPicture.isNotEmpty
                  ? CachedNetworkImageProvider(room.hostPicture)
                  : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(children: [
                    Flexible(
                      child: Text(room.hostName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w700)),
                    ),
                    if (room.hostVerified) ...[
                      const SizedBox(width: 4),
                      const VerifiedMarks(
                          verified: true, size: 13, color: Colors.white),
                    ],
                  ]),
                  const SizedBox(height: 4),
                  Row(children: [
                    const Icon(Icons.visibility, size: 13, color: Colors.white70),
                    const SizedBox(width: 4),
                    Text(_arabicDigits(room.viewers),
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 12)),
                    if (room.title.isNotEmpty) ...[
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(room.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12)),
                      ),
                    ],
                  ]),
                ],
              ),
            ),
          ]),
        ),
        PositionedDirectional(
          start: 16,
          end: 16,
          bottom: 40,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.icon(
              key: const Key('reel_live_watch'),
              onPressed: onOpen,
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFE53935),
                  foregroundColor: Colors.white),
              icon: const Icon(Icons.play_arrow_rounded, size: 20),
              label: Text(tr('Watch now')),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Eastern Arabic numerals, so a count reads the way the rest of the app prints numbers.
String _arabicDigits(int n) {
  const western = '0123456789';
  const eastern = '٠١٢٣٤٥٦٧٨٩';
  return '$n'.split('').map((c) {
    final i = western.indexOf(c);
    return i < 0 ? c : eastern[i];
  }).join();
}

/// The site's badge dot: six pixels of white, breathing on a 1.4 s cycle.
class _BlinkDot extends StatefulWidget {
  const _BlinkDot();

  @override
  State<_BlinkDot> createState() => _BlinkDotState();
}

class _BlinkDotState extends State<_BlinkDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween<double>(begin: 1, end: 0.25).animate(_c),
        child: Container(
          width: 6,
          height: 6,
          decoration: const BoxDecoration(
              color: Colors.white, shape: BoxShape.circle),
        ),
      );
}
