import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../utilities/arabic_digits.dart';
import 'family_badge.dart';

/// The top of a profile, built to his reference: the cover, the avatar over it, and one centred
/// column underneath.
///
/// Everything here is a shape, not a decision: the counts are formatted by the one formatter the
/// dashboard uses too, and the two buttons carry different labels for the owner and for a visitor,
/// because the reference does and because showing a visitor's buttons to the owner is how a profile
/// stops making sense.
class ProfileHeader extends StatelessWidget {
  final String cover;
  final String avatar;
  final String name;
  final String handle;

  /// The blue tick, from the same payload the post cards read.
  final bool verified;

  /// The separate family mark. One implementation for both: VerifiedMarks draws the pair here
  /// exactly as it does on a post, so a member cannot show one mark on a post and another here.
  final bool family;
  final String bio;

  /// One line of details under the bio, already assembled by the caller (work, place, handle).
  final List<ProfileHeaderDetail> details;

  final int followers;
  final int following;
  final int posts;

  /// True when the person looking is the owner: the buttons and the camera badges change with it.
  final bool mine;

  final ImageProvider Function(String url)? imageProvider;
  final VoidCallback? onCoverTap;
  final VoidCallback? onAvatarTap;
  final VoidCallback? onChevron;
  final VoidCallback? onPrimary;

  /// What the primary button says for a visitor. Follow and Following are different states and the
  /// button has to say which one it is in.
  final String primaryLabel;
  final VoidCallback? onSecondary;

  /// The note pill is a placeholder until the site has a note route: it draws only when a note is
  /// given, so an empty pill never sits on the header.
  final String note;

  /// The words, resolved by the caller. A render or a test passes the bundle's own map, so what it
  /// draws does not depend on an async loader having finished.
  final String Function(String)? translate;

  const ProfileHeader({
    super.key,
    required this.cover,
    required this.avatar,
    required this.name,
    this.handle = '',
    this.verified = false,
    this.family = false,
    this.bio = '',
    this.details = const [],
    this.followers = 0,
    this.following = 0,
    this.posts = 0,
    this.mine = false,
    this.imageProvider,
    this.onCoverTap,
    this.onAvatarTap,
    this.onChevron,
    this.onPrimary,
    this.primaryLabel = '',
    this.onSecondary,
    this.note = '',
    this.translate,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = translate ?? tr;
    /* secondary text at a tone that stays legible at arm's length, rather than the theme's
       palest grey: the reference keeps its secondary text readable */
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.72);
    ImageProvider? pic(String url) {
      if (url.isEmpty) return null;
      return imageProvider?.call(url) ??
          CachedNetworkImageProvider(url, maxWidth: 400);
    }

    return Column(mainAxisSize: MainAxisSize.min, children: [
      /* cover with the avatar overlapping it, the way the reference stacks them */
      SizedBox(
        height: cover.isEmpty ? 96 : 200,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.bottomCenter,
          children: [
            Positioned.fill(
              child: GestureDetector(
                key: const ValueKey('profile-cover-tap'),
                behavior: HitTestBehavior.opaque,
                onTap: onCoverTap,
                child: cover.isEmpty
                    ? Container(
                        key: const ValueKey('profile_cover_placeholder'),
                        color: theme.colorScheme.surfaceContainerHighest,
                        /* the glyph sits at the start of a thin band, clear of the note pill that
                           lands in the middle of it */
                        alignment: AlignmentDirectional.centerStart,
                        padding: const EdgeInsetsDirectional.only(start: 18),
                        child: Icon(Icons.photo_outlined,
                            size: 30, color: muted.withValues(alpha: 0.5)),
                      )
                    : (imageProvider != null
                        ? Image(image: imageProvider!(cover), fit: BoxFit.cover)
                        : CachedNetworkImage(
                            imageUrl: cover, fit: BoxFit.cover)),
              ),
            ),
            if (mine)
              PositionedDirectional(
                /* the corner his reference uses: in a right-to-left layout start is the right */
                start: 10,
                top: 10,
                child: _Badge(
                  key: const ValueKey('profile-cover-camera'),
                  icon: Icons.photo_camera_outlined,
                  onTap: null,
                  tooltip: t('Editing your profile is not available yet'),
                ),
              ),
            if (note.isNotEmpty)
              Positioned(
                bottom: cover.isEmpty ? 42 : 70,
                child: Container(
                  key: const ValueKey('profile-note-pill'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(20)),
                  child: Text(note,
                      style:
                          const TextStyle(color: Colors.white, fontSize: 13)),
                ),
              ),
            Positioned(
              bottom: -56,
              child: Stack(clipBehavior: Clip.none, children: [
                GestureDetector(
                  key: const ValueKey('profile-avatar-tap'),
                  onTap: onAvatarTap,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                        color: theme.scaffoldBackgroundColor,
                        shape: BoxShape.circle,
                        /* a gap in the page's own colour, and a hairline edge: the gap is what the
                           reference has, and the hairline is what stops the circle dissolving into
                           a cover that is the same tone as the page - the flat cut he saw */
                        border: Border.all(
                            color: theme.colorScheme.onSurface
                                .withValues(alpha: 0.18),
                            width: 1.5)),
                    child: CircleAvatar(
                      radius: 52,
                      backgroundColor:
                          theme.colorScheme.surfaceContainerHighest,
                      backgroundImage: pic(avatar),
                      child: avatar.isEmpty
                          ? const Icon(Icons.person, size: 48)
                          : null,
                    ),
                  ),
                ),
                if (mine)
                  PositionedDirectional(
                    end: 0,
                    bottom: 4,
                    child: _Badge(
                      key: const ValueKey('profile-avatar-camera'),
                      icon: Icons.photo_camera_outlined,
                      size: 30,
                      onTap: null,
                      tooltip: t('Editing your profile is not available yet'),
                    ),
                  ),
              ]),
            ),
          ],
        ),
      ),
      const SizedBox(height: 64),
      /* name row, centred: the name, the mark, and the chevron that opens the rest */
      /* the row gets the height its line height needs: a 24px w800 line at height 1.2 clipped its
         ascenders, which read as the name not painting at all */
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 6, 24, 2),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Flexible(
            child: Text(
              name,
              key: const ValueKey('profile_name'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              /* no explicit colour: the only version of this row that painted in the render was the
               one that took the theme's own text colour, and an explicit one made it vanish */
              style: const TextStyle(
                  fontSize: 24, fontWeight: FontWeight.w800, height: 1.4),
            ),
          ),
          if (verified || family)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 6),
              child: VerifiedMarks(
                  verified: verified, family: family, size: 18, badgeSize: 22),
            ),
          IconButton(
            key: const ValueKey('profile-name-chevron'),
            onPressed: onChevron,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.keyboard_arrow_down, size: 22),
          ),
        ]),
      ),
      /* counts, centred, in the same formatter the dashboard uses */
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(
                text: formatCount(followers),
                style: const TextStyle(fontWeight: FontWeight.w700)),
            TextSpan(
                text: ' ${t('followers')}', style: TextStyle(color: muted)),
            const TextSpan(text: '  ·  '),
            TextSpan(
                text: formatCount(following),
                style: const TextStyle(fontWeight: FontWeight.w700)),
            TextSpan(
                text: ' ${t('following')}', style: TextStyle(color: muted)),
            const TextSpan(text: '  ·  '),
            TextSpan(
                text: formatCount(posts),
                style: const TextStyle(fontWeight: FontWeight.w700)),
            TextSpan(text: ' ${t('posts')}', style: TextStyle(color: muted)),
          ]),
          key: const ValueKey('profile_header_counts'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: muted, height: 1.4),
        ),
      ),
      if (bio.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 10, 28, 0),
          child: Text(
            bio,
            key: const ValueKey('profile_bio'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, height: 1.45),
          ),
        ),
      if (details.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 4,
            children: [
              for (final d in details)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(d.icon, size: 15, color: muted),
                  const SizedBox(width: 4),
                  Text(d.text,
                      style: TextStyle(fontSize: 13, color: muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ]),
            ],
          ),
        ),
      /* the two equal buttons: the owner's pair, or the visitor's */
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Row(children: [
          Expanded(
            child: SizedBox(
              height: 44,
              child: FilledButton.icon(
                key: const ValueKey('profile_primary_action'),
                onPressed: onPrimary,
                icon: Icon(
                    mine ? Icons.dashboard_outlined : Icons.person_add_alt_1,
                    size: 18),
                label: Text(
                    mine
                        ? t('Dashboard')
                        : (primaryLabel.isEmpty ? t('Follow') : primaryLabel),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SizedBox(
              height: 44,
              child: FilledButton.icon(
                key: const ValueKey('profile_secondary_action'),
                /* the reference's second button is the same shape as the first in a muted grey,
                   not the theme's accent: a tonal button picked a colour of its own */
                style: FilledButton.styleFrom(
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  foregroundColor: theme.colorScheme.onSurface,
                ),
                onPressed: onSecondary,
                icon: Icon(mine ? Icons.add : Icons.chat_bubble_outline,
                    size: 18),
                label: Text(t(mine ? 'Create' : 'Message'),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
          ),
        ]),
      ),
    ]);
  }
}

/// One item of the details line under the bio.
class ProfileHeaderDetail {
  final IconData icon;
  final String text;
  const ProfileHeaderDetail(this.icon, this.text);
}

class _Badge extends StatelessWidget {
  final IconData icon;
  final double size;
  final VoidCallback? onTap;
  final String tooltip;
  const _Badge(
      {super.key,
      required this.icon,
      this.size = 36,
      this.onTap,
      this.tooltip = ''});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black54,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, size: size * 0.5, color: Colors.white),
          ),
        ),
      ),
    );
  }
}
