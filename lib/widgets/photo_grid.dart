import 'tab_navigator.dart' show mediaRoute;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'photo_gallery.dart';

typedef PhotoBuilder = Widget Function(String url);

/// Facebook-style post photo layout: 1 (aspect-limited), 2, 3 (one large + two),
/// 4 (2x2), 5+ (2 over 3 with "+N" on the last tile). Tap opens the gallery.
class PostPhotosGrid extends StatelessWidget {
  final List photos;
  final PhotoBuilder? photoBuilder; // tests inject offline images
  final double width;
  final ImageProvider Function(String url)? galleryProvider;

  /// Double tap on any photo (react like Facebook). A single tap still opens the gallery.
  ///
  /// The point is the finger's own screen position, so the burst can start where the tap landed
  /// instead of in the middle of the picture.
  final void Function(Offset globalPosition)? onDoubleTap;
  final WidgetBuilder? galleryFooter;
  final Listenable? galleryListenable;

  const PostPhotosGrid(
      {super.key,
      required this.photos,
      this.photoBuilder,
      this.width = 0,
      this.galleryProvider,
      this.onDoubleTap,
      this.galleryFooter,
      this.galleryListenable});

  static const double _gap = 2;

  List<String> get _urls =>
      [for (final p in photos) (p is Map ? p['source'] : p)?.toString() ?? ''];

  Widget _tile(BuildContext context, int i, {int extra = 0}) {
    final url = _urls[i];
    final img = photoBuilder != null
        ? photoBuilder!(url)
        : CachedNetworkImage(
            imageUrl: url,
            memCacheWidth: 1080,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
            placeholder: (_, __) => Container(color: Colors.black12),
            errorWidget: (_, __, ___) => Container(
                color: Colors.black12,
                child: const Center(child: Icon(Icons.broken_image_outlined))),
          );
    return GestureDetector(
      key: Key('photo_tile_$i'),
      behavior: HitTestBehavior.opaque,
      onDoubleTapDown: onDoubleTap == null ? null : (d) => onDoubleTap!(d.globalPosition),
      /* registered so the recognizer takes part in the arena; the work happens on the down */
      onDoubleTap: onDoubleTap == null ? null : () {},
      onTap: () => Navigator.of(context).push(mediaRoute(
          (_) => PhotoGalleryScreen(
              urls: _urls,
              initialIndex: i,
              providerFor: galleryProvider,
              footerBuilder: galleryFooter,
              footerListenable: galleryListenable))),
      child: Stack(fit: StackFit.expand, children: [
        img,
        if (extra > 0)
          Container(
            color: Colors.black54,
            alignment: Alignment.center,
            child: Text('+$extra',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 30,
                    fontWeight: FontWeight.w600)),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = photos.length;
    if (n == 0) return const SizedBox.shrink();
    return LayoutBuilder(builder: (context, c) {
      final w =
          c.maxWidth.isFinite ? c.maxWidth : MediaQuery.of(context).size.width;
      Widget box(double h, Widget child) =>
          SizedBox(width: w, height: h, child: child);
      if (n == 1) {
        return box(w * 1.1, _tile(context, 0));
      }
      if (n == 2) {
        return box(
            w * 0.6,
            Row(children: [
              Expanded(child: _tile(context, 0)),
              const SizedBox(width: _gap),
              Expanded(child: _tile(context, 1)),
            ]));
      }
      if (n == 3) {
        return box(
            w * 1.0,
            Column(children: [
              Expanded(
                  flex: 3, child: SizedBox(width: w, child: _tile(context, 0))),
              const SizedBox(height: _gap),
              Expanded(
                  flex: 2,
                  child: Row(children: [
                    Expanded(child: _tile(context, 1)),
                    const SizedBox(width: _gap),
                    Expanded(child: _tile(context, 2)),
                  ])),
            ]));
      }
      if (n == 4) {
        return box(
            w,
            Column(children: [
              Expanded(
                  child: Row(children: [
                Expanded(child: _tile(context, 0)),
                const SizedBox(width: _gap),
                Expanded(child: _tile(context, 1)),
              ])),
              const SizedBox(height: _gap),
              Expanded(
                  child: Row(children: [
                Expanded(child: _tile(context, 2)),
                const SizedBox(width: _gap),
                Expanded(child: _tile(context, 3)),
              ])),
            ]));
      }
      return box(
          w * 1.0,
          Column(children: [
            Expanded(
                flex: 3,
                child: Row(children: [
                  Expanded(child: _tile(context, 0)),
                  const SizedBox(width: _gap),
                  Expanded(child: _tile(context, 1)),
                ])),
            const SizedBox(height: _gap),
            Expanded(
                flex: 2,
                child: Row(children: [
                  Expanded(child: _tile(context, 2)),
                  const SizedBox(width: _gap),
                  Expanded(child: _tile(context, 3)),
                  const SizedBox(width: _gap),
                  Expanded(child: _tile(context, 4, extra: n > 5 ? n - 5 : 0)),
                ])),
          ]));
    });
  }
}
