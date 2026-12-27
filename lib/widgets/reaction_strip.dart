import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart' show tr;
import 'package:flutter/material.dart';
import 'root_dock_overlay.dart' show floatingLayerOpen;
import 'site_reaction_art.dart';

/// What one reaction looks like in the strip.
typedef ReactionLook = ({IconData icon, Color color, String label});

/// Floating reaction strip: a rounded pill above the action row. Hold the button, slide over a
/// reaction (it grows) and release to choose it, or lift the finger and tap one. A tap anywhere else
/// closes it. Items are laid out in reading order for the current direction (RTL puts the first
/// reaction at the right), like the website.
class ReactionStripController {
  OverlayEntry? _entry;
  final ValueNotifier<int?> hover = ValueNotifier<int?>(null);
  Rect _pill = Rect.zero;
  List<String> _order = const [];
  late void Function(String) _onPick;

  static const double maxItemW = 44, padH = 8, pillH = 56;

  /// The gap between the strip and the button it belongs to.
  static const double gap = 8;
  double itemW = maxItemW;

  bool get isOpen => _entry != null;

  /// [anchor] is the global rect of the button the strip floats above. Its start edge is where the
  /// strip's start edge sits, so the strip belongs to that button instead of floating near it.
  void show(
    BuildContext context, {
    required Rect anchor,
    required List<String> types,
    required String? selected,
    required ReactionLook Function(String) look,
    String Function(String)? imageUrl,
    required void Function(String) onPick,
  }) {
    dismiss();
    final overlay = Overlay.of(context, rootOverlay: true);
    /* one order in both languages: the client asked for the same row whether the screen is Arabic
       or English, so the first reaction sits at the same end of the strip in both */
    _order = List.of(types);
    _onPick = onPick;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final screen = MediaQuery.of(context).size;
    /* the seven reactions and their padding always fit: the item is what gives way, never the last
       face, which used to be cut off at the screen edge */
    const edge = 8.0;
    itemW = ((screen.width - edge * 2 - padH * 2) / _order.length).clamp(26.0, maxItemW);
    final w = _order.length * itemW + padH * 2;
    /* the overlay has its own origin: the anchor is measured against the screen, so it is turned
       into overlay coordinates first, otherwise the strip lands wherever the insets say */
    final overlayBox = overlay.context.findRenderObject();
    var local = anchor;
    if (overlayBox is RenderBox) {
      local = Rect.fromPoints(overlayBox.globalToLocal(anchor.topLeft), overlayBox.globalToLocal(anchor.bottomRight));
    }
    var left = rtl ? local.right - w : local.left;
    left = left.clamp(edge, (screen.width - w - edge).clamp(edge, double.infinity));
    final top = (local.top - pillH - gap).clamp(MediaQuery.of(context).padding.top + 4, double.infinity);
    _pill = Rect.fromLTWH(left, top, w, pillH);
    hover.value = null;
    floatingLayerOpen.value = true;
    _entry = OverlayEntry(builder: (ctx) {
      return Stack(children: [
        Positioned.fill(
          child: GestureDetector(
              key: const Key('reaction_strip_barrier'),
              behavior: HitTestBehavior.translucent,
              onTap: dismiss,
              child: const SizedBox.expand()),
        ),
        Positioned(
          left: _pill.left,
          top: _pill.top,
          width: _pill.width,
          height: _pill.height,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.9, end: 1),
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOut,
              builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
              child: Material(
              key: const Key('reaction_strip'),
              elevation: 12,
              shadowColor: Colors.black54,
              color: Theme.of(ctx).brightness == Brightness.dark
                  ? const Color(0xFF2C2C2E)
                  : Colors.white,
              borderRadius: BorderRadius.circular(pillH / 2),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: padH),
                child: ValueListenableBuilder<int?>(
                  valueListenable: hover,
                  builder: (_, h, __) => Row(children: [
                    for (var i = 0; i < _order.length; i++)
                      _Item(
                        key: Key('reaction_item_${_order[i]}'),
                        type: _order[i],
                        look: look(_order[i]),
                        imageUrl: imageUrl?.call(_order[i]) ?? '',
                        hovered: h == i,
                        selected: selected == _order[i],
                        width: itemW,
                        onTap: () => _pick(_order[i]),
                      ),
                  ]),
                ),
              ),
            ),
            ),
          ),
        ),
      ]);
    });
    overlay.insert(_entry!);
  }

  int? _indexAt(Offset p) {
    if (_entry == null) return null;
    final band = _pill.inflate(24);
    if (!band.contains(p)) return null;
    final i = ((p.dx - _pill.left - padH) / itemW).floor();
    return i >= 0 && i < _order.length ? i : null;
  }

  /// Finger moved while holding the button.
  void moveTo(Offset global) => hover.value = _indexAt(global);

  /// Finger lifted after holding: choose what it is over, otherwise stay open for a tap.
  void release(Offset global) {
    final i = _indexAt(global);
    if (i != null) {
      _pick(_order[i]);
    } else {
      hover.value = null;
    }
  }

  void _pick(String type) {
    final cb = _onPick;
    dismiss();
    cb(type);
  }

  void dismiss() {
    _entry?.remove();
    _entry = null;
    hover.value = null;
    floatingLayerOpen.value = false;
  }
}

class _Item extends StatelessWidget {
  final String type, imageUrl;
  final ReactionLook look;
  final bool hovered, selected;
  final double width;
  final VoidCallback onTap;
  const _Item(
      {super.key,
      required this.type,
      required this.look,
      required this.imageUrl,
      required this.hovered,
      required this.selected,
      required this.width,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    /* the website's own picture for every type: an uploaded file when the site has one, else the
       copy of its reaction art that ships in the app (the theme SVG if this build has neither) */
    final face = imageUrl.isEmpty || imageUrl.toLowerCase().endsWith('.svg')
        ? SiteReactionImage(type: type, size: width - 10)
        : CachedNetworkImage(
            imageUrl: imageUrl,
            width: width - 10,
            height: width - 10,
            errorWidget: (_, __, ___) => SiteReactionImage(type: type, size: width - 10));
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: width,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          AnimatedScale(
              scale: hovered ? 1.35 : 1.0,
              duration: const Duration(milliseconds: 120),
              /* the purple heart carries a soft glow, the way the reference draws it: a halo of
                 its own colour behind the picture, never a box or a ring around the others */
              child: Semantics(
                  label: look.label,
                  button: true,
                  child: type == 'love'
                      ? DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                  color: const Color(0xFFB14BFF).withValues(alpha: 0.55),
                                  blurRadius: 18,
                                  spreadRadius: 2),
                            ],
                          ),
                          child: face)
                      : face)),
          SizedBox(
              height: 6,
              child: selected
                  ? Icon(Icons.circle,
                      size: 5, color: Theme.of(context).colorScheme.primary)
                  : null),
        ]),
      ),
    );
  }

}

/// The site's own reaction picture for [type] (bundled copy of content/uploads/reactions), with a
/// colored icon if the file is missing.
///
/// The like is the exception, and deliberately so: its artwork on the site is now the drawn sphere,
/// not a picture, so the app draws the site's own SVG at whatever size the caller asks for. [play]
/// is what makes the pop and the shine happen, and only the button that just became liked asks for
/// it; everywhere else the mark sits still.
/// One reaction face, drawn with the skin of the member who reacted.
///
/// A verified member's like is the glossy sphere and their love is the crystal heart; everybody
/// else keeps the site's classic pictures. The rule belongs to the reacting member, not to the
/// viewer: [verified] is that member's flag, so the same post shows both skins to everybody.
Widget reactionFace(String type, double size,
    {Widget? fallback, Key? key, bool play = false, bool verified = false}) {
  /* Every reaction on every screen is the website's own picture.
   *
   * This used to draw a set of its own — a glossy sphere for like, a crystal heart for love, drawn
   * faces for the rest — which is what a member kept seeing after the picker was fixed: the picker
   * had the site's pictures and every other place on the card still had the app's. One function is
   * what all of them call, so it draws the site's picture and they all follow. [play] and
   * [verified] stay in the signature because callers pass them; nothing here depends on them now.
   */
  return SiteReactionImage(key: key, type: type, size: size);
}

/// The site's own words for each reaction, exactly as its picker prints them.
///
/// These are separate keys from the app's button words on purpose: the site says إعجاب on the
/// reaction while the app's action row says something else, and rewriting the app's own wording
/// everywhere is a different decision from matching the picker. A bundle without the new key falls
/// back to the word the app already used, so no locale ever shows a raw key.
String reactionLabel(String? type) {
  final key = 'React:$type';
  final said = tr(key);
  if (said != key) return said;
  return switch (type) {
    'love' => tr('Love'),
    'haha' => tr('Haha'),
    'wow' => tr('Wow'),
    'sad' => tr('Sad'),
    'angry' => tr('Angry'),
    'yay' => tr('Yay'),
    _ => tr('Like'),
  };
}


/// Whether any verified member used this reaction type on this payload.
///
/// The server sends one flag per type, all seven keys always present:
///   "reactions_verified": {"like": 1, "love": 0, "haha": 0, "yay": 0, "wow": 0, "sad": 0, "angry": 0}
/// Absent or unreadable means classic, which is the safe reading: an old server, or a surface that
/// carries no flags (stories carry no per-type counts at all), draws the classic pictures.
bool anyVerifiedReaction(Map payload, String type) {
  final map = payload['reactions_verified'];
  if (map is! Map) return false;
  final v = map[type];
  return v == 1 || v == '1' || v == true || v == 'true';
}

