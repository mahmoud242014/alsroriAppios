import 'package:flutter/material.dart';

/// The Alsrori wordmark, taken from the website logo.
class BrandLogo extends StatelessWidget {
  final double? width;
  final double? height;

  const BrandLogo({super.key, this.width, this.height});

  static const assetPath = 'assets/images/brand/alsrori_logo.png';

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      assetPath,
      width: width,
      height: height,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      semanticLabel: 'Alsrori',
    );
  }
}
