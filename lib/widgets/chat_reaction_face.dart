import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import 'post_card.dart' show reactionVisuals;

/// One reaction face for chat: the site's own image when the settings payload
/// carries one for this type, otherwise the app's own icon and colour.
///
/// The fallback is the point: a message can carry a type the settings map has
/// dropped, and a chat picker with no faces on it reads as "no reactions here".
Widget chatReactionFace(dynamic enabled, String type, double size) {
  final entry = enabled is Map ? enabled[type] : null;
  final url = (entry is Map ? entry['image_url'] : null)?.toString() ?? '';
  if (url.isNotEmpty) {
    return CachedNetworkImage(
      imageUrl: url,
      width: size,
      height: size,
      /* the site's own picture when it loads, the app's icon when it does not: a broken file used
         to leave an empty box where the reaction should be */
      errorWidget: (_, __, ___) {
        final v = reactionVisuals(type);
        return Icon(v.$1, size: size, color: v.$3);
      },
    );
  }
  final visuals = reactionVisuals(type);
  return Icon(visuals.$1, size: size, color: visuals.$3);
}
