import 'package:flutter/material.dart';
import 'swipe_down_to_close.dart';
import '../utilities/functions.dart' show fullImageUrl;
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';

/// Test seam: a render test draws local bytes here for every image the viewer opens, so a
/// screenshot shows the real picture without a network request. Production leaves it null.
ImageProvider Function(String url)? photoGalleryImageProvider;

/// Full-screen swipeable photo viewer with page counter and pinch zoom.
class PhotoGalleryScreen extends StatefulWidget {
  final List<String> urls;
  final int initialIndex;
  final ImageProvider Function(String url)?
      providerFor; // tests inject offline images
  /// Post bar under the photo (author, caption, react / comment / share). Rebuilt when [footerListenable] fires.
  final WidgetBuilder? footerBuilder;
  final Listenable? footerListenable;

  const PhotoGalleryScreen(
      {super.key,
      required this.urls,
      this.initialIndex = 0,
      this.providerFor,
      this.footerBuilder,
      this.footerListenable});

  @override
  State<PhotoGalleryScreen> createState() => _PhotoGalleryScreenState();
}

class _PhotoGalleryScreenState extends State<PhotoGalleryScreen> {
  late final PageController _controller =
      PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;
  static const double _footerH = 150;

  /// One zoom controller per page, so the pull-to-close can stay out of the way of a zoomed photo.
  final Map<int, PhotoViewController> _viewers = {};

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SwipeDownToClose(
        key: const Key('gallery_swipe_close'),
        /* a zoomed photo keeps its own drag: pulling it down would fight the pan */
        enabled: () => (_viewers[_index]?.scale ?? 1) <= 1.02,
        child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: Padding(
                padding: EdgeInsets.only(
                    bottom: widget.footerBuilder == null ? 0 : _footerH),
                child: PhotoViewGallery.builder(
                  pageController: _controller,
                  itemCount: widget.urls.length,
                  onPageChanged: (i) => setState(() => _index = i),
                  backgroundDecoration:
                      const BoxDecoration(color: Colors.black),
                  builder: (context, i) => PhotoViewGalleryPageOptions(
                    controller: _viewers.putIfAbsent(i, PhotoViewController.new),
                    imageProvider: (widget.providerFor ??
                            photoGalleryImageProvider ??
                            NetworkImage.new)(fullImageUrl(widget.urls[i])),
                    minScale: PhotoViewComputedScale.contained,
                    maxScale: PhotoViewComputedScale.covered * 3,
                    heroAttributes:
                        PhotoViewHeroAttributes(tag: 'photo_${widget.urls[i]}'),
                  ),
                  loadingBuilder: (_, __) => const Center(
                      child: CircularProgressIndicator(color: Colors.white)),
                )),
          ),
          if (widget.footerBuilder != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ListenableBuilder(
                listenable:
                    widget.footerListenable ?? const AlwaysStoppedAnimation(0),
                /* the footer keeps the device's own bottom inset, never the shell dock's: the
                   dock is not on this screen, and its height taken off the fixed footer left the
                   post card's Column 29px short (a real overflow, caught by the media dock test) */
                builder: (ctx, _) {
                  final mq = MediaQuery.of(ctx);
                  return MediaQuery(
                    data: mq.copyWith(
                        padding: mq.padding.copyWith(bottom: mq.viewPadding.bottom)),
                    child: SizedBox(
                      key: const Key('gallery_footer'),
                      height: _footerH,
                      child: Material(
                          color: Colors.black, child: widget.footerBuilder!(ctx)),
                    ),
                  );
                },
              ),
            ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 4, top: 4),
                child: Row(
                  children: [
                    IconButton(
                      key: const Key('gallery_close'),
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const Spacer(),
                    if (widget.urls.length > 1)
                      Container(
                        margin: const EdgeInsetsDirectional.only(end: 12),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(12)),
                        child: Text(
                            '\u2066${_index + 1} / ${widget.urls.length}\u2069',
                            style: const TextStyle(
                                color: Colors.white, fontSize: 13)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
        ),
      ),
    );
  }
}
