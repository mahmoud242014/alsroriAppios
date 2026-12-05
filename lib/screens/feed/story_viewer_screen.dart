import 'dart:async';
import 'dart:math' show max;

import 'package:video_player/video_player.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderSubscription;

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';

// Import App Files
import 'story_viewers_sheet.dart';
import '../../utilities/feed_slots.dart';
import '../../providers/feed_provider.dart';
import '../../utilities/functions.dart';
import '../../widgets/full_screen_ad.dart';
import '../../widgets/reaction_strip.dart' show reactionFace;
import '../../widgets/story_reply_box.dart';
import 'feed_screen.dart' show reactionVisuals;

/// POST feed/story/react {media_id, story_id?, reaction}. Replaceable in tests.
Future<Map<String, dynamic>> Function(String, Map<String, dynamic>) storyReactor =
    (path, body) => sendAPIRequest(path, method: 'POST', body: body);

/// The site's reaction set, in site order.
const storyReactionTypes = ['like', 'love', 'haha', 'yay', 'wow', 'sad', 'angry'];

/// Deletes one of the viewer's own story media items. Replaceable in tests.
/// How long a story delete may take before its outcome is treated as unknown.
Duration storyDeleteTimeout = const Duration(seconds: 20);

/// POST feed/story/delete {media_id}; the server re-checks ownership.
Future<Map<String, dynamic>> Function(int mediaId) storyDeleteApi =
    (mediaId) => sendAPIRequest('feed/story/delete', method: 'POST', body: {'media_id': mediaId});

/// Fullscreen dark story viewer.
///
/// Navigation model (mirrors the Facebook mobile app):
/// - horizontal swipe moves between authors;
/// - tap right/left edges moves to next/previous item of the same author;
/// - photos auto-advance after 5 seconds; progress bars on top show position;
/// - moving past the last item of an author advances to the next author,
///   going back from the first item returns to the previous author;
/// - music payload of an item shows as a bottom badge (audio playback lands
///   with the write-side milestone; read contract already carries it).
@RoutePage()
class StoryViewerScreen extends StatefulWidget {
  static const routeName = '/story-viewer';

  final int initialGroup;
  final List<dynamic> groups;

  /// Tray/viewer page to open at, when the caller already knows the page (the tray splices
  /// the sponsored group in at index 1, so its tile index is the page index). Null means
  /// derive the page from [initialGroup].
  final int? initialPage;

  const StoryViewerScreen({super.key, required this.initialGroup, required this.groups, this.initialPage});

  @override
  State<StoryViewerScreen> createState() => _StoryViewerScreenState();
}

class _StoryViewerScreenState extends State<StoryViewerScreen> {
  late final PageController _pageController;
  late int _currentGroup;
  List<Map> _ads = const [];
  ProviderSubscription<List<Map>>? _adsSub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ads = adsForContext(context, storiesAdsProvider);
    /* the placement fetch lands after the first frame: subscribe once so late ads still appear */
    _adsSub ??= listenPlacementAds(context, storiesAdsProvider, (ads) {
      if (mounted) setState(() => _ads = ads);
    });
  }

  int get _pageCount => storySlotCount(widget.groups.length, _ads.length);

  @override
  void initState() {
    super.initState();
    _ads = adsForContext(context, storiesAdsProvider);
    final start = widget.initialPage ??
        storyPageForGroup(widget.initialGroup, widget.groups.length, _ads.length);
    _currentGroup = start;
    _pageController = PageController(initialPage: start);
  }

  @override
  void dispose() {
    _adsSub?.close();
    _pageController.dispose();
    super.dispose();
  }

  void _nextAuthor() {
    if (_currentGroup < _pageCount - 1) {
      _pageController.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  void _previousAuthor() {
    if (_currentGroup > 0) {
      _pageController.previousPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: false,
      body: PageView.builder(
        controller: _pageController,
        itemCount: _pageCount,
        onPageChanged: (i) => setState(() => _currentGroup = i),
        itemBuilder: (context, index) {
          final slot = storySlotAt(index, widget.groups.length, _ads.length);
          if (slot.isAd) {
            return _StoryAdPage(
              key: ValueKey('story-ad-${slot.index}'),
              ad: _ads[slot.index % _ads.length],
              current: index == _currentGroup,
              onFinished: _nextAuthor,
            );
          }
          return _StoryGroupPage(
            group: widget.groups[slot.index],
            onFinished: _nextAuthor,
            onBack: _previousAuthor,
          );
        },
      ),
    );
  }
}

class _StoryGroupPage extends StatefulWidget {
  final dynamic group;
  final VoidCallback onFinished;
  final VoidCallback onBack;

  const _StoryGroupPage({required this.group, required this.onFinished, required this.onBack});

  @override
  State<_StoryGroupPage> createState() => _StoryGroupPageState();
}

class _StoryGroupPageState extends State<_StoryGroupPage> {
  static const _photoDuration = Duration(seconds: 5);

  int _index = 0;
  Timer? _timer;
  bool _replyOn = false;
  double get _replyH => _replyOn ? 64 : 0;
  VideoPlayerController? _vc;
  bool _videoReady = false;
  bool _videoEnded = false;
  double _videoProgress = 0;
  final Map<int, String> _picked = {};
  final Map<int, String> _inFlight = {};

  List<dynamic> get _items => List<dynamic>.from(widget.group['items'] ?? []);

  /* POST feed/story/react. The pick shows only after a definitive 200/success;
     a 400 shows the site's message; an unknown outcome changes nothing and
     never auto-resends (the viewer taps again). */
  Future<void> _react(int mediaId, int storyId, String type) async {
    if (_inFlight.containsKey(mediaId)) return;
    _inFlight[mediaId] = type;
    String? msg;
    var ok = false;
    try {
      final r = await storyReactor('feed/story/react', {
        'media_id': mediaId,
        if (storyId > 0) 'story_id': storyId,
        'reaction': type,
      });
      final b = r['body'];
      if (r['statusCode'] == 200 && b is Map && b['status'] == 'success') {
        ok = true;
      } else if (b is Map && b['message'] != null) {
        msg = b['message'].toString();
      } else {
        msg = tr('Something went wrong');
      }
    } catch (_) {
      msg = tr('Check your connection and try again');
    }
    _inFlight.remove(mediaId);
    if (!mounted) return;
    setState(() {
      if (ok) _picked[mediaId] = type;
    });
    if (msg != null) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    final c = _vc;
    _vc = null;
    c?.dispose().catchError((_) {});
    super.dispose();
  }

  void _stopVideo() {
    final c = _vc;
    _vc = null;
    c?.dispose().catchError((_) {});
    _videoReady = false;
    _videoEnded = false;
    _videoProgress = 0;
  }

  void _onVideoTick() {
    final c = _vc;
    if (c == null || !mounted) return;
    final v = c.value;
    if (!v.isInitialized) return;
    final d = v.duration.inMilliseconds;
    final p = d > 0 ? v.position.inMilliseconds / d : 0.0;
    if ((p - _videoProgress).abs() >= 0.01) {
      setState(() => _videoProgress = p.clamp(0.0, 1.0));
    }
    if (!_videoEnded && d > 0 && v.position >= v.duration) {
      _videoEnded = true;
      _next(); /* a finished video story advances like a finished photo */
    }
  }

  Future<void> _startVideo(String url) async {
    _stopVideo();
    final c = VideoPlayerController.networkUrl(Uri.parse(url));
    _vc = c;
    try {
      await c.initialize().timeout(const Duration(seconds: 10));
      if (!mounted || _vc != c) {
        if (_vc != c) await c.dispose();
        return;
      }
      c.addListener(_onVideoTick);
      setState(() => _videoReady = true);
      await c.play(); /* stories play with sound, like the site */
    } catch (_) {
      if (!mounted || _vc != c) return;
      /* an unplayable video story must not hang on black: fall back to the
         photo cadence so the viewer still advances */
      _stopVideo();
      _timer = Timer(_photoDuration, _next);
    }
  }

  void _startTimer() {
    _timer?.cancel();
    final item = _items.isNotEmpty ? _items[_index] : null;
    if (item != null && item['type'] == 'photo') {
      _stopVideo();
      _timer = Timer(_photoDuration, _next);
    } else if (item != null &&
        item['type'] == 'video' &&
        (item['src']?.toString() ?? '').isNotEmpty) {
      _startVideo(item['src'].toString());
    } else {
      _stopVideo();
    }
  }

  void _next() {
    if (_index < _items.length - 1) {
      setState(() => _index += 1);
      _startTimer();
    } else {
      widget.onFinished();
    }
  }

  Future<void> _confirmDelete(int mediaId) async {
    _timer?.cancel();
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Delete story?')),
        content: Text(tr('This story item will be deleted for everyone.')),
        actions: [
          TextButton(key: const Key('story_delete_cancel'), onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          TextButton(key: const Key('story_delete_confirm'), onPressed: () => Navigator.pop(c, true), child: Text(tr('Delete'))),
        ],
      ),
    );
    if (yes != true || !mounted) {
      if (mounted) _startTimer();
      return;
    }
    /* Grounded contract (feed_ctrl_now.php feedStoryDelete): success is HTTP 200, status "success" and
       data {deleted: true, media_id: <the id asked>}. The API's own rejections are 400/401/403/404 with status
       "error". The handler unlinks the file before it deletes the rows, so a failure part way can leave the
       item in place; anything that is not a grounded success or rejection is UNKNOWN. A 404 carrying the API
       error shape whose message is exactly the handler's "Story not found" (NoDataException
       defaults to 404 and apiError maps it to HTTP 404, includes/exceptions.php + apis/php/utils/functions.php):
       the item is absent on the server, so it is dropped locally. That is NOT proof this request removed it.
       Any other 404 (another message, a localized message, a proxy or route miss) stays UNKNOWN: fail closed. */
    var ok = false, rejected = false, notFound = false;
    try {
      final r = await storyDeleteApi(mediaId).timeout(storyDeleteTimeout);
      final code = r['statusCode'];
      final b = r['body'];
      final st = b is Map ? b['status'] : null;
      final d = b is Map ? b['data'] : null;
      ok = code == 200 && st == 'success' && d is Map && d['deleted'] == true && d['media_id']?.toString() == mediaId.toString();
      notFound = code == 404 && st == 'error' && b is Map && b['message'] == 'Story not found';
      rejected = !notFound && code is int && const [400, 401, 403].contains(code) && st == 'error';
    } catch (_) {}
    if (!mounted) return;
    if (!ok && !notFound) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(rejected
              ? tr('Could not delete the story. Try again.')
              : tr('Not confirmed as deleted. Check your story before deleting again.'))));
      _startTimer();
      return;
    }
    if (notFound) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Story not found. It may already be deleted.'))));
    }
    final left = _items..removeAt(_index);
    widget.group['items'] = left;
    if (left.isEmpty) {
      widget.onFinished();
      return;
    }
    setState(() => _index = _index >= left.length ? left.length - 1 : _index);
    _startTimer();
  }

  void _previous() {
    if (_index > 0) {
      setState(() => _index -= 1);
      _startTimer();
    } else {
      widget.onBack();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) {
      return Center(child: Text(tr('No items'), style: TextStyle(color: Colors.white54)));
    }
    final item = _items[_index];
    final caption = item['linkText']?.toString() ?? '';
    final audioTitle = item['audio_title']?.toString() ?? '';
    final audioArtist = item['audio_artist']?.toString() ?? '';
    final hasAudio = (item['audio']?.toString() ?? '').isNotEmpty;

    final isMe = widget.group['is_me'] == true;
    final viewsCount = item['views_count'] is int ? item['views_count'] as int : 0;
    final mediaId = item['media_id'] is int ? item['media_id'] as int : int.tryParse('${item['media_id']}') ?? 0;
    final storyId = int.tryParse('${item['story_id'] ?? widget.group['story_id'] ?? 0}') ?? 0;

    return GestureDetector(
      onTapUp: (details) {
        final width = MediaQuery.of(context).size.width;
        if (details.globalPosition.dx < width / 3) {
          _previous();
        } else {
          _next();
        }
      },
      onVerticalDragEnd: isMe && mediaId > 0
          ? (details) {
              final velocity = details.primaryVelocity ?? 0;
              /* swipe up opens the viewers sheet, swipe down closes the viewer */
              if (velocity < -300) {
                _timer?.cancel();
                _vc?.pause();
                showStoryViewersSheet(context, mediaId).then((_) {
                  if (_vc != null) {
                    _vc?.play();
                  } else {
                    _startTimer();
                  }
                });
              } else if (velocity > 300) {
                Navigator.of(context).maybePop();
              }
            }
          : null,
      onLongPressStart: (_) {
        _timer?.cancel();
        _vc?.pause();
      },
      onLongPressEnd: (_) {
        if (_vc != null) {
          _vc?.play();
        } else {
          _startTimer();
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          /* media */
          if (item['type'] == 'video')
            Container(
              color: Colors.black,
              alignment: Alignment.center,
              child: _videoReady && _vc != null
                  ? AspectRatio(
                      aspectRatio:
                          _vc!.value.aspectRatio > 0 ? _vc!.value.aspectRatio : 9 / 16,
                      child: VideoPlayer(_vc!),
                    )
                  : const Center(
                      child: SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(
                              color: Colors.white70, strokeWidth: 2))),
            )
          else
            InteractiveViewer(
              child: CachedNetworkImage(
                imageUrl: fullImageUrl(item['src']?.toString() ?? ''),
                fit: BoxFit.contain,
                placeholder: (_, __) => const Center(child: CircularProgressIndicator()),
                errorWidget: (_, __, ___) => const Icon(Icons.broken_image, color: Colors.white54, size: 64),
              ),
            ),

          /* progress bars */
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                children: [
                  for (var i = 0; i < _items.length; i++)
                    Expanded(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        height: 3,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(2),
                          color: i < _index ? Colors.white : Colors.white30,
                        ),
                        /* the current video item fills with playback position */
                        child: i == _index
                            ? LayoutBuilder(
                                builder: (context, bc) => Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: Container(
                                    width: bc.maxWidth *
                                        (_items[_index]['type'] == 'video' ? _videoProgress : 1.0),
                                    height: 3,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(2),
                                      color: Colors.white70,
                                    ),
                                  ),
                                ),
                              )
                            : null,
                      ),
                    ),
                ],
                ),
              ),
            ),
          ),

          /* author header */
          Positioned(
            top: 12,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(top: 12, left: 8, right: 8),
                child: Row(
                children: [
                  CircleAvatar(
                      radius: 18,
                      backgroundImage: CachedNetworkImageProvider(widget.group['photo'] ?? '',
                          maxWidth: 192)), /* decode at avatar size, not at the photo's full size */
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.group['name'] ?? '',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (isMe && mediaId > 0)
                    IconButton(
                      key: const Key('story_delete'),
                      tooltip: tr('Delete'),
                      icon: const Icon(Icons.delete_outline, color: Colors.white),
                      onPressed: () => _confirmDelete(mediaId),
                    ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ],
                  ),
                ),
              ),
            ),

          /* own-story view count: tappable, opens the viewers sheet */
          if (isMe && mediaId > 0)
            Positioned(
              right: 12,
              bottom: 24,
              child: SafeArea(
                child: GestureDetector(
                  onTap: () {
                    _timer?.cancel();
                    showStoryViewersSheet(context, mediaId).then((_) => _startTimer());
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.remove_red_eye, color: Colors.white70, size: 15),
                        const SizedBox(width: 5),
                        Text('$viewsCount', style: const TextStyle(color: Colors.white, fontSize: 13)),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          /* caption + music badge */
          if (caption.isNotEmpty || hasAudio)
            Positioned(
              left: 0,
              right: 0,
              bottom: (!isMe && mediaId > 0) ? _replyH : 0,
              child: SafeArea(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Colors.black87, Colors.transparent],
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (hasAudio)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.music_note, color: Colors.white, size: 16),
                              const SizedBox(width: 6),
                              Text(
                                [audioTitle, audioArtist].where((s) => s.isNotEmpty).join(' - '),
                                style: const TextStyle(color: Colors.white, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      if (caption.isNotEmpty)
                        Text(caption, style: const TextStyle(color: Colors.white, fontSize: 15)),
                    ],
                  ),
                ),
              ),
            ),

          /* someone else's story: the site's reaction set, bottom right (after the caption so it is tappable) */
          if (!isMe && mediaId > 0)
            Positioned(
              right: 12,
              bottom: ((caption.isNotEmpty || hasAudio) ? 96 : 24) + _replyH,
              child: SafeArea(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final type in storyReactionTypes)
                        Container(
                          key: _picked[mediaId] == type
                              ? Key('story_react_picked_$type')
                              : null,
                          decoration: _picked[mediaId] == type
                              ? const BoxDecoration(
                                  color: Colors.white24, shape: BoxShape.circle)
                              : null,
                          child: IconButton(
                            key: Key('story_react_$type'),
                            visualDensity: VisualDensity.compact,
                            tooltip: reactionVisuals(type).$2,
                            onPressed: () => _react(mediaId, storyId, type),
                            icon: reactionFace(type, 22,
                                fallback: Icon(reactionVisuals(type).$1,
                                    size: 22, color: reactionVisuals(type).$3)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),

          /* reply to the story owner: other people's stories only; sits above the keyboard or the floating dock */
          if (!isMe && mediaId > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: max(MediaQuery.viewInsetsOf(context).bottom, MediaQuery.paddingOf(context).bottom),
              child: StoryReplyBox(
                key: ValueKey('story_reply_$mediaId'),
                mediaId: mediaId,
                storyId: storyId,
                onEnabled: (on) {
                  if (mounted && on != _replyOn) setState(() => _replyOn = on);
                },
                onFocusChanged: (f) {
                  if (f) {
                    _timer?.cancel();
                    _vc?.pause();
                  } else if (_vc != null) {
                    _vc?.play();
                  } else {
                    _startTimer();
                  }
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// Sponsored story page: shows for 5 seconds, then moves on. Skippable with the close control.
class _StoryAdPage extends StatefulWidget {
  final Map ad;
  final bool current; // this page is the one the pager shows
  final VoidCallback onFinished;
  const _StoryAdPage({super.key, required this.ad, required this.onFinished, this.current = true});

  @override
  State<_StoryAdPage> createState() => _StoryAdPageState();
}

/// The 5 s auto-advance timer is unchanged: it starts when the page is built and keeps running
/// even while another route covers the viewer (existing behavior, not redesigned). Only the ad
/// VIDEO follows visibility: it plays while this is the current page and no route is on top.
class _StoryAdPageState extends State<_StoryAdPage> {
  Timer? _timer;
  Animation<double>? _sec;
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 5), widget.onFinished);
  }

  bool _computeCovered() => !(ModalRoute.of(context)?.isCurrent ?? true);

  void _secStatus(AnimationStatus st) {
    final c = _computeCovered();
    if (c != _covered && mounted) setState(() => _covered = c);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sec?.removeStatusListener(_secStatus);
    _sec = ModalRoute.of(context)?.secondaryAnimation;
    _sec?.addStatusListener(_secStatus);
    _covered = _computeCovered();
  }

  @override
  void dispose() {
    _sec?.removeStatusListener(_secStatus);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FullScreenAd(ad: widget.ad, onClose: widget.onFinished, active: widget.current && !_covered, placement: 'stories');
}
