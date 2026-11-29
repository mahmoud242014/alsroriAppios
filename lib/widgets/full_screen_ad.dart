import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'ad_card.dart' show openAdTarget, adCta;
import 'ad_video.dart';

/// Full-screen sponsored page used inside the Reels pager and the Stories viewer.
/// Display only: no view or click is reported (billing stays off).
class FullScreenAd extends StatelessWidget {
  final Map ad;
  final VoidCallback? onTap;
  final VoidCallback? onClose; // stories show a close/skip control
  final Widget Function(String url)? imageBuilder;

  /// False while the page is not the one on screen (the video pauses).
  final bool active;

  const FullScreenAd({super.key, required this.ad, this.onTap, this.onClose, this.imageBuilder, this.active = true});

  @override
  Widget build(BuildContext context) {
    final image = (ad['image'] ?? '').toString();
    final video = (ad['video'] ?? '').toString();
    final cta = adCta(ad);
    final tap = onTap ?? ((ad['url'] ?? '').toString().isEmpty ? null : () => openAdTarget(ad, context));
    return Container(
      key: const Key('full_screen_ad'),
      color: Colors.black,
      child: Stack(fit: StackFit.expand, children: [
        if (image.isNotEmpty)
          imageBuilder != null
              ? imageBuilder!(image)
              : CachedNetworkImage(imageUrl: image, fit: BoxFit.cover),
        if (video.isNotEmpty) AdVideo(key: ValueKey('ad-video-$video'), url: video, active: active),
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
                if (onClose != null)
                  IconButton(
                    key: const Key('ad_close'),
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: onClose,
                  ),
              ]),
              const Spacer(),
              Text((ad['advertiser_name'] ?? '').toString(),
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text((ad['title'] ?? '').toString(),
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
