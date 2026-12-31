import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/identity_provider.dart';
import 'identity_picker.dart';

/// The line that says the app is speaking as a page, and the one tap back to the person.
///
/// One widget, drawn wherever the person could forget which name their next word goes out under:
/// the menu, and the top of a conversation. The site draws the same strip, with the same two
/// sentences, so the app and the site say the same thing at the same moment.
///
/// The keys are passed in because the menu and a conversation can be on screen at the same time,
/// and two widgets under one key are a defect in any test that looks for it.
class PageIdentityStrip extends ConsumerWidget {
  const PageIdentityStrip({
    super.key,
    this.stripKey = 'identity_page_strip',
    this.textKey = 'identity_page_strip_text',
    this.backKey = 'identity_back_to_me',
    this.margin = const EdgeInsets.only(top: 10),
    this.showAvatar = false,
    this.background,
    this.ink,
    this.dense = false,
  });

  final String stripKey;
  final String textKey;
  final String backKey;
  final EdgeInsets margin;

  /// The page's own picture beside the sentence, for the surfaces that have the room: the site's
  /// chat header shows the page, not only its name.
  final bool showAvatar;

  /// The menu draws the strip on its own panel colours, so a dark build keeps the menu's surface
  /// instead of the theme's; a conversation leaves both empty and takes the theme's.
  final Color? background;
  final Color? ink;

  /// One row instead of two, for the top of a conversation: the chat needs the height for its
  /// messages, and the sentence and the way back still read at full size on one line.
  final bool dense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(activeIdentityProvider);
    if (page == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    /* the theme's own ink, never a literal white: a colour written by hand stops following the
       theme the moment the person switches it */
    final inkColor = ink ?? scheme.onSurface;
    return Container(
      key: ValueKey(stripKey),
      margin: margin,
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: background ?? scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.45)),
      ),
      child: dense
          ? Row(children: [
              if (showAvatar) ...[
                IdentityAvatar(picture: page.picture, name: page.name, size: 24),
                const SizedBox(width: 8),
              ] else ...[
                Icon(Icons.flag, size: 15, color: scheme.primary),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(tr('Speaking as %1').replaceFirst('%1', page.name),
                    key: ValueKey(textKey),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: inkColor, fontSize: 12, fontWeight: FontWeight.w700)),
              ),
              TextButton(
                key: ValueKey(backKey),
                style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8)),
                onPressed: () => ref.read(activeIdentityProvider.notifier).clear(),
                child: Text(tr('Back to my account'), style: const TextStyle(fontSize: 11.5)),
              ),
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (showAvatar) ...[
            IdentityAvatar(picture: page.picture, name: page.name, size: 26),
            const SizedBox(width: 8),
          ] else ...[
            Icon(Icons.flag, size: 15, color: scheme.primary),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(tr('Speaking as %1').replaceFirst('%1', page.name),
                key: ValueKey(textKey),
                /* the whole sentence, on two lines when it needs them: a cut page name says
                   less than nothing */
                maxLines: 2,
                style: TextStyle(color: inkColor, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ]),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(
            key: ValueKey(backKey),
            onPressed: () => ref.read(activeIdentityProvider.notifier).clear(),
            child: Text(tr('Back to my account'), style: const TextStyle(fontSize: 11.5)),
          ),
        ),
      ]),
    );
  }
}
