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

  static const double cardWidth = 100;
  static const double cardHeight = 140;

  /// «ستوريك»: the person's own face inside a ring, the add badge on it, and the name under it -
  /// the same three things every other card carries, so the first tile reads as a story card.
  Widget _createCard(BuildContext context, StoryImageBuilder img, ColorScheme scheme) {
    final initial = (userPicture.isEmpty) ? '?' : '';
    return _CardShell(
      key: const ValueKey('story-create'),
      width: null,
      onTap: onCreate,
      child: Column(children: [
        Expanded(
          child: Container(
            color: scheme.surfaceContainerHighest,
            alignment: Alignment.center,
            child: Stack(clipBehavior: Clip.none, children: [
              Container(
                key: const ValueKey('story-create-avatar'),
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: kStoryRingNew, width: 2.5),
                  image: userPicture.isEmpty
                      ? null
                      : DecorationImage(image: NetworkImage(userPicture), fit: BoxFit.cover),
                ),
                child: userPicture.isEmpty
                    ? Center(
                        child: Text(initial,
                            style: TextStyle(fontSize: 18, color: scheme.onSurfaceVariant)))
                    : null,
              ),
              Positioned(
                bottom: -6,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: const Color(0xFF5e72e4),
                      shape: BoxShape.circle,
                      border: Border.all(color: scheme.surface, width: 2),
                    ),
                    child: const Icon(Icons.add, color: Colors.white, size: 14),
                  ),
                ),
              ),
            ]),
          ),
        ),
        Container(
          height: 34,
          width: double.infinity,
          color: scheme.surfaceContainerLow,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(tr('Your story'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 11.5)),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final img = imageBuilder ?? _net;
    final scheme = Theme.of(context).colorScheme;
    /* Nobody else has a story: the person's own tile plus one quiet line fills the strip. A single
       card beside a screen of empty black is the dead space he refuses. */
    if (groups.isEmpty) {
      return SizedBox(
        height: cardHeight + 16,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 8),
          child: Row(children: [
            _createCard(context, img, scheme),
            const SizedBox(width: 10),
            Expanded(
              child: Container(
                key: const ValueKey('story-strip-empty'),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: Text(tr('No new stories from people you follow'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
              ),
            ),
          ]),
        ),
      );
    }
    return SizedBox(
      height: cardHeight + 16,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 8),
        itemCount: groups.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) return _createCard(context, img, scheme);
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
