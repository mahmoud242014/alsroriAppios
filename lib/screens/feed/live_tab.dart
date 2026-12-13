import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/dock_metrics.dart' show kDockBarHeight;

import '../../utilities/live_api.dart';
import '../../widgets/family_badge.dart' show VerifiedMarks;
import 'live_studio_screen.dart';
import 'live_watch_screen.dart';

/// The Live tab: the site's three rails, its category chips and its rooms, as cards.
///
/// Everything on this screen is data; the video surface is the room screen's job. It refreshes
/// itself every 15 seconds while it is on show, which is what the site side asked for, and it
/// keeps the last good answer on screen instead of blanking when a refresh fails.
class LiveTab extends StatefulWidget {
  /// Called when a card is tapped. The room screen is pushed by whoever owns the tab.
  final void Function(LiveRoom room)? onOpenRoom;
  const LiveTab({super.key, this.onOpenRoom});

  @override
  State<LiveTab> createState() => _LiveTabState();
}

class _LiveTabState extends State<LiveTab> {
  LiveSections? _sections;
  bool _loading = true;
  String? _error;
  String _category = '';
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    /* the site side's own cadence: a live list that is a minute old is a lie */
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) _load(silent: true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = _sections == null);
    try {
      final s = await LiveApi.sections();
      if (!mounted) return;
      setState(() {
        _sections = s;
        _error = null;
        _loading = false;
      });
    } on LiveRefused catch (e) {
      if (!mounted) return;
      setState(() {
        /* the site's own words when it refuses. "Nobody is live right now" is only ever the answer
           to an answer that said the list is empty, never to a refusal: the two looked the same
           while this read statusCode alone. */
        if (_sections == null) {
          _error = e.message.isNotEmpty ? e.message : tr('Could not load. Try again later.');
        }
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        /* a failed refresh keeps what is already on screen */
        if (_sections == null) _error = tr('Could not load. Try again later.');
        _loading = false;
      });
    }
  }

  List<LiveRoom> _pick(List<LiveRoom> rail) =>
      _category.isEmpty ? rail : rail.where((r) => r.categoryId == _category).toList();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null && _sections == null) {
      return Center(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton.tonal(key: const ValueKey('live_retry'), onPressed: _load, child: Text(tr('Retry'))),
        ]),
      );
    }
    final s = _sections;
    if (s == null || s.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(children: [
          const SizedBox(height: 120),
          Center(
            key: const ValueKey('live_empty'),
            child: Text(tr('Nobody is live right now.'), style: TextStyle(color: theme.hintColor)),
          ),
        ]),
      );
    }
    final rails = <(String, List<LiveRoom>)>[
      (tr('Live now'), _pick(s.liveNow)),
      (tr('Most watched'), _pick(s.top)),
      (tr('Following'), _pick(s.following)),
    ];
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: const ValueKey('live_tab_list'),
        padding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          if (s.categories.isNotEmpty)
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  _chip('', tr('All')),
                  for (final c in s.categories) _chip(c.id, c.name),
                ],
              ),
            ),
          for (final (title, rooms) in rails)
            if (rooms.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Row(children: [
                  Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 8),
                  Text('${rooms.length}', style: TextStyle(fontSize: 12, color: theme.hintColor)),
                ]),
              ),
              SizedBox(
                height: 236,
                child: ListView.separated(
                  key: ValueKey('live_rail_$title'),
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: rooms.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, i) => LiveCard(
                    room: rooms[i],
                    onTap: widget.onOpenRoom == null ? null : () => widget.onOpenRoom!(rooms[i]),
                  ),
                ),
              ),
            ],
        ],
      ),
    );
  }

  Widget _chip(String id, String label) {
    final on = _category == id;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        key: ValueKey('live_chip_$id'),
        label: Text(label),
        selected: on,
        onSelected: (_) => setState(() => _category = id),
      ),
    );
  }
}

/// One live room card: cover, a live badge, the host, the title, the category and the viewers.
class LiveCard extends StatelessWidget {
  final LiveRoom room;
  final VoidCallback? onTap;
  const LiveCard({super.key, required this.room, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 150,
      child: InkWell(
        key: ValueKey('live_card_${room.postId}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Stack(children: [
              SizedBox(
                width: 150,
                height: 176,
                child: room.cover.isEmpty
                    ? Container(color: theme.colorScheme.surfaceContainerHighest)
                    : CachedNetworkImage(imageUrl: room.cover, fit: BoxFit.cover),
              ),
              Positioned(
                top: 8,
                left: 8,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration:
                        BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(6)),
                    child: Text(tr('LIVE'),
                        style: const TextStyle(
                            color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                  ),
                  /* a closed room says so on its card: the person knows before they tap that they
                     will have to ask to get in */
                  if (room.privacy == 'closed') ...[
                    const SizedBox(width: 6),
                    Container(
                      key: ValueKey('live_card_closed_${room.postId}'),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(
                          color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.lock, size: 11, color: Colors.white),
                        const SizedBox(width: 3),
                        Text(tr('Closed'),
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  ],
                ]),
              ),
              Positioned(
                bottom: 8,
                left: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.visibility, size: 12, color: Colors.white),
                    const SizedBox(width: 3),
                    Text('${room.viewers}',
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 6),
          Text(room.title.isEmpty ? tr('Live') : room.title,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
          Row(children: [
            Flexible(
              child: Text(room.hostName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: theme.hintColor)),
            ),
            if (room.hostVerified) ...[
              const SizedBox(width: 3),
              VerifiedMarks(verified: true, size: 12, color: theme.colorScheme.primary),
            ],
          ]),
        ]),
      ),
    );
  }
}

/// The Live tab as it is reached from the app: the rails, a card that opens the room natively, and
/// the way to go live from the app.
class LiveTabPage extends StatelessWidget {
  const LiveTabPage({super.key});

  @override
  Widget build(BuildContext context) {
    /* the dock is drawn over the screen, so the list and its button keep clear of it: the go-live
       button sat half under the bar and could not be tapped where it looked tappable */
    /* the dock's own reservation, not the raw system inset: the overlay that draws the bar sets
       padding.bottom to its height plus the safe area, and the raw inset alone left the go-live
       button under the bar on a phone with a home indicator */
    final dock = MediaQuery.paddingOf(context).bottom + kDockBarHeight;
    return Stack(children: [
      Padding(
        padding: EdgeInsets.only(bottom: dock),
        child: LiveTab(
          onOpenRoom: (room) => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => LiveWatchScreen(postId: room.postId))),
        ),
      ),
      Positioned(
        right: 16,
        bottom: dock + 16,
        child: FloatingActionButton.extended(
          key: const ValueKey('live_go_live'),
          heroTag: 'live_go_live',
          onPressed: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const LiveStudioScreen())),
          icon: const Icon(Icons.videocam),
          label: Text(tr('Go live')),
        ),
      ),
    ]);
  }
}

/// Whether the live door is shipped in this build.
///
/// Off until a build has proven a publish on a real Android runtime (an emulator with a camera, or
/// a phone): the app's live screens had never published a frame outside this machine, and a button
/// that ends in "the camera could not start" is worse than no button at all.
const bool kLiveDoorShipped = bool.fromEnvironment('LIVE_DOOR', defaultValue: false);

/// The flag the header reads. Same value as [kLiveDoorShipped] in a build; a seam so the door can
/// be rendered in a test that is not a live-enabled build.
bool liveDoorShipped = kLiveDoorShipped;

/// The live section as its own screen, reachable from the feed header.
///
/// The room list and the go-live button already existed inside Explore, which is where nobody
/// looked for them. This is the door: the same list, its own title, and the same two actions.
class LiveHomeScreen extends StatelessWidget {
  const LiveHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        key: const ValueKey('live_home_appbar'),
        title: Text(tr('Live')),
      ),
      body: const LiveTabPage(),
    );
  }
}
