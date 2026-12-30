import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// One tab of the profile's row: the view name the site uses, and the label it shows.
class ProfileTabSpec {
  final String view;
  final String labelKey;

  const ProfileTabSpec(this.view, this.labelKey);
}

/// The row, in his order. Memories is back now that the site has a route behind it
/// (`profile/memories`), so the tab opens the member's archive instead of nothing.
/// The site's own row, in its own order, read off a profile page on 24 Dec 2026:
/// الحائط · الأصدقاء · الصور · ذكريات · الفيديوهات · المدونات · السوق · الصفحات · المجموعات · المناسبات.
/// Reels is not a tab there any more; the site shows reels in its own section under the wall.
/// The words are the site's own: the first tab is the wall (الحائط), the shop tab is the market
/// (السوق), and blogs are المدونات.
const profileTabRow = <ProfileTabSpec>[
  ProfileTabSpec('all', 'Wall'),
  ProfileTabSpec('friends', 'Friends'),
  ProfileTabSpec('photos', 'Photos'),
  ProfileTabSpec('memories', 'Memories'),
  ProfileTabSpec('videos', 'Videos'),
  ProfileTabSpec('blogs', 'Blogs'),
  ProfileTabSpec('products', 'Market'),
  ProfileTabSpec('pages', 'Pages'),
  ProfileTabSpec('groups', 'Groups'),
  ProfileTabSpec('events', 'Events'),
];

/// The site's remaining views, kept behind the row's More button: they are screens that work
/// today, and dropping them to match the reference would take them away.
/// Nothing is left behind the More button: every view the site lists is in the row above.
const profileTabMore = <ProfileTabSpec>[];

/// The profile's tab row: one line, the active tab in a filled pill.
///
/// The row scrolls rather than wrapping, so its height never changes as the labels change length,
/// and the active tab is scrolled into view when the row settles: a row that opens showing الكل and
/// hides الفعاليات off the edge is the same defect as a clipped label.
class ProfileTabRow extends StatefulWidget {
  final String active;
  final ValueChanged<String> onSelect;
  final VoidCallback? onMore;

  /// The words, resolved by the caller: a widget test passes its own map.
  final String Function(String)? translate;

  const ProfileTabRow({
    super.key,
    this.active = 'all',
    required this.onSelect,
    this.onMore,
    this.translate,
  });

  @override
  State<ProfileTabRow> createState() => _ProfileTabRowState();
}

class _ProfileTabRowState extends State<ProfileTabRow> {
  final _keys = <String, GlobalKey>{};

  GlobalKey _keyFor(String view) => _keys.putIfAbsent(view, () => GlobalKey());

  @override
  void initState() {
    super.initState();
    _scrollActiveIntoView();
  }

  @override
  void didUpdateWidget(ProfileTabRow old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _scrollActiveIntoView();
  }

  /// After the frame, bring the active pill fully into view without animation: the row should open
  /// already showing it.
  void _scrollActiveIntoView() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[widget.active]?.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(ctx,
          alignment: 0.5, duration: Duration.zero, alignmentPolicy: ScrollPositionAlignmentPolicy.explicit);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.translate ?? tr;
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.72);

    /* a scrolling Row, not a ListView: a lazy list only builds the tabs near the edge, so the
       tabs past the screen did not exist to be measured or reached by a key, and a label that
       was cut off past the edge could not be checked at all. Ten short labels cost nothing. */
    return SizedBox(
      height: 46,
      /* the tabs run past the screen, so both ends fade instead of a label being cut in half: the
         fade is the sign that the row scrolls */
      child: ShaderMask(
        shaderCallback: (rect) => const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
          stops: [0, 0.04, 0.96, 1],
        ).createShader(rect),
        blendMode: BlendMode.dstIn,
        child: SingleChildScrollView(
        key: const ValueKey('profile-tabs'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsetsDirectional.only(start: 8, end: 8),
        child: Row(
          children: [
            for (final spec in profileTabRow)
              Padding(
                key: _keyFor(spec.view),
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Center(child: _pill(spec, primary, muted, t)),
              ),
            if (widget.onMore != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Center(
                  child: IconButton(
                    key: const ValueKey('profile-tab-more'),
                    onPressed: widget.onMore,
                    visualDensity: VisualDensity.compact,
                    tooltip: t('More'),
                    icon: Icon(Icons.more_horiz, size: 20, color: muted),
                  ),
                ),
              ),
          ],
        ),
        ),
      ),
    );
  }

  Widget _pill(ProfileTabSpec spec, Color primary, Color muted, String Function(String) t) {
    final selected = spec.view == widget.active;
    /* the tile is a decorated box, not a Material's colour: a Material given a translucent colour
       here painted it opaque, which turned the active tab into a solid block with its own label
       the same colour on top of it, so the tab read as an empty pill */
    return Material(
      color: Colors.transparent,
      shape: const StadiumBorder(),
      child: Ink(
        decoration: BoxDecoration(
          color: selected ? primary : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: InkWell(
        key: ValueKey('profile-tab-${spec.view}'),
          customBorder: const StadiumBorder(),
          onTap: () => widget.onSelect(spec.view),
          child: Padding(
            /* 12, not 16: five labels have to fit a 360 screen without shrinking the text */
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            child: Text(
              t(spec.labelKey),
              maxLines: 1,
              style: TextStyle(
                fontSize: 14,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected
                    ? Theme.of(context).colorScheme.onPrimary
                    : muted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
