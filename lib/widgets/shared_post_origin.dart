import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:timeago_flutter/timeago_flutter.dart' as timeago;

import '../screens/feed/post_detail_screen.dart';
import '../utilities/functions.dart';
import 'photo_grid.dart';
import 'post_engagement.dart';
import 'family_badge.dart';

/// The embedded original post of a share (post_type == 'shared'). The site
/// sends the whole original post in `origin` with absolute URLs; without this
/// box a shared post shows only the sharer's line and looks empty.
/// Facebook-style: a bordered box with the original author, time, text and
/// media. A tap opens the original post (the site applies its own privacy
/// rules there; a post the viewer may not see comes back as an error page).
class SharedPostOrigin extends StatelessWidget {
  final Map origin;
  final PhotoBuilder? photoBuilder; // tests render with offline images
  const SharedPostOrigin({super.key, required this.origin, this.photoBuilder});

  @override
  Widget build(BuildContext context) {
    final text = decodeHtml((origin['text_plain'] ?? '').toString());
    final photos = (origin['photos'] as List?) ?? const [];
    final media = postMedia(origin);
    final videoUrl = pickVideoSource(media);
    final thumb = (media?['thumbnail'] ?? '').toString();
    final originId = origin['post_id']?.toString() ?? '';
    DateTime? time;
    try {
      time = convertedTime(origin['time']?.toString() ?? ''); /* the site stores UTC */
    } catch (_) {}

    final box = Container(
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey.shade300),
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundImage: CachedNetworkImageProvider(
                      origin['post_author_picture']?.toString() ?? '',
                      maxWidth: 192), /* decode at avatar size, not at the photo's full size */
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              origin['post_author_name']?.toString() ?? '',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 13.5),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (isTrue(origin['post_author_verified']) ||
                              familyFlagOf(origin))
                            Padding(
                              padding: const EdgeInsetsDirectional.only(start: 4),
                              child: VerifiedMarks(
                                  verified: isTrue(origin['post_author_verified']),
                                  family: familyFlagOf(origin),
                                  size: 13,
                                  color: const Color(0xFF1877F2)),
                            ),
                        ],
                      ),
                      if (time != null)
                        Text(
                          timeago.format(time,
                              locale: Localizations.localeOf(context)
                                  .languageCode),
                          style: const TextStyle(
                              fontSize: 11.5, color: Colors.grey),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              child: Text(text, style: const TextStyle(fontSize: 14, height: 1.3)),
            ),
          if (photos.isNotEmpty)
            PostPhotosGrid(photos: photos, photoBuilder: photoBuilder),
          if (media != null && videoUrl != null)
            AspectRatio(
              key: const Key('shared_origin_video'),
              aspectRatio: 16 / 9,
              child: Stack(fit: StackFit.expand, children: [
                Container(color: Colors.black),
                if (thumb.isNotEmpty)
                  CachedNetworkImage(imageUrl: thumb, memCacheWidth: 1080, fit: BoxFit.cover),
                const Center(
                    child: Icon(Icons.play_circle_fill,
                        color: Colors.white70, size: 48)),
              ]),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );

    if (originId.isEmpty) return box;
    return InkWell(
      key: const Key('shared_origin_tap'),
      onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => PostDetailScreen(postId: originId))),
      child: box,
    );
  }
}
