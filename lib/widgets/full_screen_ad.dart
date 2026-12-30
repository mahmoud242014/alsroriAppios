import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../utilities/ad_billing.dart';
import 'ad_card.dart' show openAdTarget, adCta, adBody;
import 'ad_video.dart';
import '../utilities/functions.dart';

/// Full-screen sponsored page used inside the Reels pager and the Stories viewer.
/// With a [placement] ('stories' or 'reels') and a real campaign_id the page bills through
/// the site's own routes: one impression the first time the page is actually on screen
/// (never on an off-screen build, never twice for one page), one click per real CTA tap.
/// A null placement (offline fixtures, previews) or a fixture ad bills nothing.
class FullScreenAd extends StatefulWidget {
  final Map ad;
  final VoidCallback? onTap;
  final VoidCallback? onClose; // stories show a close/skip control
  final Widget Function(String url)? imageBuilder;

  /// False while the page is not the one on screen (the video pauses, no impression is billed).
  final bool active;

  /// Billing placement the site records ('stories' | 'reels'). Null means display only.
  final String? placement;

  /// The words on the one call to action. A story ad says «اعرف أكتر» on the site, whatever the
  /// campaign's own CTA field holds; left null, the campaign's CTA (or the app's own wording) is used.
  final String? ctaLabel;

  const FullScreenAd({super.key, required this.ad, this.onTap, this.onClose, this.imageBuilder, this.active = true, this.placement, this.ctaLabel});

  @override
  State<FullScreenAd> createState() => _FullScreenAdState();
}

class _FullScreenAdState extends State<FullScreenAd> {
  bool _impressionSent = false;
  bool _videoFailed = false; /* AdVideo gave up after its retry */
  bool _posterFailed = false; /* the poster image failed to load */

  String get _campaignId => (widget.ad['campaign_id'] ?? '').toString();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeBillImpression());
  }

  @override
  void didUpdateWidget(covariant FullScreenAd oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _maybeBillImpression();
  }

  void _maybeBillImpression() {
    if (_impressionSent || !mounted || !widget.active) return;
    final placement = widget.placement;
    if (placement == null || _campaignId.isEmpty) return;
    _impressionSent = true;
    billAdImpression(campaignId: _campaignId, placement: placement, eventId: newAdEventId());
  }

  void _billClick() {
    final placement = widget.placement;
    if (placement == null || _campaignId.isEmpty) return;
    billAdClick(campaignId: _campaignId, eventId: newAdEventId());
  }

  @override
  Widget build(BuildContext context) {
    final ad = widget.ad;
    final image = (ad['image'] ?? '').toString();
    final video = (ad['video'] ?? '').toString();
    final cta = widget.ctaLabel ?? adCta(ad);
    final rawTap = widget.onTap ?? ((ad['url'] ?? '').toString().isEmpty ? null : () => openAdTarget(ad, context));
    final tap = rawTap == null
        ? null
        : () {
            _billClick();
            rawTap();
          };
    return Container(
      key: const Key('full_screen_ad'),
      color: Colors.black,
      child: Stack(fit: StackFit.expand, children: [
        if (image.isNotEmpty && !_posterFailed)
          widget.imageBuilder != null
              ? widget.imageBuilder!(image)
              : CachedNetworkImage(
                  imageUrl: image,
                  fit: BoxFit.contain, /* full creative, letterboxed */
                  errorWidget: (context, url, error) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && !_posterFailed) setState(() => _posterFailed = true);
                    });
                    return const SizedBox.shrink();
                  },
                ),
        if (video.isNotEmpty && !_videoFailed)
          AdVideo(
            key: ValueKey('ad-video-$video'),
            url: video,
            active: widget.active,
            onFailed: () {
              if (mounted) setState(() => _videoFailed = true);
            },
          ),
        /* M46: never leave a featureless black page - when neither the poster
           nor the video can show, present the ad as text + CTA instead. */
        if ((video.isNotEmpty && _videoFailed || video.isEmpty) && (image.isEmpty || _posterFailed))
          Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.play_circle_outline, color: Colors.white54, size: 56),
                const SizedBox(height: 16),
                Text(cleanServerText(ad['title']),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                if (adBody(ad).isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(adBody(ad),
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70, fontSize: 14)),
                ],
                if (cta.isNotEmpty && tap != null) ...[
                  const SizedBox(height: 16),
                  FilledButton(key: const Key('ad_fallback_cta'), onPressed: tap, child: Text(cta)),
                ],
              ]),
            ),
          ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x99000000), Color(0x00000000), Color(0x00000000), Color(0xCC000000)],
              stops: [0, .25, .55, 1],
            ),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                  child: Text(tr('Sponsored'), style: const TextStyle(color: Colors.white, fontSize: 12)),
                ),
                const Spacer(),
                if (widget.onClose != null)
                  IconButton(
                    key: const Key('ad_close'),
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: widget.onClose,
                  ),
              ]),
              const Spacer(),
              Text(cleanServerText(ad['advertiser_name']),
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(cleanServerText(ad['title']),
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 15)),
              if (cta.isNotEmpty && tap != null) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(key: const Key('ad_cta'), onPressed: tap, child: Text(cta)),
                ),
              ],
              const SizedBox(height: 56),
            ]),
          ),
        ),
      ]),
    );
  }
}
