import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../utilities/story_highlights.dart';
import '../utilities/functions.dart';

/// The highlights row on a profile: the site's highlights as round covers, plus a "New highlight"
/// card on your own profile. The create action is only offered when a caller supplies one; until the
/// site answers for a signed request, tapping the card says plainly that it is not available yet
/// instead of opening a flow that cannot finish.
class ProfileHighlights extends StatefulWidget {
  /// 'me' for the signed-in user, otherwise the numeric user id.
  final String userId;
  final bool isMe;
  final void Function(StoryHighlight)? onOpen;
  final VoidCallback? onNewHighlight;
  /// Bumped by the caller after a highlight is created so the row reads the list again.
  final int reloadToken;

  const ProfileHighlights({
    super.key,
    required this.userId,
    this.isMe = false,
    this.onOpen,
    this.onNewHighlight,
    this.reloadToken = 0,
  });

  @override
  State<ProfileHighlights> createState() => _ProfileHighlightsState();
}

class _ProfileHighlightsState extends State<ProfileHighlights> {
  List<StoryHighlight>? _items;
  String? _loadedFor;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ProfileHighlights old) {
    super.didUpdateWidget(old);
    if (old.userId != widget.userId || old.reloadToken != widget.reloadToken) _load();
  }

  Future<void> _load() async {
    final forUser = widget.userId;
    _loadedFor = forUser;
    List<StoryHighlight> list;
    try {
      list = await StoryHighlightsClient().forUser(forUser);
    } catch (_) {
      list = const [];
    }
    if (!mounted || _loadedFor != forUser) return;
    setState(() => _items = visibleHighlights(list));
  }

  void _notYet() {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(tr('Creating a highlight is not available yet')),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items == null) {
      /* still reading: keep the row out of the layout instead of showing a spinner that jumps */
      return const SizedBox.shrink();
    }
    if (items.isEmpty && !widget.isMe) return const SizedBox.shrink();
    return SizedBox(
      key: const Key('profile_highlights'),
      height: 120,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: [
          if (widget.isMe)
            _HighlightTile(
              key: const Key('highlight_new'),
              label: tr('New highlight'),
              onTap: widget.onNewHighlight ?? _notYet,
              newBadge: true,
            ),
          for (final h in items)
            _HighlightTile(
              key: Key('highlight_${h.id}'),
              label: h.title,
              count: h.count,
              cover: h.cover,
              onTap: widget.onOpen == null ? null : () => widget.onOpen!(h),
            ),
        ],
      ),
    );
  }
}

class _HighlightTile extends StatelessWidget {
  final String label;
  final int count;
  final String cover;
  final VoidCallback? onTap;
  final bool newBadge;

  const _HighlightTile({
    super.key,
    required this.label,
    this.count = 0,
    this.cover = '',
    this.onTap,
    this.newBadge = false,
  });

  @override
  Widget build(BuildContext context) {
    final ring = Theme.of(context).colorScheme.outlineVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 74,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 66,
                height: 66,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: ring, width: 2),
                ),
                clipBehavior: Clip.antiAlias,
                child: newBadge
                    ? Icon(Icons.add, color: Theme.of(context).colorScheme.primary)
                    : (cover.isEmpty
                        ? Icon(Icons.collections_outlined,
                            color: Theme.of(context).colorScheme.outline)
                        : CachedNetworkImage(imageUrl: cover, fit: BoxFit.cover, errorWidget: (_, __, ___) => siteImageFallback())),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              if (count > 0)
                Text('$count',
                    style: TextStyle(
                        fontSize: 11, color: Theme.of(context).colorScheme.outline)),
            ],
          ),
        ),
      ),
    );
  }
}
