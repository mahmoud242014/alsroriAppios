import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/live_api.dart';
import '../../widgets/family_badge.dart' show VerifiedMarks;
import 'live_studio_screen.dart';
import 'live_watch_screen.dart';
import '../../utilities/functions.dart';

/// The Live tab, divided the way the site divides it: a hero with the word مباشر and the way to
/// start a broadcast, three tabs (live now, most watched, the people you follow) each with its
/// count, the category chips with theirs, and the rooms as cards.
///
/// Everything on this screen is data; the video surface is the room screen's job. It refreshes
/// itself every 15 seconds while it is on show, which is what the site side asked for, and it
/// keeps the last good answer on screen instead of blanking when a refresh fails.
class LiveTab extends StatefulWidget {
  /// Called when a card is tapped. The room screen is pushed by whoever owns the tab.
  final void Function(LiveRoom room)? onOpenRoom;

  /// Called by the hero's button and by the empty state's invitation to start one.
  final VoidCallback? onGoLive;

  const LiveTab({super.key, this.onOpenRoom, this.onGoLive});

  @override
  State<LiveTab> createState() => _LiveTabState();
}

/// The three rails the site shows as tabs, in the site's order.
enum LiveRail { now, top, following }

class _LiveTabState extends State<LiveTab> {
  LiveSections? _sections;
  bool _loading = true;
  String? _error;
  String _category = '';
  LiveRail _rail = LiveRail.now;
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

  List<LiveRoom> _railRooms(LiveSections s) => switch (_rail) {
        LiveRail.now => _pick(s.liveNow),
        LiveRail.top => _pick(s.top),
        LiveRail.following => _pick(s.following),
      };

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
    if (s == null) {
      return Center(child: Text(tr('Could not load. Try again later.')));
    }
    final rooms = _railRooms(s);
    final width = (MediaQuery.sizeOf(context).width - 12 - 12 - 10) / 2;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: const ValueKey('live_tab_list'),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        children: [
          _hero(theme),
          const SizedBox(height: 10),
          _railTabs(theme, s),
          if (s.categories.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _chip('', tr('All')),
                  for (final c in s.categories) _chip(c.id, c.count > 0 ? '${c.name} ${c.count}' : c.name),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (rooms.isEmpty)
            _empty(theme)
          else
            Wrap(
              spacing: 10,
              runSpacing: 12,
              children: [
                for (final room in rooms)
                  LiveCard(
                    room: room,
                    width: width,
                    onTap: widget.onOpenRoom == null ? null : () => widget.onOpenRoom!(room),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// The site's hero: the word مباشر with a live dot, and the way to start one.
  Widget _hero(ThemeData theme) {
    return Row(children: [
      Container(
        width: 8,
        height: 8,
        decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
      ),
      const SizedBox(width: 8),
      Text(tr('Live'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
      const Spacer(),
      FilledButton.tonalIcon(
        key: const ValueKey('live_go_live'),
        onPressed: widget.onGoLive,
        icon: const Icon(Icons.videocam, size: 18),
        label: Text(tr('Go live')),
      ),
    ]);
  }

  /// The site's three tabs, in its order, each with the number of rooms behind it.
  Widget _railTabs(ThemeData theme, LiveSections s) {
    final items = <(LiveRail, String, int)>[
      (LiveRail.now, tr('Live now'), _pick(s.liveNow).length),
      (LiveRail.top, tr('Most watched'), _pick(s.top).length),
      (LiveRail.following, tr('Following'), _pick(s.following).length),
    ];
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final (rail, label, count) in items)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                key: ValueKey('live_rail_${rail.name}'),
                onTap: () => setState(() => _rail = rail),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: _rail == rail
                        ? theme.colorScheme.primary
                        : theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(label,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: _rail == rail ? theme.colorScheme.onPrimary : null)),
                    if (count > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                            color: _rail == rail ? theme.colorScheme.onPrimary : theme.colorScheme.primary,
                            borderRadius: BorderRadius.circular(9)),
                        child: Text('$count',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: _rail == rail ? theme.colorScheme.primary : theme.colorScheme.onPrimary)),
                      ),
                    ],
                  ]),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The site's own words for an empty tab, and a way out of it on the first one.
  Widget _empty(ThemeData theme) {
    final following = _rail == LiveRail.following;
    return Padding(
      key: const ValueKey('live_empty'),
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(children: [
        Icon(following ? Icons.group_outlined : Icons.sensors_off, size: 44, color: theme.hintColor),
        const SizedBox(height: 12),
        Text(following ? tr('No one you follow is live right now.') : tr('Nobody is live right now.'),
            textAlign: TextAlign.center, style: TextStyle(color: theme.hintColor)),
        if (!following) ...[
          const SizedBox(height: 14),
          FilledButton.tonal(
            key: const ValueKey('live_start_first'),
            onPressed: widget.onGoLive,
            child: Text(tr('Start a live yourself')),
          ),
        ],
      ]),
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

  /// Two cards fit a phone's width; the cover keeps the site's 150x176 shape at any size.
  final double width;
  const LiveCard({super.key, required this.room, this.onTap, this.width = 150});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: width,
      child: InkWell(
        key: ValueKey('live_card_${room.postId}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Stack(children: [
              SizedBox(
                width: width,
                height: width * 176 / 150,
                child: room.cover.isEmpty
                    ? Container(color: theme.colorScheme.surfaceContainerHighest)
                    : CachedNetworkImage(imageUrl: room.cover, fit: BoxFit.cover, errorWidget: (_, __, ___) => siteImageFallback(icon: Icons.live_tv_outlined, size: 40)),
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
                        Text(tr('Locked'),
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
    /* the go-live button lives in the tab's own header now: the floating one sat under the dock on
       a phone with a home indicator, and a button you cannot tap is worse than no button */
    return LiveTab(
      onOpenRoom: (room) => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => LiveWatchScreen(postId: room.postId))),
      onGoLive: () => Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const LiveStudioScreen())),
    );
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
