import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../utilities/ad_billing.dart';
import '../utilities/reel_midroll.dart';
import 'ad_card.dart' show openAdTarget, adCta;
import 'ad_video.dart';
import 'post_engagement.dart'
    show apiReactOutcome, postStateReader, ReactOutcome, readReactionTruth, sharePostFlow, showCommentsSheet;
import '../utilities/functions.dart';

/// Facebook-style in-stream ad for one reel page (M46). Driven by the reel's
/// own controller value: a 3s "ad in N" pill leads up to the trigger, then the
/// reel is paused and muted (via [onReelPause]) and the ad runs for at most
/// config.adDuration seconds with a skip button after config.skipAfterEffective.
/// Dismissing (played out or skipped) resumes the reel where it stopped
/// ([onReelResume]) and leaves a short CTA banner. One impression is billed
/// when the ad actually becomes visible, one click on a real CTA tap - the
/// same discipline as the full-screen slots. Anything failing degrades to
/// "no ad", never to a stuck overlay.
class ReelMidrollAd extends StatefulWidget {
  /// The reel page controller (a ValueListenable of VideoPlayerValue).
  final ValueListenable<VideoPlayerValue> reel;
  final ReelMidrollConfig config;
  final Map ad;
  final VoidCallback onReelPause;
  final VoidCallback onReelResume;
  final VoidCallback onFinished;

  /// Fired once when the ad phase actually starts (the session marks the campaign shown here).
  final VoidCallback? onAdStarted;

  /// Billing placement the site records ('reels'). Null means display only.
  final String? placement;

  const ReelMidrollAd({
    super.key,
    required this.reel,
    required this.config,
    required this.ad,
    required this.onReelPause,
    required this.onReelResume,
    required this.onFinished,
    this.onAdStarted,
    this.placement,
  });

  @override
  State<ReelMidrollAd> createState() => ReelMidrollAdState();
}

enum MidrollPhase { armed, ad, banner, gone }

class ReelMidrollAdState extends State<ReelMidrollAd> {
  MidrollPhase _phase = MidrollPhase.armed;
  int _countdown = 0; /* pill value while within 3s of the trigger; 0 = hidden */
  int _adElapsed = 0;
  bool _impressionSent = false;
  Timer? _adTicker;
  Timer? _bannerTimer;
  late final int _trigger;

  /* A reel ad promoted from a real post carries that post's own likes, comments and share, so the
     rail shows the post's real numbers. A plain campaign creative carries none of that, and the
     rail is not drawn at all rather than showing invented zeros. */
  int _likes = 0;
  int _comments = 0;
  bool _iLike = false;
  bool _reactBusy = false;

  String get _campaignId => (widget.ad['campaign_id'] ?? '').toString();

  int get _postId => (widget.ad['post_id'] as num?)?.toInt() ?? 0;

  @override
  void initState() {
    super.initState();
    _trigger = widget.config.triggerFor(widget.reel.value.duration.inSeconds);
    widget.reel.addListener(_onTick);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onTick()); /* catch a reel already past the trigger */
  }

  @override
  void dispose() {
    widget.reel.removeListener(_onTick);
    _adTicker?.cancel();
    _bannerTimer?.cancel();
    super.dispose();
  }

  void _onTick() {
    if (_phase != MidrollPhase.armed) return;
    final pos = widget.reel.value.position.inSeconds;
    if (pos >= _trigger) {
      _startAd();
    } else {
      final int left = _trigger - pos;
      final int pill = left <= 3 ? left : 0;
      if (pill != _countdown) setState(() => _countdown = pill);
    }
  }

  void _startAd() {
    if (_phase != MidrollPhase.armed) return;
    setState(() => _phase = MidrollPhase.ad);
    widget.onAdStarted?.call();
    widget.onReelPause();
    _loadEngagement();
    if (!_impressionSent && widget.placement != null && _campaignId.isNotEmpty) {
      _impressionSent = true;
      billAdImpression(campaignId: _campaignId, placement: widget.placement!, eventId: newAdEventId());
    }
    _adTicker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _adElapsed = t.tick);
      if (t.tick >= widget.config.adDuration) _endAd();
    });
  }

  void _endAd() {
    if (_phase != MidrollPhase.ad) return;
    _adTicker?.cancel();
    widget.onReelResume();
    setState(() => _phase = MidrollPhase.banner);
    _bannerTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      setState(() => _phase = MidrollPhase.gone);
      widget.onFinished();
    });
  }

  bool get _skippable => _adElapsed >= widget.config.skipAfterEffective;

  /// The promoted post's own numbers, read when the ad phase starts. A campaign with no post
  /// behind it reads nothing and draws nothing.
  Future<void> _loadEngagement() async {
    final id = _postId;
    if (id <= 0) return;
    Map<String, dynamic>? p;
    try {
      p = await postStateReader('$id');
    } catch (_) {
      p = null;
    }
    if (!mounted || p == null) return;
    setState(() {
      _likes = int.tryParse('${p!['reactions_total_count'] ?? 0}') ?? 0;
      _comments = int.tryParse('${p['comments'] ?? 0}') ?? 0;
      _iLike = p['i_react'] == true;
    });
  }

  Future<void> _toggleLike() async {
    final id = _postId;
    if (id <= 0 || _reactBusy) return;
    final was = _iLike;
    setState(() {
      _reactBusy = true;
      _iLike = !was;
      _likes = _likes + (was ? -1 : 1);
      if (_likes < 0) _likes = 0;
    });
    final outcome = await apiReactOutcome('$id', remove: was);
    if (!mounted) return;
    /* an unknown outcome means the server may or may not hold it: read the truth instead of guessing */
    if (outcome == ReactOutcome.unknown) {
      final truth = await readReactionTruth('$id');
      if (!mounted) return;
      if (truth != null) {
        setState(() {
          _iLike = truth.reacted;
          _likes = truth.count;
        });
      }
    }
    if (mounted) setState(() => _reactBusy = false);
  }

  Future<void> _openComments() async {
    final id = _postId;
    if (id <= 0) return;
    /* the sheet is modal and does not return a future, so the count is refreshed from the sheet's own
       posted callback rather than from a timer */
    showCommentsSheet(context, '$id', totalComments: _comments, onPosted: _loadEngagement);
  }

  Future<void> _share() async {
    final id = _postId;
    if (id <= 0) return;
    await sharePostFlow(context, '$id');
  }

  Widget _engAction({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    int? count,
    Color color = Colors.white,
  }) =>
      GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: color, size: 30, semanticLabel: label),
          if (count != null) ...[
            const SizedBox(height: 2),
            Text('$count',
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ]),
      );

  /// The end-side rail, only for an ad that is a promoted post.
  Widget _engagementRail() => SafeArea(
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(end: 12, bottom: 56),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _engAction(
                key: const Key('midroll_like'),
                icon: _iLike ? Icons.favorite : Icons.favorite_border,
                color: _iLike ? const Color(0xFFFF3B30) : Colors.white,
                label: _iLike ? tr('Unlike') : tr('Like'),
                count: _likes,
                onTap: _toggleLike,
              ),
              const SizedBox(height: 16),
              _engAction(
                key: const Key('midroll_comment'),
                icon: Icons.mode_comment_outlined,
                label: tr('Comment'),
                count: _comments,
                onTap: _openComments,
              ),
              const SizedBox(height: 16),
              _engAction(
                key: const Key('midroll_share'),
                icon: Icons.share_outlined,
                label: tr('Share'),
                onTap: _share,
              ),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (_phase == MidrollPhase.gone) return const SizedBox.shrink();
    final image = (widget.ad['image'] ?? '').toString();
    final video = (widget.ad['video'] ?? '').toString();
    final cta = adCta(widget.ad);
    final tap = (widget.ad['url'] ?? '').toString().isEmpty
        ? null
        : () {
            if (widget.placement != null && _campaignId.isNotEmpty) {
              billAdClick(campaignId: _campaignId, eventId: newAdEventId());
            }
            openAdTarget(widget.ad, context);
          };
    return Stack(fit: StackFit.expand, children: [
      if (_phase == MidrollPhase.ad) ...[
        Container(color: Colors.black),
        if (video.isNotEmpty)
          AdVideo(key: ValueKey('midroll-video-$video'), url: video, active: true)
        else if (image.isNotEmpty)
          CachedNetworkImage(
              key: const Key('midroll_still_image'),
              imageUrl: image,
              fit: BoxFit.contain /* full creative, letterboxed */,
              errorWidget: (_, __, ___) => siteImageFallback())
        else
          /* a campaign with no playable video is still a campaign the site approved for reels: an
             image post-backed or text campaign runs as a timed still for the same ad_duration, with
             the same countdown, skip and billing, instead of being silently dropped */
          _StillCreative(key: const Key('midroll_still_text'), ad: widget.ad),
        SafeArea(
          child: Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: _skippable
                  ? FilledButton.tonalIcon(
                      key: const Key('midroll_skip'),
                      onPressed: _endAd,
                      icon: const Icon(Icons.skip_next, size: 18),
                      label: Text(tr('Skip Ad')),
                    )
                  : Container(
                      key: const Key('midroll_skip_countdown'),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(14)),
                      child: Text('${widget.config.skipAfterEffective - _adElapsed}s',
                          style: const TextStyle(color: Colors.white70, fontSize: 12)),
                    ),
            ),
          ),
        ),
        if (_postId > 0) _engagementRail(),
        SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Expanded(
                  child: Text(cleanServerText((widget.ad['title'] ?? '').toString()),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                ),
                if (cta.isNotEmpty && tap != null)
                  FilledButton.tonal(key: const Key('midroll_cta'), onPressed: tap, child: Text(cta)),
              ]),
            ),
          ),
        ),
      ] else if (_phase == MidrollPhase.banner) ...[
        /* the reel has resumed; a short CTA banner stays tappable */
        IgnorePointer(
          ignoring: false,
          child: SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Container(
                  key: const Key('midroll_banner'),
                  decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(tr('Sponsored'), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                    const SizedBox(width: 10),
                    if (cta.isNotEmpty && tap != null)
                      FilledButton.tonal(
                          key: const Key('midroll_banner_cta'), onPressed: tap, child: Text(cta)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ] else if (_countdown > 0) ...[
        /* armed and within 3s of the trigger: the "ad in N" pill */
        IgnorePointer(
          child: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Container(
                  key: const Key('midroll_countdown'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(14)),
                  child: Text(tr('ad_in', args: ['$_countdown']),
                      style: const TextStyle(color: Colors.white70, fontSize: 12)),
                ),
              ),
            ),
          ),
        ),
      ],
    ]);
  }
}

/// The still fallback for a reel ad whose creative is text (or an image that did not load):
/// the advertiser's line and body on a dark card, sized like a reel creative.
class _StillCreative extends StatelessWidget {
  final Map ad;
  const _StillCreative({super.key, required this.ad});

  @override
  Widget build(BuildContext context) {
    final body = (ad['text'] ?? ad['description'] ?? '').toString();
    final advertiser = (ad['advertiser_name'] ?? '').toString();
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (advertiser.isNotEmpty) ...[
              Text(advertiser,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
            ],
            if (body.isNotEmpty)
              Text(body,
                  textAlign: TextAlign.center,
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 17, height: 1.35)),
          ]),
        ),
      ),
    );
  }
}
