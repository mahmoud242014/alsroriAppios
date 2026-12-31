import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

typedef StoryImageBuilder = Widget Function(String url);

Widget _net(String url) => CachedNetworkImage(
      imageUrl: url,
      memCacheWidth: 540,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      errorWidget: (_, __, ___) => const ColoredBox(color: Color(0xFF3A3B3C)),
      placeholder: (_, __) => const ColoredBox(color: Color(0xFF3A3B3C)),
    );

/// The site's own ring colours for the four states a story card can be in.
///
/// A story not yet seen carries the blue ring, a seen one the grey, and a sponsored story not yet
/// seen the amber ring that marks it as an ad before it is opened. A seen ad falls back to the same
/// grey as any other seen story and keeps its own frame and badge.
const Color kStoryRingNew = Color(0xFF1877F2);
const Color kStoryRingSeen = Color(0xFF8d949e);
const Color kStoryRingAd = Color(0xFFf59e0b);

/// Whether a story group in the bar is a sponsored one. The site flags it two ways - `is_ad` or
/// `is_ads` - and an id that starts with `ad_` carries the campaign number.
bool isAdStoryGroup(Map group) =>
    group['is_ad'] == true || group['is_ads'] == true || '${group['id'] ?? ''}'.startsWith('ad_');

/// The ring a card wears: amber for an unseen ad, blue for an unseen story, grey once seen.
Color storyRingColor(Map group) {
  final seen = group['seen'] == true;
  if (seen) return kStoryRingSeen;
  return isAdStoryGroup(group) ? kStoryRingAd : kStoryRingNew;
}

/// Cover for a story group: the first photo item, else the author's picture.
String storyCoverUrl(Map group) {
  final items = group['items'];
  if (items is List) {
    for (final it in items) {
      if (it is Map && it['type'] != 'video' && (it['src'] ?? '').toString().isNotEmpty) return it['src'].toString();
    }
  }
  return (group['photo'] ?? '').toString();
}

/// Big rounded story cards (portrait, avatar ring top-start, name bottom), first card creates a story.
class StoryCardsRow extends StatelessWidget {
  final List<dynamic> groups;
  final String userPicture;
  final VoidCallback onCreate;
  final void Function(int index) onOpen;
  final StoryImageBuilder? imageBuilder;
  const StoryCardsRow({
    super.key,
    required this.groups,
    required this.userPicture,
    required this.onCreate,
    required this.onOpen,
    this.imageBuilder,
  });

  static const double cardWidth = 112;
  static const double cardHeight = 188;

  @override
  Widget build(BuildContext context) {
    final img = imageBuilder ?? _net;
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: cardHeight + 16,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 8),
        itemCount: groups.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return _CardShell(
              key: const ValueKey('story-create'),
              /* one card wide, always: the first tile is «ستوريك» with its add button, and it
                 keeps the row's own size even when it is the only tile. Stretching it across the
                 feed was a band of nothing, which is what made the strip look missing. */
              width: null,
              onTap: onCreate,
              child: Column(children: [
                Expanded(
                  flex: 3,
                  child: SizedBox(width: double.infinity, child: userPicture.isEmpty ? ColoredBox(color: scheme.surfaceContainerHighest) : img(userPicture)),
                ),
                Expanded(
                  flex: 2,
                  child: Container(
                    width: double.infinity,
                    color: scheme.surfaceContainerLow,
                    alignment: Alignment.bottomCenter,
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(tr('Your story'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  ),
                ),
              ]),
              overlay: Positioned.fill(
                child: Align(
                  alignment: const Alignment(0, 0.18),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFF5e72e4),
                      shape: BoxShape.circle,
                      border: Border.all(color: scheme.surface, width: 3),
                    ),
                    child: const Icon(Icons.add, color: Colors.white, size: 20),
                  ),
                ),
              ),
            );
          }
          final g = groups[index - 1] as Map;
          final seen = g['seen'] == true;
          final ad = isAdStoryGroup(g);
          final label = g['is_me'] == true ? tr('Your story') : ad ? tr('Sponsored') : (g['name'] ?? '').toString();
          return _CardShell(
            key: ValueKey('story-card-${index - 1}'),
            onTap: () => onOpen(index - 1),
            frame: ad ? kStoryRingAd : null,
            child: Stack(fit: StackFit.expand, children: [
              img(storyCoverUrl(g)),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black26, Colors.transparent, Colors.black54], stops: [0, 0.5, 1]),
                ),
              ),
              PositionedDirectional(
                top: 8,
                start: 8,
                child: Container(
                  key: ValueKey('story-ring-${index - 1}'),
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(width: 3, color: storyRingColor(g))),
                  child: ClipOval(
                    child: SizedBox(
                      width: 32,
                      height: 32,
                      /* a seen story's author goes grey, which is the second thing the site does
                         to a card that has been watched */
                      child: seen ? _grey(_avatar(g, img, scheme)) : _avatar(g, img, scheme),
                    ),
                  ),
                ),
              ),
              if (ad)
                PositionedDirectional(
                  top: 8,
                  end: 8,
                  child: Container(
                    key: ValueKey('story-ad-badge-${index - 1}'),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: kStoryRingAd, borderRadius: BorderRadius.circular(20)),
                    child: Text(tr('Sponsored'),
                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
                  ),
                ),
              PositionedDirectional(
                bottom: 8,
                start: 8,
                end: 8,
                child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
              ),
            ]),
          );
        },
      ),
    );
  }
}

Widget _avatar(Map g, StoryImageBuilder img, ColorScheme scheme) {
  final photo = (g['photo'] ?? '').toString();
  return photo.isEmpty ? ColoredBox(color: scheme.surfaceContainerHighest) : img(photo);
}

/// The site greys a seen story's author, so a card that has been watched reads as watched at a
/// glance and not only from its ring.
Widget _grey(Widget child) => ColorFiltered(
      colorFilter: const ColorFilter.matrix(<double>[
        0.2126, 0.7152, 0.0722, 0, 0,
        0.2126, 0.7152, 0.0722, 0, 0,
        0.2126, 0.7152, 0.0722, 0, 0,
        0, 0, 0, 1, 0,
      ]),
      child: child,
    );

class _CardShell extends StatelessWidget {
  final Widget child;
  final Widget? overlay;
  final VoidCallback onTap;
  const _CardShell({super.key, required this.child, required this.onTap, this.overlay, this.frame, this.width});

  /// A card that fills the row: with no stories from anyone else, the create card was a 112 wide
  /// block at one edge with the rest of the strip empty, which reads as a broken row.
  final double? width;

  /// A ring drawn around the whole card, which is how a sponsored story reads as an ad before it is
  /// opened: the site's amber, the same colour its ring uses.
  final Color? frame;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: width ?? StoryCardsRow.cardWidth,
          height: StoryCardsRow.cardHeight,
          child: Stack(children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: frame == null ? null : Border.all(color: frame!, width: 2),
                ),
                child: ClipRRect(borderRadius: BorderRadius.circular(16), child: child),
              ),
            ),
            if (overlay != null) overlay!,
          ]),
        ),
      ),
    );
  }
}
