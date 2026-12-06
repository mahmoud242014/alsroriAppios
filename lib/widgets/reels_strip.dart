import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../screens/feed/reels_screen.dart' show ReelsScreen;
import '../utilities/functions.dart';
import 'post_engagement.dart' show postMedia;

/// GET feed/posts?filter=reel, the same route the reels player uses.
/// Replaceable in tests.
Future<Map<String, dynamic>> Function() reelsStripFetcher =
    () => sendAPIRequest('feed/posts', queryParameters: {'filter': 'reel'});

/// The first page of reels, cached for the strip. A failed load is an empty
/// strip, never an error row in the middle of the feed.
final reelsStripProvider = FutureProvider<List<Map>>((ref) async {
  try {
    final r = await reelsStripFetcher();
    final body = r['body'];
    if (r['statusCode'] == 200 && body is Map) {
      return [
        for (final e in (body['data'] as List? ?? const []))
          if (e is Map && e['post_type'] == 'reel') e
      ];
    }
  } catch (_) {}
  return const [];
});

/// The thumbnail a reel card shows: the media thumbnail the reels player also
/// falls back to. Empty when the post has no media.
String reelCardThumb(Map post) {
  final media = postMedia(post);
  return (media?['thumbnail'] ?? '').toString();
}

/// What the card prints in its corner: the view count when the post carries
/// one. The site sends no per-reel length, so no duration is invented.
String reelCardBadge(Map post) {
  final formatted = '${post['views_formatted'] ?? ''}'.trim();
  if (formatted.isNotEmpty) return formatted;
  final raw = '${post['views'] ?? ''}'.trim();
  return raw;
}

/// The Reels section inside the news feed: a header row and a horizontal row
/// of vertical 9:16 preview cards. Tapping a card opens the reels player on
/// that reel.
class ReelsStrip extends ConsumerWidget {
  final double cardWidth;
  const ReelsStrip({super.key, this.cardWidth = 116});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reels = ref.watch(reelsStripProvider);
    final items = reels.asData?.value ?? const <Map>[];
    if (items.isEmpty) return const SizedBox.shrink();
    final height = cardWidth * 16 / 9;
    return Column(
      key: const Key('reels_strip'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 8),
          child: Row(children: [
            const Icon(Icons.movie_creation_outlined, size: 20),
            const SizedBox(width: 8),
            Text(tr('Reels'),
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ]),
        ),
        SizedBox(
          height: height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final post = items[i];
              final thumb = reelCardThumb(post);
              final badge = reelCardBadge(post);
              return GestureDetector(
                key: ValueKey('reel_card-${post['post_id']}'),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) =>
                        ReelsScreen(startPostId: '${post['post_id']}'))),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: cardWidth,
                    height: height,
                    child: Stack(fit: StackFit.expand, children: [
                      if (thumb.isEmpty)
                        const DecoratedBox(
                            decoration: BoxDecoration(
                                gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                  Color(0xFF1B2A2F),
                                  Color(0xFF05080A)
                                ])),
                            child: Icon(Icons.play_circle_outline,
                                color: Colors.white24, size: 40))
                      else
                        CachedNetworkImage(
                            imageUrl: thumb,
                            fit: BoxFit.cover,
                            memCacheWidth: 360),
                      const DecoratedBox(
                          decoration: BoxDecoration(
                              gradient: LinearGradient(
                                  begin: Alignment.bottomCenter,
                                  end: Alignment.center,
                                  colors: [
                            Colors.black54,
                            Colors.transparent
                          ]))),
                      if (badge.isNotEmpty)
                        PositionedDirectional(
                          start: 6,
                          bottom: 6,
                          child: Row(children: [
                            const Icon(Icons.play_arrow_rounded,
                                size: 14, color: Colors.white),
                            const SizedBox(width: 2),
                            Text(badge,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600)),
                          ]),
                        ),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
      ],
    );
  }
}
