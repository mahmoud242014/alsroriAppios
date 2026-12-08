import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// The Arabic row shows Egypt's flag in the app, whatever image the site sends with the
/// code. The language code itself is untouched: it stays ar_SA, only the flag changes.
const String arabicFlagAsset = 'assets/images/flags/eg.svg';

/// Whether this language row is the Arabic one, by its code and nothing else.
bool isArabicLanguage(Map language) {
  final code = '${language['code'] ?? ''}'.toLowerCase();
  return code == 'ar' || code.startsWith('ar_') || code.startsWith('ar-');
}

/// The flag for a language row: Egypt's own for Arabic, drawn from a bundled vector so it
/// needs no network and looks the same on every phone; the site's image for every other
/// language, as before.
Widget languageFlag(Map language, {double size = 30}) {
  if (isArabicLanguage(language)) {
    return SvgPicture.asset(
      arabicFlagAsset,
      width: size,
      height: size,
      key: const Key('language_flag_ar'),
      semanticsLabel: 'Egypt',
    );
  }
  return CachedNetworkImage(
    imageUrl: '${language['flag'] ?? ''}',
    placeholder: (context, url) => const SizedBox(
      width: 30,
      height: 30,
      child: CircularProgressIndicator(),
    ),
    errorWidget: (context, url, error) => Icon(Icons.error, size: size * 0.8),
    width: size,
    height: size,
  );
}
