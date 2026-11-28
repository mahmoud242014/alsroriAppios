import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crop_your_image/crop_your_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Full-screen crop step for a profile photo (square, circle guide) or a cover
/// (wide). Pops with the cropped image bytes, or null when cancelled.
class CropScreen extends StatefulWidget {
  final Uint8List image;
  final double aspectRatio;
  final bool circle;
  const CropScreen({super.key, required this.image, required this.aspectRatio, this.circle = false});

  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<CropScreen> {
  final _controller = CropController();
  bool _busy = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Crop photo')),
        actions: [
          TextButton(
            key: const ValueKey('crop-done'),
            onPressed: _busy
                ? null
                : () {
                    setState(() {
                      _busy = true;
                      _error = null;
                    });
                    _controller.crop();
                  },
            child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(tr('Done')),
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: Crop(
            image: widget.image,
            controller: _controller,
            aspectRatio: widget.circle ? 1 : widget.aspectRatio,
            withCircleUi: widget.circle,
            interactive: false,
            /* start with the largest allowed selection so the output keeps as many source pixels as possible */
            initialRectBuilder: InitialRectBuilder.withSizeAndRatio(size: 1.0, aspectRatio: widget.circle ? 1 : widget.aspectRatio),
            onCropped: (result) {
              if (!mounted) return;
              switch (result) {
                case CropSuccess(:final croppedImage):
                  Navigator.pop(context, croppedImage);
                case CropFailure():
                  setState(() {
                    _busy = false;
                    _error = tr('Could not crop this image');
                  });
              }
            },
          ),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
      ]),
    );
  }
}

/// Pixel size of encoded image [bytes].
Future<Size> decodedImageSize(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final f = await codec.getNextFrame();
  final s = Size(f.image.width.toDouble(), f.image.height.toDouble());
  f.image.dispose();
  codec.dispose();
  return s;
}

/// The site refuses profile pictures under 150x150 (upload_file). Returns an error
/// text for a too-small avatar crop, else null. Covers: the site only enforces
/// 1296x360 when its limit_cover_photo setting is on, which the app cannot read,
/// so a smaller cover is sent and the site's own message is shown if it refuses.
String? cropMinimumError(Size s, {required bool avatar}) {
  if (avatar && (s.width < 150 || s.height < 150)) {
    return tr('Please choose an image that is at least 150 x 150 pixels');
  }
  return null;
}
