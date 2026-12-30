import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'reaction_art.dart';

/// The site's own reaction pictures.
///
/// The site draws its reactions from its theme: `content/themes/default/images/arx/react-<type>.svg`
/// for the seven types, and for a type whose picture was replaced in the dashboard it serves the
/// uploaded file instead, which arrives in the settings payload as `reactions_enabled[type].image_url`.
/// The app used to draw its own Material icons (and an older embedded set), which is why a member
/// saw a different set from the website's.
const String siteReactionSvgBase = 'https://alsrori.com/content/themes/default/images/arx/react-';

/// The seven types, in the site's own order (its picker reads like · love · haha · wow · sad ·
/// angry · yay; right to left on an Arabic screen).
/// The site's own picker order, read from its live DOM on /posts/31: yay, angry, sad, wow,
/// haha, love, like. The strip draws them in this order in both languages, so the row a member
/// sees is the row the website shows.
const List<String> siteReactionTypes = ['yay', 'angry', 'sad', 'wow', 'haha', 'love', 'like'];

/// The picture for one type: the site's uploaded picture when it has one, else its theme SVG.
String siteReactionUrl(String type, [Map? enabled]) {
  final row = enabled?[type];
  final custom = row is Map ? '${row['image_url'] ?? ''}'.trim() : '';
  if (custom.isNotEmpty) return custom;
  return '$siteReactionSvgBase$type.svg';
}

/// Draws one reaction at [size].
///
/// The site's picture for a type is the one embedded in this app (`reaction_art.dart`, taken from the
/// site's own reaction files at 128 px): it draws with no network, which is also what a member sees
/// while offline. A type whose picture was replaced in the site's dashboard arrives in the settings
/// payload as an uploaded file, and that file wins. The theme SVG is the last resort, for a type this
/// build has no embedded copy of.
class SiteReactionImage extends StatelessWidget {
  final String type;
  final double size;
  final Map? enabled;

  const SiteReactionImage({super.key, required this.type, this.size = 24, this.enabled});

  @override
  Widget build(BuildContext context) {
    /* The site's own picture, fetched from the site. The copy embedded in this build is the
       fallback for the moment before the picture arrives and for an offline member — never the
       first choice: the site redraws its reactions (the love is an animated heart now) and an
       embedded copy is frozen at the day it was taken. */
    final url = siteReactionUrl(type, enabled);
    final embedded = reactionPngBytes(type);
    /* The build carries the site's own seven pictures, so a standard type is drawn from the bundle
       at once: no request, no wait, and the same picture offline. The site's picture is fetched only
       for a type it replaced in its dashboard with an uploaded file, which no build can carry. */
    final custom = enabled?[type];
    final replaced = custom is Map && '${custom['image_url'] ?? ''}'.trim().isNotEmpty;
    if (!replaced && embedded != null) {
      return _embedded(embedded);
    }
    if (url.toLowerCase().endsWith('.svg')) {
      return SvgPicture.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.contain,
        placeholderBuilder: (_) => _embedded(embedded),
        /* a picture the parser refuses (or a phone that cannot reach the site) draws the embedded
           copy instead of an empty box: the member always sees the reaction */
        errorBuilder: (_, __, ___) => _embedded(embedded),
      );
    }
    return CachedNetworkImage(
      imageUrl: url,
      width: size,
      height: size,
      fit: BoxFit.contain,
      placeholder: (_, __) => _embedded(embedded),
      errorWidget: (_, __, ___) => _embedded(embedded),
    );
  }

  Widget _embedded(Uint8List? bytes) => bytes == null
      ? Icon(Icons.thumb_up, size: size, color: const Color(0xFF1877D2))
      : Image.memory(bytes, width: size, height: size, fit: BoxFit.contain, gaplessPlayback: true);
}


/// The word the site puts on its reaction button: the member's own reaction once they have one,
/// and «أحبته» before that. It is never a fixed word, because a button that says the same thing
/// before and after tells the member nothing about what they did.
String reactionActionLabel(String? reaction) => switch (reaction) {
      'like' => tr('Liked'),
      'love' => tr('Loved it'),
      'haha' => tr('Laughed'),
      'wow' => tr('Surprised'),
      'sad' => tr('Saddened'),
      'angry' => tr('Angered'),
      'yay' => tr('Cheered'),
      _ => tr('Liked it'),
    };
