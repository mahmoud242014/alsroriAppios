import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../utilities/managed_pages.dart';

/// Who a message or a comment is written as: the person, or one of the pages they administer.
///
/// One picker for every surface that can speak as a page, so the choice looks and behaves the same
/// in the composer of a post's comments and in the chat box. Null means the person themselves.
Future<ManagedPage?> showIdentityPicker(
  BuildContext context, {
  required List<ManagedPage> pages,
  required String meName,
  required String mePicture,
  required ManagedPage? current,
}) {
  return showModalBottomSheet<ManagedPage?>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      return SafeArea(
        /* eight pixels under the last row: a sheet whose last tile touches the screen's edge looks
           cut off, and the gesture inset is not there on every device */
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 8), children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            /* the sheet's own heading, at full ink: the muted titleMedium reads as a disabled label
               above rows that are darker than it */
            child: Text(tr('Send as'),
                style: theme.textTheme.titleMedium
                    ?.copyWith(color: theme.colorScheme.onSurface)),
          ),
          ListTile(
            key: const ValueKey('identity_me'),
            leading: IdentityAvatar(picture: mePicture, name: meName),
            /* the tick sits beside the name it marks, not out at the sheet's far edge where it
               belongs to no row in particular */
            title: _titleWithTick(theme, meName.isEmpty ? tr('You') : meName, current == null),
            subtitle: Text(tr('Account')),
            onTap: () => Navigator.pop(ctx),
          ),
          const Divider(height: 1),
          for (final page in pages)
            ListTile(
              key: ValueKey('identity_page_${page.id}'),
              leading: IdentityAvatar(picture: page.picture, name: page.name),
              title: _titleWithTick(theme, page.name, current?.id == page.id),
              subtitle: Text(tr('Page')),
              onTap: () => Navigator.pop(ctx, page),
            ),
        ]),
      );
    },
  );
}

/// A row's name with the tick of the chosen identity right beside it.
Widget _titleWithTick(ThemeData theme, String name, bool chosen) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        if (chosen) ...[
          const SizedBox(width: 6),
          Icon(Icons.check, size: 18, color: theme.colorScheme.primary),
        ],
      ],
    );

/// The line above an input box: who the next thing will be written as, and a tap to change it.
///
/// Drawn only when there is a page to choose, so someone who administers nothing sees the input box
/// exactly as before.
class IdentityBar extends StatelessWidget {
  final List<ManagedPage> pages;
  final ManagedPage? current;
  final String meName;
  final String mePicture;
  final VoidCallback? onTap;
  final String label;
  const IdentityBar({
    super.key,
    required this.pages,
    required this.current,
    required this.meName,
    required this.mePicture,
    required this.onTap,
    this.label = 'Send as',
  });

  @override
  Widget build(BuildContext context) {
    if (pages.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final name = current?.name ?? (meName.isEmpty ? tr('You') : meName);
    return InkWell(
      key: const ValueKey('identity_bar'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 2),
        child: Row(children: [
          IdentityAvatar(picture: current?.picture ?? mePicture, name: name, size: 22),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              '${tr(label)} $name',
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          const Icon(Icons.expand_more, size: 18),
        ]),
      ),
    );
  }
}

/// The round picture an identity is drawn with, with the name's initial when there is none.
/// Where an avatar's picture comes from. Null asks the cache; a test hands the real bytes so a
/// render can show the page's own picture without a network, which is the only way to prove the
/// picture path on a machine that cannot reach the CDN.
@visibleForTesting
ImageProvider Function(String url)? identityAvatarImageProvider;

class IdentityAvatar extends StatelessWidget {
  final String picture;
  final String name;
  final double size;
  const IdentityAvatar({super.key, required this.picture, required this.name, this.size = 28});

  @override
  Widget build(BuildContext context) {
    final url = picture.trim();
    final initial = name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();
    Widget fallback() => ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Center(
              child: Text(initial,
                  style: TextStyle(fontSize: size * 0.45, fontWeight: FontWeight.w600))),
        );
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: url.isEmpty
            ? fallback()
            : identityAvatarImageProvider != null
                ? Image(
                    image: identityAvatarImageProvider!(url),
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => fallback(),
                  )
                : CachedNetworkImage(
                    imageUrl: url,
                    fit: BoxFit.cover,
                    /* the initial while the picture loads and if it never arrives: an avatar that
                       draws nothing until a network answer is a hole where a person's face should
                       be */
                    placeholder: (_, __) => fallback(),
                    errorWidget: (_, __, ___) => fallback(),
                  ),
      ),
    );
  }
}
