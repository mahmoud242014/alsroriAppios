import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

// Import App Files
import '../common/themes.dart';

/// The picture behind an avatar in a test: a render that shows a real page logo must not reach the
/// network, and a letter where a page's picture belongs is a defect he sees at full size.
ImageProvider Function(String url)? profileAvatarImageProvider;

class ProfileAvatar extends StatelessWidget {
  final String imageUrl;
  final bool isOnline;
  final bool hasBorder;
  final double radius;

  /// The person's name, when the row has one. With no picture the avatar shows the first letter on
  /// a colour taken from the name, so two people without pictures are still told apart at a glance.
  /// Empty falls back to the neutral person glyph.
  final String name;
  const ProfileAvatar({
    required this.imageUrl,
    this.isOnline = false,
    this.hasBorder = false,
    this.radius = 20.0,
    this.name = '',
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        CircleAvatar(
          radius: (hasBorder) ? radius + 3 : radius,
          backgroundColor: imageUrl.trim().isEmpty && name.trim().isNotEmpty
              ? _initialColour(name)
              : Theme.of(context).brightness == Brightness.dark ? const Color(0xFF3D3D3D) : const Color(0xFFCCCCCC),
          child: imageUrl.trim().isEmpty
              /* a row the site sent without a picture: the first letter of the name on a colour,
                 and a neutral person glyph when there is no name either */
              ? (name.trim().isEmpty
                  ? Icon(Icons.person, size: radius * 1.2, color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFFB0B3B8) : const Color(0xFF8A8D91))
                  : Text(
                      name.trim().characters.first,
                      key: const ValueKey('avatar_initial'),
                      style: TextStyle(
                        fontSize: radius * 0.9,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ))
              : profileAvatarImageProvider != null
                  ? Image(
                      image: profileAvatarImageProvider!(imageUrl),
                      fit: BoxFit.cover,
                      width: (hasBorder ? radius + 3 : radius) * 2,
                      height: (hasBorder ? radius + 3 : radius) * 2,
                    )
                  : CachedNetworkImage(
            imageUrl: imageUrl,
            memCacheWidth: (radius * 2 * 3).round(),
            imageBuilder: (context, imageProvider) => CircleAvatar(
              radius: radius,
              backgroundColor: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF3D3D3D) : const Color(0xFFCCCCCC),
              backgroundImage: imageProvider, /* the already cached, downscaled image: no second download */
            ),
            /* The placeholder used to be an indeterminate spinner with no size of its own. Inside a
               small circle it is clipped, and what is left of the arc reads as a blue speck stuck to
               the avatar's top edge. A picture that is still loading needs no mark at all, and one
               that failed falls back to the same initial the no-picture case draws. */
            placeholder: (context, url) => const SizedBox.shrink(),
            errorWidget: (context, url, error) => name.trim().isEmpty
                ? Icon(Icons.person,
                    size: radius * 1.2,
                    color: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFFB0B3B8)
                        : const Color(0xFF8A8D91))
                : Text(
                    name.trim().characters.first,
                    style: TextStyle(
                      fontSize: radius * 0.9,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
          ),
        ),
        (isOnline)
            ? Positioned(
                bottom: 0,
                right: 0,
                child: Container(
                  width: 15,
                  height: 15,
                  decoration: BoxDecoration(
                    color: Colors.green,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Theme.of(context).scaffoldBackgroundColor,
                      width: 2,
                    ),
                  ),
                ),
              )
            : const SizedBox.shrink(),
      ],
    );
  }
}

/// A colour that belongs to the person, so the same name always gets the same one.
Color _initialColour(String name) {
  const palette = <Color>[
    Color(0xFF1E88E5),
    Color(0xFF43A047),
    Color(0xFFF4511E),
    Color(0xFF8E24AA),
    Color(0xFF00897B),
    Color(0xFF5E35B1),
    Color(0xFFC62828),
    Color(0xFF6D4C41),
  ];
  var sum = 0;
  for (final unit in name.trim().codeUnits) {
    sum = (sum + unit) % 9973;
  }
  return palette[sum % palette.length];
}
