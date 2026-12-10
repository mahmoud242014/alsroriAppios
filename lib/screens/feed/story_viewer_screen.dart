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
import '../../widgets/family_badge.dart';
import '../../widgets/full_screen_ad.dart';
import '../../widgets/reaction_strip.dart' show reactionFace;
import '../../widgets/story_reply_box.dart';
import '../../widgets/story_chrome.dart' show StoryHeader, StoryBottomBar, FloatingReactions, storyTimeLabel;
import '../../widgets/music_card.dart';
import '../../widgets/music_track.dart';
import '../../widgets/story_music.dart';
import 'feed_screen.dart' show reactionVisuals, storyAdsToSplice, storyGroupsUnique;

/// POST feed/story/react {media_id, story_id?, reaction}. Replaceable in tests.
Future<Map<String, dynamic>> Function(String, Map<String, dynamic>) storyReactor =
    (path, body) => sendAPIRequest(path, method: 'POST', body: body);

/// The site's reaction set, in site order.
const storyReactionTypes = ['like', 'love', 'haha', 'yay', 'wow', 'sad', 'angry'];

/// A count the site may send as an int, a number or a string, whichever field name it used.
int storyCountOf(Map item, List<String> keys) {
  for (final k in keys) {
    final v = item[k];
    if (v is int) return v;
    if (v is num) return v.toInt();
    final n = int.tryParse('$v');
    if (n != null) return n;
  }
  return 0;
}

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
/* ---- ad stories ---------------------------------------------------------------------------
   The site's /feed/stories returns sponsored groups beside real ones. A group is an ad when it
   carries is_ad/is_ads true, or when its id is "ad_<campaign>". Its group story_id is the CAMPAIGN
   id, not a story, and its items carry is_ad true with story_id null. A real story item has no
   is_ad key at all, so every test below is == true, never a falsy test.
   The site has no supported route for viewing, deleting or replying to an ad, so no story call is
   ever made for an ad id: the ad is shown as an ad and nothing else. Whether story ads stay at all
   is still open, so the whole presentation sits behind one switch. */

/// One switch for the ad-story presentation. Off: ad groups are dropped from the viewer and real
/// stories are untouched.
bool storyAdsEnabled = true;

bool isAdStoryGroup(Map g) =>
    g['is_ad'] == true || g['is_ads'] == true || '${g['id'] ?? ''}'.startsWith('ad_');

bool isAdStoryItem(Map it) => it['is_ad'] == true;

/// The campaign an ad group belongs to: the group's story_id is the campaign id, so it is matched
/// against the placement ads the app already holds (they carry the target and the call to action).
Map? adCampaignForGroup(List<Map> ads, Map group) {
  final id = '${group['campaign_id'] ?? group['story_id'] ?? ''}';
  if (id.isEmpty) return null;
  for (final a in ads) {
    final cid = '${a['campaign_id'] ?? a['id'] ?? ''}';
    if (cid.isNotEmpty && cid == id) return a;
  }
  return null;
}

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
    _ads = storyAdsToSplice(widget.groups, adsForContext(context, storiesAdsProvider));
    /* the placement fetch lands after the first frame: subscribe once so late ads still appear */
    _adsSub ??= listenPlacementAds(context, storiesAdsProvider, (ads) {
      if (mounted) setState(() => _ads = storyAdsToSplice(widget.groups, ads));
    });
  }

  /* the groups the pager walks: with the switch off an ad group never reaches the story chrome */
  List<dynamic> get _groups => storyAdsEnabled
      ? storyGroupsUnique(widget.groups)
      : widget.groups.where((g) => !(g is Map && isAdStoryGroup(g))).toList();

  int get _pageCount => storySlotCount(_groups.length, _ads.length);

  @override
  void initState() {
    super.initState();
    _ads = storyAdsToSplice(widget.groups, adsForContext(context, storiesAdsProvider));
    final start = widget.initialPage ??
        storyPageForGroup(widget.initialGroup.clamp(0, _groups.isEmpty ? 0 : _groups.length - 1),
            _groups.length, _ads.length);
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
          final slot = storySlotAt(index, _groups.length, _ads.length);
          if (slot.isAd) {
            return _StoryAdPage(
              key: ValueKey('story-ad-${slot.index}'),
              ad: _ads[slot.index % _ads.length],
              current: index == _currentGroup,
              onFinished: _nextAuthor,
            );
          }
          return _StoryGroupPage(
            group: _groups[slot.index],
            ads: _ads,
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
  final List<Map> ads;
  final VoidCallback onFinished;
  final VoidCallback onBack;

  const _StoryGroupPage({required this.group, required this.ads, required this.onFinished, required this.onBack});

  @override
  State<_StoryGroupPage> createState() => _StoryGroupPageState();
}

class _StoryGroupPageState extends State<_StoryGroupPage> {
  /* the real number of viewers, per media id, as the viewers route reports it: the payload's own
     count was missing on his story, so the pill read 0 while the sheet listed two people */
  final Map<int, int> _viewersCount = {};
  /* media ids whose real count has been asked for, so opening the viewer asks once per item */
  final Set<int> _countAsked = {};

  /* His highlights showed 0 until he opened the viewers sheet, because the count only arrived with
     the sheet. The owner's count is now read as soon as the item is on screen, so the number is
     right without opening anything. */
  void _primeViewerCount(int mediaId) {
    if (mediaId <= 0) return;
    if (_viewersCount.containsKey(mediaId)) return;
    if (!_countAsked.add(mediaId)) return;
    storyViewersFetcher(mediaId).then((r) {
      if (!mounted || r['statusCode'] != 200) return;
      final list = List<dynamic>.from(r['body']?['data'] ?? const []);
      setState(() => _viewersCount[mediaId] = list.length);
    }).catchError((_) {});
  }
  static const _photoDuration = Duration(seconds: 5);

  /* a caller can name the story to open first (a reaction notification points at one story
     inside a highlight); 0 when it does not */
  late int _index = _startIndex();

  int _startIndex() {
    final raw = widget.group is Map ? (widget.group as Map)['start_index'] : null;
    final at = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}') ?? 0;
    final n = _items.length;
    if (n == 0) return 0;
    return at.clamp(0, n - 1);
  }

  Timer? _timer;
  VideoPlayerController? _vc;
  /* the story's own track: one player for the whole viewer, so the header chip, the song
     view and the sound under the slide are one thing and can never run twice */
  final StoryMusicAudio _music = StoryMusicAudio();
  bool _videoReady = false;
  bool _videoEnded = false;
  double _videoProgress = 0;
  final Map<int, String> _picked = {};
  final Map<int, String> _inFlight = {};
  bool _muted = false;
  /* the floating burst: a counter the chrome watches, so tapping the same reaction twice plays twice */
  int _burst = 0;
  String _burstType = 'love';
  bool _replyEnabled = false;
  bool _replyOpen = false;

  List<dynamic> get _items => List<dynamic>.from(widget.group['items'] ?? []);

  /* an ad group: no story timer, no story video, no story chrome and no story call */
  bool get _isAd => widget.group is Map && isAdStoryGroup(widget.group as Map);

  /* POST feed/story/react. The pick shows only after a definitive 200/success;
     a 400 shows the site's message; an unknown outcome changes nothing and
     never auto-resends (the viewer taps again). */
  Future<void> _react(int mediaId, int storyId, String type) async {
    /* an ad has no reaction route: never send its id to feed/story/react */
    if (_isAd || mediaId <= 0) return;
    if (_inFlight.containsKey(mediaId)) return;
    _inFlight[mediaId] = type;
    /* the burst plays on the tap; the highlight still waits for the site's answer */
    setState(() {
      _burst++;
      _burstType = type;
    });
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
    if (_isAd) return;
    _startTimer();
    /* the chip's equaliser and the song view's control follow the one player */
    _music.playing.addListener(_onMusicState);
    storyReplyEnabled().then((on) {
      if (mounted && on != _replyEnabled) setState(() => _replyEnabled = on);
    });
  }

  void _onMusicState() {
    if (mounted) setState(() {});
  }

  /* Mute is real for every story that has sound: a video's own audio, and now the track a
     photo story carries, which starts on its own. It silences whichever one is playing. */
  void _toggleMute() {
    setState(() => _muted = !_muted);
    _vc?.setVolume(_muted ? 0 : 1);
    _music.setMuted(_muted);
  }

  void _openReply() {
    if (!_replyEnabled) return;
    _timer?.cancel();
    _vc?.pause();
    _music.pause();
    setState(() => _replyOpen = true);
  }

  void _closeReply() {
    if (!_replyOpen) return;
    setState(() => _replyOpen = false);
    _music.resume();
    if (_vc != null) {
      _vc?.play();
    } else {
      _startTimer();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _music.playing.removeListener(_onMusicState);
    final c = _vc;
    _vc = null;
    c?.dispose().catchError((_) {});
    _music.dispose();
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
    final u = videoUri(url);
    if (u == null) {
      /* nothing playable: the photo cadence carries the story on rather than hanging on black */
      _timer = Timer(_photoDuration, _next);
      return;
    }
    final c = VideoPlayerController.networkUrl(u);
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
    _syncMusic();
  }

  /// The track of the slide that is showing, if it carries one.
  MusicTrack? get _track => MusicTrack.ofItem(_items.isNotEmpty ? _items[_index] : null);

  /* A video slide brings its own sound, so the story's track never plays over it. */
  bool get _musicAllowed => !_isAd && _items.isNotEmpty && _items[_index]['type'] != 'video';

  /// Points the player at the showing slide. Called on every slide change, so the track of a
  /// slide the viewer has left stops and the next slide's starts from its beginning.
  void _syncMusic() {
    if (_isAd) return;
    final t = _track;
    _music.start((_musicAllowed && t != null && t.playable) ? t.audioUrl : '');
  }

  /// A tap on the track: the song view when it has audio, the provider when it is only a link.
  void _tapMusic() {
    final t = _track;
    if (t == null) return;
    openStoryMusic(context, t, onSongView: _openSongSheet);
  }

  Future<void> _openSongSheet() async {
    final t = _track;
    if (t == null) return;
    /* the slide stays put while the song view is open: the track keeps playing, and the
       control in the sheet drives this same player */
    _timer?.cancel();
    await showStorySongSheet(
      context,
      track: t,
      playing: _music.playing,
      onTogglePlay: () {
        if (_music.playing.value) {
          _music.pause();
        } else {
          _music.resume();
        }
      },
    );
    if (!mounted) return;
    _startTimer();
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
    /* an ad has no delete route: never send its id to feed/story/delete */
    if (_isAd || mediaId <= 0) return;
    _timer?.cancel();
    _music.pause();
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
      if (mounted) {
        _music.resume();
        _startTimer();
      }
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
    if (_isAd) {
      /* the ad's own page: label, title and one call to action. No reply pill, no quick
         reactions, no delete, no viewer sheet and no "now" label, because none of those exist
         for an ad on the site. */
      return _AdStoryGroupPage(
          group: widget.group as Map, ads: widget.ads, onFinished: widget.onFinished);
    }
    if (_items.isEmpty) {
      return Center(child: Text(tr('No items'), style: TextStyle(color: Colors.white54)));
    }
    final item = _items[_index];
    /* the site's caption is HTML text: decode it, or an entity reaches the screen as characters */
    final caption = decodeHtmlEntities(item['linkText']?.toString() ?? '');

    final isMe = widget.group['is_me'] == true;
    final mediaId = item['media_id'] is int ? item['media_id'] as int : int.tryParse('${item['media_id']}') ?? 0;
    if (isMe) _primeViewerCount(mediaId);
    final viewsCount = _viewersCount[mediaId] ??
        storyCountOf(item, const ['views_count', 'views', 'viewers_count', 'viewer_count']);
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
                _music.pause();
                showStoryViewersSheet(context, mediaId, onCount: (n) {
                  if (mounted && n != _viewersCount[mediaId]) {
                    setState(() => _viewersCount[mediaId] = n);
                  }
                }).then((_) {
                  _music.resume();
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
        _music.pause();
      },
      onLongPressEnd: (_) {
        _music.resume();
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

          /* the track where the site stored it, as fractions of the frame */
          if (_track != null && _track!.hasPosition)
            Positioned.fill(
              child: LayoutBuilder(builder: (context, box) {
                const w = 170.0, h = 38.0;
                final left = (_track!.posX! * box.maxWidth - w / 2)
                    .clamp(4.0, (box.maxWidth - w - 4) < 4 ? 4.0 : box.maxWidth - w - 4);
                final top = (_track!.posY! * box.maxHeight - h / 2)
                    .clamp(4.0, (box.maxHeight - h - 4) < 4 ? 4.0 : box.maxHeight - h - 4);
                return Stack(children: [
                  Positioned(
                    left: left,
                    top: top,
                    width: w,
                    height: h,
                    child: StoryMusicChip(
                      track: _track!,
                      sticker: true,
                      playing: _music.playing.value,
                      onTap: _tapMusic,
                    ),
                  ),
                ]);
              }),
            ),

          /* progress bars at the very top, then the author, the time and the music line */
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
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
                    const SizedBox(height: 8),
                    StoryHeader(
                      avatarUrl: '',
                      avatarProvider: (widget.group['photo'] ?? '').toString().isEmpty
                          ? null
                          : CachedNetworkImageProvider(widget.group['photo'], maxWidth: 192),
                      name: decodeHtmlEntities((widget.group['name'] ?? '').toString()),
                      verified: isTrue(widget.group['user_verified']) || isTrue(item['user_verified']),
                      family: familyFlagOf(widget.group) || familyFlagOf(item),
                      timeLabel: storyTimeLabel(item['time'] ?? widget.group['time']),
                      /* the site's own sticker position wins: a story published from the site
                         carries where the author dropped the track, and the header chip would
                         ignore it. Without a stored position the chip is still the place. */
                      musicTrack: (_track != null && !_track!.hasPosition) ? _track : null,
                      musicPlaying: _music.playing.value,
                      onMusic: (_track == null || _track!.hasPosition) ? null : () => _tapMusic(),
                      muted: _muted,
                      onToggleMute: (item['type'] == 'video' || (_track?.playable ?? false)) ? _toggleMute : null,
                      onClose: () => Navigator.of(context).maybePop(),
                      trailing: isMe && mediaId > 0
                          ? IconButton(
                              key: const Key('story_delete'),
                              tooltip: tr('Delete'),
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.delete_outline, color: Colors.white),
                              onPressed: () => _confirmDelete(mediaId),
                            )
                          : null,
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
                    _music.pause();
                    showStoryViewersSheet(context, mediaId, onCount: (n) {
                      if (mounted && n != _viewersCount[mediaId]) {
                        setState(() => _viewersCount[mediaId] = n);
                      }
                    }).then((_) {
                      _music.resume();
                      _startTimer();
                    });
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
                        Text('$viewsCount',
                            key: const Key('story_views_count'),
                            style: const TextStyle(color: Colors.white, fontSize: 13)),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          /* caption */
          if (caption.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: (!isMe && mediaId > 0) ? 76 : 0,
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
                      if (caption.isNotEmpty)
                        Text(caption, style: const TextStyle(color: Colors.white, fontSize: 15)),
                    ],
                  ),
                ),
              ),
            ),

          /* a quick reaction rises over the media, then fades */
          if (_burst > 0)
            Positioned.fill(child: FloatingReactions(trigger: _burst, type: _burstType)),

          /* someone else's story: repost (the site has no route for it yet, so it stays disabled),
             the reply pill and the site's own reaction set */
          if (!isMe && mediaId > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: max(MediaQuery.viewInsetsOf(context).bottom, MediaQuery.paddingOf(context).bottom),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: StoryBottomBar(
                    onRepost: null,
                    onMessage: _replyEnabled ? _openReply : null,
                    onReact: (type) => _react(mediaId, storyId, type),
                    picked: _picked[mediaId],
                    types: storyReactionTypes,
                    face: (type) => reactionFace(type, 26,
                        fallback: Icon(reactionVisuals(type).$1,
                            size: 22, color: reactionVisuals(type).$3)),
                  ),
                ),
              ),
            ),

          /* the reply sheet the pill opens: the same switch, the same send path and event id as the
             inline box, presented over the dimmed story */
          if (!isMe && mediaId > 0 && _replyOpen)
            Positioned.fill(
              child: GestureDetector(
                key: const Key('story_reply_scrim'),
                behavior: HitTestBehavior.opaque,
                onTap: _closeReply,
                child: Container(
                  color: Colors.black54,
                  alignment: Alignment.bottomCenter,
                  padding: EdgeInsets.only(
                    bottom: max(MediaQuery.viewInsetsOf(context).bottom, MediaQuery.paddingOf(context).bottom),
                  ),
                  child: GestureDetector(
                    onTap: () {},
                    child: Container(
                      color: Colors.black87,
                      child: StoryReplyBox(
                        key: ValueKey('story_reply_$mediaId'),
                        mediaId: mediaId,
                        storyId: storyId,
                        sheet: true,
                        name: (widget.group['name'] ?? '').toString(),
                        avatarUrl: (widget.group['photo'] ?? '').toString(),
                        enabledOverride: _replyEnabled,
                        onSent: _closeReply,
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
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Sponsored story page: shows for 5 seconds, then moves on. Skippable with the close control.
/// Opens the reply sheet for a campaign ad story. A sponsored story is a campaigns row, not a
/// stories row: the site resolves the advertiser from campaign_id, so the id goes in its own field
/// and never in story_id. [resume] restarts the caller's own advance once the sheet closes.
Future<void> openAdStoryReplySheet(
  BuildContext context, {
  required String campaignId,
  required Map ad,
  required VoidCallback resume,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: StoryReplyBox(
        sheet: true,
        mediaId: 0,
        storyId: 0,
        campaignId: campaignId,
        name: (ad['advertiser_name'] ?? '').toString(),
        avatarUrl: (ad['image'] ?? '').toString(),
        enabledOverride: true,
        onSent: () => Navigator.of(ctx).maybePop(),
      ),
    ),
  ).then((_) {
    if (context.mounted) resume();
  });
}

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
    _readReplySwitch();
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

  bool _replyEnabled = false;
  bool _askedReply = false;

  /* The site switch decides whether a sponsored story can be answered at all. Read once, before
     showing the pill, so the pill is absent rather than opening an empty sheet. */
  void _readReplySwitch() {
    if (_askedReply) return;
    _askedReply = true;
    storyReplyEnabled().then((v) {
      if (mounted) setState(() => _replyEnabled = v);
    });
  }

  /* The sheet is a route on top of the viewer, so the ad's own 5 s advance is held while someone
     types and resumes when the sheet closes - the same pause a real story makes. */
  void _openReplySheet(String campaignId) {
    _timer?.cancel();
    openAdStoryReplySheet(context,
        campaignId: campaignId, ad: widget.ad, resume: () {
      if (!mounted) return;
      _timer?.cancel();
      _timer = Timer(const Duration(seconds: 5), widget.onFinished);
    });
  }

  @override
  Widget build(BuildContext context) {
    final campaignId =
        (widget.ad['campaign_id'] ?? widget.ad['id'] ?? '').toString();
    return Stack(children: [
      Positioned.fill(
        child: FullScreenAd(
            ad: widget.ad,
            onClose: widget.onFinished,
            active: widget.current && !_covered,
            placement: 'stories'),
      ),
      /* The ad's own layout leaves 56 px under its call to action, so the reply pill sits there: a
         sponsored story can be answered like any other without covering the advertiser's button.
         The campaign id goes as its own field; the site resolves the advertiser from it. */
      if (campaignId.isNotEmpty && _replyEnabled)
        PositionedDirectional(
          start: 16,
          end: 16,
          bottom: 0,
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 56,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: _AdReplyPill(onTap: () => _openReplySheet(campaignId)),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// The message pill on a campaign ad story. The page owns the sheet, so the ad's advance timer
/// can be held while the sheet is open.
class _AdReplyPill extends StatelessWidget {
  final VoidCallback onTap;
  const _AdReplyPill({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      key: const Key('ad_story_reply'),
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        side: const BorderSide(color: Colors.white54),
        backgroundColor: Colors.black38,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      ),
      icon: const Icon(Icons.chat_bubble_outline, size: 16, color: Colors.white),
      label: Text(tr('Send message'), style: const TextStyle(fontSize: 13)),
    );
  }
}

/// An ad group's page: the app's own ad presentation when the campaign is known (its label, call
/// to action and site-side billing), otherwise a neutral sponsored card built from the group's own
/// ad_title / ad_description with no call to action. A target is never invented.
class _AdStoryGroupPage extends StatelessWidget {
  final Map group;
  final List<Map> ads;
  final VoidCallback onFinished;
  const _AdStoryGroupPage({required this.group, required this.ads, required this.onFinished});

  @override
  Widget build(BuildContext context) {
    final campaign = adCampaignForGroup(ads, group);
    if (campaign != null) return _StoryAdPage(ad: campaign, onFinished: onFinished);
    return _AdStoryCard(group: group, onFinished: onFinished);
  }
}

class _AdStoryCard extends StatefulWidget {
  final Map group;
  final VoidCallback onFinished;
  const _AdStoryCard({required this.group, required this.onFinished});

  @override
  State<_AdStoryCard> createState() => _AdStoryCardState();
}

class _AdStoryCardState extends State<_AdStoryCard> {
  Timer? _timer;
  VideoPlayerController? _vc;
  bool _ready = false;
  bool _failed = false;
  bool _replyEnabled = false;
  bool _askedReply = false;

  String get _campaignId =>
      '${widget.group['campaign_id'] ?? widget.group['story_id'] ?? ''}';

  /* Same site switch as every other reply: absent pill rather than an empty sheet. */
  void _readReplySwitch() {
    if (_askedReply) return;
    _askedReply = true;
    storyReplyEnabled().then((v) {
      if (mounted) setState(() => _replyEnabled = v);
    });
  }

  void _openReplySheet() {
    _timer?.cancel();
    openAdStoryReplySheet(context,
        campaignId: _campaignId, ad: widget.group, resume: () {
      if (!mounted) return;
      /* a photo ad advances on its own timer; a video ad advances when the video ends */
      if (_vc == null) {
        _timer?.cancel();
        _timer = Timer(const Duration(seconds: 5), widget.onFinished);
      }
    });
  }

  Map get _item {
    final items = widget.group['items'];
    if (items is List && items.isNotEmpty && items.first is Map) {
      return Map<String, dynamic>.from(items.first as Map);
    }
    return const {};
  }

  @override
  void initState() {
    super.initState();
    final it = _item;
    final src = it['src']?.toString() ?? '';
    if (it['type'] == 'video' && src.isNotEmpty) {
      _startVideo(src);
    } else {
      /* a photo ad follows the story cadence; a video ad advances when it ends */
      _timer = Timer(const Duration(seconds: 5), widget.onFinished);
    }
    _readReplySwitch();
  }

  Future<void> _startVideo(String src) async {
    final u = videoUri(fullImageUrl(src));
    if (u == null) {
      setState(() => _failed = true);
      _timer = Timer(const Duration(seconds: 5), widget.onFinished);
      return;
    }
    final c = VideoPlayerController.networkUrl(u);
    _vc = c;
    try {
      await c.initialize();
      await c.setVolume(0);
      await c.play();
      if (!mounted || _vc != c) return;
      setState(() => _ready = true);
      c.addListener(() {
        final v = c.value;
        if (mounted &&
            _vc == c &&
            v.isInitialized &&
            v.duration > Duration.zero &&
            v.position >= v.duration &&
            !v.isPlaying) {
          widget.onFinished();
        }
      });
    } catch (_) {
      if (!mounted || _vc != c) return;
      /* an ad creative that will not play shows its own words, never an endless spinner on black */
      setState(() => _failed = true);
      _timer = Timer(const Duration(seconds: 5), widget.onFinished);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    final c = _vc;
    _vc = null;
    c?.dispose().catchError((_) {});
    super.dispose();
  }

  /* the sponsored bar: the label, the advertiser's own words and a close button. No reply pill,
     no reactions, no delete and no viewer count: an ad has none of those on the site. */
  Widget _bar(String title, String desc) => Container(
        key: const Key('ad_story_bar'),
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
        color: Colors.black54,
        child: Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration:
                BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4)),
            child: Text(tr('Sponsored'),
                key: const Key('ad_story_badge'),
                style: const TextStyle(
                    color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (title.isNotEmpty)
                    Text(title,
                        key: const Key('ad_story_title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14)),
                  if (desc.isNotEmpty)
                    Text(desc,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white70, fontSize: 12)),
                ]),
          ),
          if (_replyEnabled && _campaignId.isNotEmpty)
            IconButton(
                key: const Key('ad_story_reply'),
                tooltip: tr('Send message'),
                onPressed: _openReplySheet,
                icon: const Icon(Icons.chat_bubble_outline,
                    color: Colors.white, size: 20)),
          IconButton(
              key: const Key('ad_story_close'),
              onPressed: widget.onFinished,
              icon: const Icon(Icons.close, color: Colors.white)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final it = _item;
    final title = '${widget.group['ad_title'] ?? ''}'.trim();
    final desc = '${widget.group['ad_description'] ?? ''}'.trim();
    final ready = _ready && _vc != null;
    final isVideo = it['type'] == 'video';
    /* a creative that will not play, and the first frame while it loads, both show the ad's own
       words instead of a black frame with a spinner */
    if (_failed) {
      return _AdPanel(
          panelKey: const Key('ad_story_fallback'), title: title, desc: desc, loading: false);
    }
    if (isVideo && !ready) {
      return _AdPanel(
          panelKey: const Key('ad_story_loading'), title: title, desc: desc, loading: true);
    }
    final ratio = ready && _vc!.value.aspectRatio > 0 ? _vc!.value.aspectRatio : 16 / 9;
    final media = isVideo
        ? AspectRatio(aspectRatio: ratio, child: VideoPlayer(_vc!))
        : CachedNetworkImage(
            imageUrl: fullImageUrl(it['src']?.toString() ?? ''),
            fit: BoxFit.contain,
            placeholder: (_, __) => const Center(child: CircularProgressIndicator()),
            errorWidget: (_, __, ___) =>
                const Icon(Icons.broken_image, color: Colors.white54, size: 64),
          );
    if (ready && ratio > 1.05) {
      /* a landscape creative is shown whole inside its own card with the sponsored bar attached to
         it. Letterboxed full-bleed under a bar at the screen edge is what read as a broken frame. */
      return Container(
        key: const Key('ad_story_landscape'),
        color: Colors.black,
        alignment: Alignment.center,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ClipRRect(borderRadius: BorderRadius.circular(12), child: media),
          _bar(title, desc),
        ]),
      );
    }
    return Stack(fit: StackFit.expand, children: [
      Container(color: Colors.black),
      Center(child: media),
      Positioned(left: 0, right: 0, bottom: 0, child: SafeArea(top: false, child: _bar(title, desc))),
    ]);
  }
}

/// The neutral panel an ad shows while its creative loads or when it cannot play: the sponsored
/// label, the advertiser's own title and description on a dark surface, and nothing that pretends
/// to be a story.
class _AdPanel extends StatelessWidget {
  final Key panelKey;
  final String title;
  final String desc;
  final bool loading;
  const _AdPanel(
      {required this.panelKey, required this.title, required this.desc, required this.loading});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: panelKey,
      color: const Color(0xFF14161A),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4)),
          child: Text(tr('Sponsored'),
              style: const TextStyle(
                  color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(height: 14),
        if (title.isNotEmpty)
          Text(title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
        if (desc.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(desc,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 13)),
        ],
        if (loading) ...[
          const SizedBox(height: 18),
          const SizedBox(
              width: 22, height: 22, child: CircularProgressIndicator(color: Colors.white70, strokeWidth: 2)),
        ],
      ]),
    );
  }
}
