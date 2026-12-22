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
/// Kept as a plain function so the decision is testable without a widget: no card at all, and a
/// card with no media, both mean "draw the message as it always was". An expired story is still a
/// card: the site keeps it in the thread, faded, saying the story is over, and the app does the same
/// so a thread does not change shape as its stories age out.
Map<String, dynamic>? storyCardOf(Map message) {
  final raw = message['story_card'];
  if (raw is! Map) return null;
  final card = Map<String, dynamic>.from(raw);
  final source = '${card['source'] ?? ''}'.trim();
  /* a text story has no file behind it: the text is the card. A card with neither is not a card. */
  if (source.isEmpty && '${card['text'] ?? ''}'.trim().isEmpty) return null;
  return card;
}

/// Whether the story behind the card is past its day. The site shows the same card faded with the
/// words «قصة منتهية»; the reply underneath is untouched.
bool storyCardExpired(Map<String, dynamic> card) => !_truthy(card['alive']);

/// Where a card's pixels come from. Null in the app, which loads the site's URL; a test points this
/// at its own image so a whole thread can be rendered without a network.
ImageProvider Function(String url)? storyRefImageProvider;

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

  /// The site's expired state: the story greyed out and washed back, so it reads as a thing that
  /// was there rather than a picture the app failed to load.
  Widget _faded(Widget child) => Opacity(
        opacity: 0.4,
        child: ColorFiltered(
          colorFilter: const ColorFilter.matrix(<double>[
            0.2126, 0.7152, 0.0722, 0, 0, //
            0.2126, 0.7152, 0.0722, 0, 0, //
            0.2126, 0.7152, 0.0722, 0, 0, //
            0, 0, 0, 1, 0,
          ]),
          child: child,
        ),
      );

  /* the site builds the same URL the same way: $system['system_uploads'] . '/' . source */
  String get _url => '$uploads/${card['source']}';

  @override
  Widget build(BuildContext context) {
    final owner = '${card['owner_name'] ?? ''}'.trim();
    final expired = storyCardExpired(card);
    /* the site's caption is 11.5 at 80% of the bubble's text colour, and 60% once the story is
       past its day */
    final baseCaption = isCurrentUser ? Colors.white : Colors.black87;
    final captionColor = baseCaption.withValues(alpha: expired ? 0.6 : 0.8);
    final text = '${card['text'] ?? ''}'.trim();
    final hasMedia = '${card['source'] ?? ''}'.trim().isNotEmpty;
    final thumb = ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: width,
              height: height,
              child: !hasMedia
                  ? Container(
                      key: const ValueKey('story_ref_text'),
                      padding: const EdgeInsets.all(12),
                      alignment: Alignment.center,
                      color: const Color(0xFF1F2430),
                      child: Text(
                        text,
                        textAlign: TextAlign.center,
                        maxLines: 7,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.35),
                      ),
                    )
                  : _isVideo
                      ? VideoPreview(
                          videoUrl: _url,
                          width: width,
                          height: height,
                          exact: true,
                          borderRadius: BorderRadius.circular(12),
                          /* the site's own circle: 44 white, not the feed's blue 40 */
                          playButtonSize: 44,
                          playButtonColor: Colors.white24,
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
                          child: (imageProvider ?? storyRefImageProvider) != null
                              ? Image(
                                  image: (imageProvider ?? storyRefImageProvider)!(_url),
                                  fit: BoxFit.cover)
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
          );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          /* a story past its day is still the story this message answered, so it stays in the
             thread, faded, instead of disappearing and leaving the reply hanging */
          expired ? _faded(thumb) : thumb,
          const SizedBox(height: 4),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                expired
                    ? Icons.history_toggle_off
                    : _isVideo
                        ? Icons.play_circle_outline
                        : Icons.circle_outlined,
                size: 12,
                color: captionColor,
              ),
              const SizedBox(width: 4),
              Text(
                expired ? 'قصة منتهية' : 'قصة',
                key: const ValueKey('story_ref_caption'),
                style: TextStyle(fontSize: 11.5, color: captionColor),
              ),
              if (owner.isNotEmpty)
                Flexible(
                  child: Text(
                    ' · $owner',
                    key: const ValueKey('story_ref_owner'),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: captionColor),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
