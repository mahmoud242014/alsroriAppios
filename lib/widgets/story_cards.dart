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
                    child: Text(tr('Create story'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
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
          final label = g['is_me'] == true ? tr('Your story') : g['is_ad'] == true ? tr('Sponsored') : (g['name'] ?? '').toString();
          return _CardShell(
            key: ValueKey('story-card-${index - 1}'),
            onTap: () => onOpen(index - 1),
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
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(width: 3, color: seen ? Colors.grey : const Color(0xFF5e72e4))),
                  child: ClipOval(
                    child: SizedBox(
                      width: 32,
                      height: 32,
                      child: (g['photo'] ?? '').toString().isEmpty ? ColoredBox(color: scheme.surfaceContainerHighest) : img(g['photo'].toString()),
                    ),
                  ),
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

class _CardShell extends StatelessWidget {
  final Widget child;
  final Widget? overlay;
  final VoidCallback onTap;
  const _CardShell({super.key, required this.child, required this.onTap, this.overlay});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: StoryCardsRow.cardWidth,
          height: StoryCardsRow.cardHeight,
          child: Stack(children: [
            Positioned.fill(child: ClipRRect(borderRadius: BorderRadius.circular(16), child: child)),
            if (overlay != null) overlay!,
          ]),
        ),
      ),
    );
  }
}
