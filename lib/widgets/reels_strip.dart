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

/// The first page of reels, cached for the section. A failed load is an empty
/// section, never an error row in the middle of the feed.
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

/// The Reels section inside the news feed: a header row and portrait cards in
/// one horizontal row that scrolls sideways, the way reels are browsed. Tapping
/// a card opens the reels player on that reel.
///
/// The cards are a fixed width and taller than they are wide; [maxCards] keeps
/// a single section from becoming an endless row, and anything past it sits
/// behind one row that opens the player.
class ReelsStrip extends ConsumerWidget {
  /// How many reels show as cards in the row before the rest sit behind one row.
  final int maxCards;
  const ReelsStrip({super.key, this.maxCards = 8});

  /// One card in the row: a fixed portrait width, so several sit side by side.
  static const double _cardWidth = 150;

  /// Taller than wide, the shape a reel cover is shot in.
  static const double _portrait = 16 / 9;
  static const double _cardHeight = _cardWidth * _portrait;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reels = ref.watch(reelsStripProvider);
    final items = reels.asData?.value ?? const <Map>[];
    if (items.isEmpty) return const SizedBox.shrink();
    final shown = items.take(maxCards).toList();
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
          height: ReelsStrip._cardHeight,
          child: ListView.separated(
            key: const Key('reels_strip_row'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 0),
            itemCount: shown.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) => SizedBox(
              width: ReelsStrip._cardWidth,
              child: _ReelCard(post: shown[i]),
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (items.length > shown.length)
          InkWell(
            key: const Key('reels_strip_see_all'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => ReelsScreen(
                    startPostId: '${items[shown.length]['post_id']}'))),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 2, 16, 10),
              child: Row(children: [
                Text(tr('See all reels'),
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right, size: 18),
              ]),
            ),
          ),
        const SizedBox(height: 6),
      ],
    );
  }
}

/// One reel card in the row: the cover, the view badge and a play mark, sized
/// taller than it is wide so the section reads as reels rather than a photo row.
class _ReelCard extends StatelessWidget {
  final Map post;
  const _ReelCard({required this.post});

  @override
  Widget build(BuildContext context) {
    final thumb = reelCardThumb(post);
    final badge = reelCardBadge(post);
    return GestureDetector(
      key: ValueKey('reel_card-${post['post_id']}'),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ReelsScreen(startPostId: '${post['post_id']}'))),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(fit: StackFit.expand, children: [
          if (thumb.isEmpty)
            const DecoratedBox(
                decoration: BoxDecoration(
                    gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF1B2A2F), Color(0xFF05080A)])),
                child: Icon(Icons.play_circle_outline,
                    color: Colors.white24, size: 40))
          else
            CachedNetworkImage(
                imageUrl: thumb,
                fit: BoxFit.cover,
                memCacheWidth: 720,
                /* a reel whose picture is slow or gone keeps the room's own backdrop instead of a
                   black rectangle with a play button on it */
                placeholder: (_, __) => const DecoratedBox(
                    decoration: BoxDecoration(
                        gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xFF1B2A2F), Color(0xFF05080A)]))),
                errorWidget: (_, __, ___) => const DecoratedBox(
                    decoration: BoxDecoration(
                        gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xFF1B2A2F), Color(0xFF05080A)])))),
          const DecoratedBox(
              decoration: BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.center,
                      colors: [Colors.black54, Colors.transparent]))),
          const Center(
            child:
                Icon(Icons.play_circle_fill, color: Colors.white70, size: 52),
          ),
          if (badge.isNotEmpty)
            PositionedDirectional(
              start: 10,
              bottom: 10,
              child: Row(children: [
                const Icon(Icons.play_arrow_rounded,
                    size: 15, color: Colors.white),
                const SizedBox(width: 3),
                Text(badge,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
              ]),
            ),
        ]),
      ),
    );
  }
}
