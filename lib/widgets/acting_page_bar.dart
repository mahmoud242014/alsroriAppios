import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utilities/speaking_identity.dart';

/// Whose rows a page-aware screen is showing, said once at the top.
///
/// While a page speaks the site answers that page's rows only (the header does the filtering), so
/// the screen says so instead of leaving the person wondering whose campaigns or groups these are.
/// Nothing is drawn while the person speaks: a bar announcing "you are you" is noise.
class ActingPageBar extends ConsumerWidget {
  final EdgeInsets padding;
  const ActingPageBar({super.key, this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 0)});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final who = ref.watch(speakingIdentityProvider);
    if (!who.isPage) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final initial = who.name.trim().isEmpty ? '?' : who.name.trim().substring(0, 1);
    return Padding(
      padding: padding,
      child: Container(
        key: const ValueKey('acting_page_bar'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: scheme.surface,
            backgroundImage: who.picture.isEmpty ? null : NetworkImage(who.picture),
            child: who.picture.isEmpty
                ? Text(initial,
                    style: TextStyle(fontSize: 12, color: scheme.onSecondaryContainer))
                : null,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text('${tr('Acting as')} ${who.name}',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: scheme.onSecondaryContainer, fontWeight: FontWeight.w600)),
          ),
        ]),
      ),
    );
  }
}
