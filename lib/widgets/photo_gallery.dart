import 'package:flutter/material.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';

/// Full-screen swipeable photo viewer with page counter and pinch zoom.
class PhotoGalleryScreen extends StatefulWidget {
  final List<String> urls;
  final int initialIndex;
  final ImageProvider Function(String url)? providerFor; // tests inject offline images

  const PhotoGalleryScreen({super.key, required this.urls, this.initialIndex = 0, this.providerFor});

  @override
  State<PhotoGalleryScreen> createState() => _PhotoGalleryScreenState();
}

class _PhotoGalleryScreenState extends State<PhotoGalleryScreen> {
  late final PageController _controller = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PhotoViewGallery.builder(
            pageController: _controller,
            itemCount: widget.urls.length,
            onPageChanged: (i) => setState(() => _index = i),
            backgroundDecoration: const BoxDecoration(color: Colors.black),
            builder: (context, i) => PhotoViewGalleryPageOptions(
              imageProvider: (widget.providerFor ?? NetworkImage.new)(widget.urls[i]),
              minScale: PhotoViewComputedScale.contained,
              maxScale: PhotoViewComputedScale.covered * 3,
              heroAttributes: PhotoViewHeroAttributes(tag: 'photo_${widget.urls[i]}'),
            ),
            loadingBuilder: (_, __) => const Center(child: CircularProgressIndicator(color: Colors.white)),
          ),
          SafeArea(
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
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
                      child: Text('${_index + 1} / ${widget.urls.length}',
                          style: const TextStyle(color: Colors.white, fontSize: 13)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
