import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// One tab of the profile's row: the view name the site uses, and the label it shows.
class ProfileTabSpec {
  final String view;
  final String labelKey;

  /// A tab the site has no route for yet: it draws in the row and opens nothing, rather than
  /// opening an empty screen that looks broken.
  final bool placeholder;

  const ProfileTabSpec(this.view, this.labelKey, {this.placeholder = false});
}

/// The row, in his order. Memories is a placeholder until the site has a memories route.
const profileTabRow = <ProfileTabSpec>[
  ProfileTabSpec('all', 'All'),
  ProfileTabSpec('reels', 'Reels'),
  ProfileTabSpec('photos', 'Photos'),
  ProfileTabSpec('memories', 'Memories', placeholder: true),
  ProfileTabSpec('events', 'Events'),
];

/// The site's remaining views, kept behind the row's More button: they are screens that work
/// today, and dropping them to match the reference would take them away.
const profileTabMore = <ProfileTabSpec>[
  ProfileTabSpec('friends', 'Friends'),
  ProfileTabSpec('videos', 'Videos'),
  ProfileTabSpec('blogs', 'Blogs'),
  ProfileTabSpec('products', 'Store'),
  ProfileTabSpec('pages', 'Pages'),
  ProfileTabSpec('groups', 'Groups'),
];

/// The profile's tab row: one scrolling line, the active tab in a filled pill.
///
/// Every tab is built up front, so a tab is never a scroll away, and the row scrolls instead of
/// wrapping: a wrapped row changes height as the labels change length, which moves the whole
/// screen under the thumb.
class ProfileTabRow extends StatelessWidget {
  final String active;
  final ValueChanged<String> onSelect;
  final VoidCallback? onMore;

  const ProfileTabRow({
    super.key,
    this.active = 'all',
    required this.onSelect,
    this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.72);

    return SizedBox(
      height: 46,
      child: ListView(
        key: const ValueKey('profile-tabs'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (final t in profileTabRow)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Center(child: _pill(t, primary, muted)),
            ),
          if (onMore != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Center(
                child: IconButton(
                  key: const ValueKey('profile-tab-more'),
                  onPressed: onMore,
                  visualDensity: VisualDensity.compact,
                  tooltip: tr('More'),
                  icon: Icon(Icons.more_horiz, size: 20, color: muted),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _pill(ProfileTabSpec t, Color primary, Color muted) {
    final selected = t.view == active;
    return Material(
      color: selected ? primary.withValues(alpha: 0.16) : Colors.transparent,
      shape: const StadiumBorder(),
      child: InkWell(
        key: ValueKey('profile-tab-${t.view}'),
        customBorder: const StadiumBorder(),
        onTap: () => onSelect(t.view),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            tr(t.labelKey),
            maxLines: 1,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? primary : muted,
            ),
          ),
        ),
      ),
    );
  }
}
