import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

import 'image_preview.dart';
import 'video_preview.dart';

/// The story a chat message answers, drawn above the reply the way the site draws it.
///
/// The server resolves the reference on read and puts a `story_card` on every message of
/// GET /chat/messages: media_id, story_id, source, is_video, text, owner_name, owner_url, alive.
/// The site shows a 152x196 thumbnail of the story, the word «قصة» and the owner's name above the
/// reply text, a photo opening in the lightbox and a video playing. When `alive` is false the story
/// is gone and the message stays plain text, so an expired story can never leave a broken card in a
/// thread that is months old.

/// The card worth drawing, or null when there is nothing to draw.
///
/// Kept as a plain function so the decision is testable without a widget: no card, a card whose
/// story expired, and a card with no media all mean "draw the message as it always was".
Map<String, dynamic>? storyCardOf(Map message) {
  final raw = message['story_card'];
  if (raw is! Map) return null;
  final card = Map<String, dynamic>.from(raw);
  if (!_truthy(card['alive'])) return null;
  if ('${card['source'] ?? ''}'.trim().isEmpty) return null;
  return card;
}

bool _truthy(Object? value) => value == true || value == 1 || value == '1';

/// The story thumbnail and its caption.
class StoryRefCard extends StatelessWidget {
  const StoryRefCard({
    super.key,
    required this.card,
    required this.uploads,
    this.isCurrentUser = false,
    this.width = 152,
    this.height = 196,
    this.imageProvider,
  });

  /// The card from [storyCardOf].
  final Map<String, dynamic> card;

  /// The site's uploads base, so the relative `source` becomes a URL.
  final String uploads;

  /// Whose bubble it sits in, which decides the caption colour.
  final bool isCurrentUser;

  final double width;
  final double height;

  /// Where the thumbnail's pixels come from. Null in the app, which loads the site's URL; a test
  /// hands in its own provider so a render can show a real picture without a network.
  final ImageProvider Function(String url)? imageProvider;

  bool get _isVideo => _truthy(card['is_video']);

  /* the site builds the same URL the same way: $system['system_uploads'] . '/' . source */
  String get _url => '$uploads/${card['source']}';

  @override
  Widget build(BuildContext context) {
    final owner = '${card['owner_name'] ?? ''}'.trim();
    final captionColor = isCurrentUser ? Colors.white70 : Colors.black54;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: width,
              height: height,
              child: _isVideo
                  ? VideoPreview(
                      videoUrl: _url,
                      width: width,
                      height: height,
                    )
                  : GestureDetector(
                      key: const ValueKey('story_ref_image'),
                      onTap: () => showDialog(
                        context: context,
                        builder: (context) => Dialog(
                          insetPadding: EdgeInsets.zero,
                          child: ImagePreview(imageUrl: _url),
                        ),
                      ),
                      child: imageProvider != null
                          ? Image(image: imageProvider!(_url), fit: BoxFit.cover)
                          : CachedNetworkImage(
                              imageUrl: _url,
                              fit: BoxFit.cover,
                              placeholder: (context, url) =>
                                  Container(color: Colors.black12),
                              errorWidget: (context, url, error) => Container(
                                color: Colors.black12,
                                child: const Icon(Icons.image_not_supported_outlined,
                                    size: 18),
                              ),
                            ),
                    ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _isVideo ? Icons.play_circle_outline : Icons.circle_outlined,
                size: 12,
                color: captionColor,
              ),
              const SizedBox(width: 4),
              Text(
                'قصة',
                key: const ValueKey('story_ref_caption'),
                style: TextStyle(fontSize: 12, color: captionColor),
              ),
              if (owner.isNotEmpty)
                Flexible(
                  child: Text(
                    ' · $owner',
                    key: const ValueKey('story_ref_owner'),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: captionColor),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
