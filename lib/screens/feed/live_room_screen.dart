import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart' show isTrue, cleanServerText, fullImageUrl;
import '../../utilities/live_api.dart';
import '../../utilities/live_people.dart';
import '../../utilities/unshipped.dart';
import '../../utilities/live_gifts.dart';
import '../../utilities/live_room.dart' as socket_room;
import '../../utilities/money_text.dart';
import '../../utilities/gift_sound.dart';
import '../../widgets/gift_overlay.dart';
import '../../utilities/live_battle_api.dart' show LiveBattle, LiveBattleApi, BattleRefused;
import '../../widgets/live_room_ui.dart';
import '../../widgets/live_battle_bar.dart';
import '../../widgets/live_battle_invite.dart';
import '../../widgets/live_battle_start_sheet.dart';
import 'live_gift_sheet.dart';
import '../../widgets/tab_navigator.dart' show HidesDock;

/// The live room, as a screen: the video surface on top, then three tabs underneath so nothing
/// ever sits on top of the picture.
///
/// The video itself is injected through [videoBuilder]. Until the RTC SDK is in, that builder
/// draws the cover and a live badge; when the SDK lands the same screen passes a real surface and
/// nothing else about the layout changes.
/// Test seam: the socket room the screen listens to for chat. Null builds the real one.
socket_room.LiveRoom Function()? liveSocketRoomFactory;

/// Where the room's cover picture comes from. A test points this at a local image so the blurred
/// fill behind a single tile can be looked at without a network; the app uses the site's URL.
ImageProvider Function(String url)? liveCoverImage;

class LiveRoomScreen extends StatefulWidget {
  final String postId;

  /// Where the video goes. Given the room and whether the room has ended.
  final Widget Function(LiveRoom room, bool ended)? videoBuilder;

  /// A separate surface for each WebRTC publisher, already fitted by its renderer.
  final Widget? Function(String uid, bool fill)? participantVideo;
  final socket_room.LiveRoom? realtimeRoom;
  final VoidCallback? onGuestCamera;
  final bool guestCameraOn;

  /// How often the room is re-read while it is on show.
  final Duration poll;

  /// The incoming stream's own width divided by its height. Null until the media surface reports
  /// one, in which case a portrait frame stands in, because a phone camera is portrait far more often
  /// than not and a wrong landscape guess is exactly the slice-of-forehead defect. A fixed 16:9 frame is what turned a portrait camera
  /// into a thin slice of forehead with a black band under it on the site, so the surface is shaped
  /// to the stream and letterboxed inside its box instead.
  final double? streamAspect;

  /// The host's own camera, drawn in the host tile. The host and the viewer are one screen; this is
  /// the only difference in the picture.
  final Widget Function()? hostVideo;

  /// The host-only controls. They are the studio's callbacks, drawn in the room's own chrome:
  /// ending the live, and the three camera switches. A call bar across the bottom is what the host
  /// saw and rejected, so these sit on the stage where the picture is.
  final VoidCallback? onEndLive;
  final VoidCallback? onToggleMic;
  final VoidCallback? onToggleCamera;
  final VoidCallback? onFlipCamera;

  /// The host's own camera look. Null for a viewer: a look is the host's picture, not the room's.
  final Future<void> Function(String look)? onLook;
  final bool micOn;
  final bool cameraOn;

  /// The broadcast changed hands. Both sides hear it here: the old host as [onDemoted] (it has to
  /// stop publishing and loses the host controls) and the guest who took over as [onPromoted].
  final VoidCallback? onDemoted;
  final VoidCallback? onPromoted;

  const LiveRoomScreen({
    super.key,
    required this.postId,
    this.videoBuilder,
    this.participantVideo,
    this.realtimeRoom,
    this.onGuestCamera,
    this.guestCameraOn = false,
    this.poll = const Duration(seconds: 3),
    this.streamAspect,
    this.hostVideo,
    this.onEndLive,
    this.onToggleMic,
    this.onToggleCamera,
    this.onFlipCamera,
    this.onLook,
    this.micOn = true,
    this.cameraOn = true,
    this.onDemoted,
    this.onPromoted,
  });

  @override
  State<LiveRoomScreen> createState() => _LiveRoomScreenState();
}

class _LiveRoomScreenState extends State<LiveRoomScreen> with SingleTickerProviderStateMixin {
  LiveRoomState? _state;
  final List<LiveComment> _comments = [];

  /// Comments and room notices. Gifts have their own banner on the stage.
  final List<Object> _lines = [];
  final LiveHeartsController _hearts = LiveHeartsController();

  /// Arrivals and likes are feed lines too. Each one is drawn once, tracked by its own id, and the
  /// cursors are the site's own: without them the room repeats every like on every poll.
  final Set<String> _seenNotice = <String>{};
  String _lastHeartId = '';
  String _lastJoinId = '';

  /// The socket side of the room. The site pushes chat over the socket and polls everything else,
  /// so without this a comment waits for the next poll; with it the line lands as it is said.
  socket_room.LiveRoom? _socketRoom;
  StreamSubscription<socket_room.LiveRoomState>? _socketChatSub;
  final Set<String> _socketMids = <String>{};

  /// The battle's clock, ticking between polls. The server owns the number: this only counts it
  /// down for display and is reset by every poll.
  int _battleSeconds = 0;
  Timer? _battleTick;
  final ScrollController _scroll = ScrollController();
  final List<Map> _viewers = [];

  /// Every gift event already drawn or already history, by the event's own id.
  final Set<String> _seenGiftEvents = <String>{};
  final List<LiveGift> _catalog = [];

  /// The site's own most-sent gift ids for this account, kept for the sheet's frequent row.
  List<String> _frequentGiftIds = const [];
  String _lastCommentId = '';
  String _lastGiftId = '';
  final GiftOverlayController _gifts = GiftOverlayController();
  bool _firstPoll = true;
  bool _followBusy = false;
  bool _followConfirmed = false;
  String _pane = 'chat';

  /// The look this host picked, and whether the strip is open. The engine is the truth; this is
  /// what the strip draws.
  String _look = '';
  /* open on arrival for the host: the four looks were behind an icon nobody found, which read as
     "the filters do not exist" */
  bool _looksOpen = true;
  bool _ended = false;
  bool _loading = true;
  String? _error;
  /* how many polls in a row failed, and whether the room on screen has lost the site */
  int _fails = 0;
  bool _lost = false;
  Timer? _timer;
  /* the host's clock: a duration that does not tick is not a duration */
  Timer? _clockTick;
  final _text = TextEditingController();

  /// Who the room says the host is, kept from the previous poll so a change of hands is seen once.
  /// The room read is the site's own answer, so it is what both sides are judged by here.
  bool _hostKnown = false;
  bool _wasHost = false;
  String _hostNote = '';
  Timer? _hostNoteTimer;

  @override
  void initState() {
    super.initState();
    _load();
    _openSocketChat();
    _timer = Timer.periodic(widget.poll, (_) {
      if (mounted && !_ended) _load(silent: true);
    });
    _clockTick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _isHost && !_ended) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _clockTick?.cancel();
    _battleTick?.cancel();
    _doneTimer?.cancel();
    _hostNoteTimer?.cancel();
    _socketChatSub?.cancel();
    if (widget.realtimeRoom == null) {
      _socketRoom?.leave();
      _socketRoom?.dispose();
    }
    _gifts.dispose();
    _hearts.dispose();
    _scroll.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = _state == null);
    try {
      final s = await LiveApi.room(widget.postId,
          lastCommentId: _lastCommentId,
          lastGiftId: _lastGiftId,
          lastHeartId: _lastHeartId,
          lastJoinId: _lastJoinId);
      if (!mounted) return;
      setState(() {
        _state = s;
        _ended = s.ended;
        if (s.catalog.isNotEmpty) {
          _catalog
            ..clear()
            ..addAll(s.catalog);
        }
        /* comments arrive newest-last from the site; keep the ones already shown and add the new.
           A line that came over the socket carries the words but no name and no picture, and the
           site's own copy of that same comment carries both: the line is filled in, never twinned. */
        for (final c in s.comments) {
          if (c.id.isEmpty) continue;
          _absorb(c);
          _lastCommentId = c.id;
        }
        /* Do not replay gifts already in the room when the viewer joins. */
        for (final g in s.events) {
          final n = int.tryParse(g.id) ?? 0;
          final cursor = int.tryParse(_lastGiftId) ?? 0;
          if (n > cursor) _lastGiftId = g.id;
          /* The room's gifts list is one entry per send, so the same gift id repeats by design, and
             a poll that answers with the last few again must not draw them twice. The event's own id
             is what makes one send one animation. */
          if (g.id.isEmpty || !_seenGiftEvents.add(g.id)) continue;
          if (!_firstPoll) {
            _gifts.push(g);
            /* the gift's own sound: the app's one clip, played on arrival and never on the replay
               of a gift that was already in the room when this phone walked in */
            playGiftSound(
                enabled: giftSoundEnabled(context), url: resolveGiftSound(g.sound));
          }
        }
        /* who came in, and who liked: the site prints both in the same column */
        for (final j in s.joins) {
          final id = '${j['id'] ?? ''}';
          if (id.isEmpty || !_seenNotice.add('j$id')) continue;
          _lastJoinId = id;
          _lines.add(j);
        }
        /* Hearts are not chat. Every heart row the poll returns used to become a line reading
           «<name> أعجب بالبث», and a room with thirteen hearts from one member showed thirteen
           identical lines. The hearts float over the picture and the counter counts them; the
           talk carries comments only. The cursor still advances, and a heart the poll brings in
           still beats on the picture. */
        for (final h in s.hearts) {
          final id = '${h['id'] ?? ''}';
          if (id.isEmpty || !_seenNotice.add('h$id')) continue;
          _lastHeartId = id;
          _hearts.beat();
        }
        _syncBattle(s);
        _firstPoll = false;
        _error = null;
        _fails = 0;
        _lost = false;
        _loading = false;
      });
      _watchHostRole(s);
      if (_ended) _timer?.cancel();
    } on LiveRefused catch (e) {
      /* the site's own sentence: a room that was refused is not a network problem */
      if (!mounted) return;
      setState(() {
        _error = e.message.isNotEmpty ? e.message : tr('Could not load. Try again later.');
        _loading = false;
        if (_state != null) _lost = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _fails += 1;
        if (_state == null) {
          _error = tr('Could not load. Try again later.');
        } else if (_fails >= 2) {
          /* the room is on screen but the site stopped answering. A frozen room that still looks
             live is the one thing a viewer must never get: say it instead. */
          _lost = true;
        }
        _loading = false;
      });
    }
  }

  /// A change of hands, seen once per change: the room read names the host, and the screen is what
  /// turns that into the two things a person notices - the host's tools leaving, and the guest's
  /// tools arriving.
  void _watchHostRole(LiveRoomState s) {
    final nowHost = s.meId.isNotEmpty && s.meId == s.room.hostId;
    if (!_hostKnown) {
      _hostKnown = true;
      _wasHost = nowHost;
      return;
    }
    if (_wasHost == nowHost) return;
    _wasHost = nowHost;
    _showHostNote(nowHost
        ? tr('You are the host now')
        : tr('The broadcast was handed over - the guest is the host now'));
    if (nowHost) {
      widget.onPromoted?.call();
    } else {
      widget.onDemoted?.call();
    }
  }

  /// The site's own line, shown over the picture for a few seconds and then gone.
  void _showHostNote(String note) {
    if (!mounted || note.isEmpty) return;
    _hostNoteTimer?.cancel();
    setState(() => _hostNote = note);
    _hostNoteTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _hostNote = '');
    });
  }

  /// Who is at a closed room's door. The host accepts or refuses each one, and can invite somebody
  /// by their username without them asking.
  Future<void> _openRequests(List<Map> requests) async {
    final list = List<Map>.from(requests);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(builder: (context, setSheet) {
        Future<void> decide(Map row, bool accept, {String mode = 'viewer'}) async {
          final uid = '${row['user_id'] ?? ''}';
          if (uid.isEmpty) return;
          try {
            await LiveApi.decideRequest(widget.postId, uid, accept: accept, mode: mode);
            /* the site needs both halves: the HTTP decision records it, and the room's own socket
               is what actually lets the person in (approve) or keeps them out (remove). Doing only
               the first leaves a person accepted on the site and still outside the room. */
            if (accept) {
              _socketRoom?.approve(uid);
            } else {
              _socketRoom?.remove(uid);
            }
            setSheet(() => list.removeWhere((r) => '${r['user_id']}' == uid));
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(context)
                ..removeCurrentSnackBar()
                ..showSnackBar(SnackBar(content: Text(tr('That did not go through. Try again.'))));
            }
          }
        }

        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Text(tr('Requests to enter'),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(tr('No requests right now.'),
                    key: const ValueKey('live_no_requests'),
                    style: const TextStyle(color: Colors.white54, fontSize: 13)),
              )
            else
              for (final row in list) _personRow(
                key: ValueKey('live_request_${row['user_id']}'),
                name: '${row['name'] ?? row['user_name'] ?? ''}',
                picture: '${row['picture'] ?? ''}',
                verified: isTrue(row['verified']),
                /* the site's three answers, in its own order: in as a viewer, in as a guest, refused */
                actions: [
                  (label: tr('Viewer'), key: ValueKey('live_accept_${row['user_id']}'), filled: true, tap: () => decide(row, true)),
                  (label: tr('Guest'), key: ValueKey('live_guest_${row['user_id']}'), filled: false, tap: () => decide(row, true, mode: 'guest')),
                  (label: tr('Refuse'), key: ValueKey('live_refuse_${row['user_id']}'), filled: false, tap: () => decide(row, false)),
                ],
              ),
            const Divider(height: 1),
            /* the box searches live/member_search, which the site answers 404: every search came
               back empty and the invite button beside it had nothing to send */
            if (kLiveStageRequests) _InviteBox(postId: widget.postId),
          ]),
        );
      }),
    );
  }

  /// Who is inside. The host moves a person between viewer and guest, or takes a guest out.
  Future<void> _openMembers(List<Map> members) async {
    final list = List<Map>.from(members);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(builder: (context, setSheet) {
        Future<void> change(Map row, String mode) async {
          final uid = '${row['user_id'] ?? ''}';
          if (uid.isEmpty) return;
          try {
            final ok = mode == 'guest'
                ? await LiveApi.setMode(widget.postId, uid, mode: 'guest')
                : await LiveApi.setMode(widget.postId, uid, mode: 'viewer');
            if (ok) setSheet(() => row['mode'] = mode);
          } catch (_) {/* the row keeps the mode it had: the site did not confirm the change */}
        }

        Future<void> remove(Map row) async {
          final uid = '${row['user_id'] ?? ''}';
          if (uid.isEmpty) return;
          try {
            final ok = await LiveApi.remove(widget.postId, uid);
            if (ok) setSheet(() => list.removeWhere((r) => '${r['user_id']}' == uid));
          } catch (_) {/* stays on the list until the site says otherwise */}
        }

        /* Handing the broadcast over is the site's own socket op, not a room edit: the guest keeps
           his seat, the host uid moves to him, and this side stays in the room as a viewer. */
        void handOver(Map row) {
          final uid = '${row['user_id'] ?? ''}';
          if (uid.isEmpty) return;
          final room = _socketRoom;
          if (room == null) {
            ScaffoldMessenger.of(context)
              ..removeCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(tr('Could not hand over the broadcast. Try again.'))));
            return;
          }
          room.handover(uid);
          ScaffoldMessenger.of(context)
            ..removeCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(tr('The broadcast was handed to the guest'))));
        }

        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Text(tr('Members'),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
            if (list.isEmpty)
              Padding(padding: const EdgeInsets.all(16), child: Text(tr('Nobody is inside yet.'),
                  style: const TextStyle(color: Colors.white54, fontSize: 13)))
            else
              for (final row in list) _personRow(
                key: ValueKey('live_member_${row['user_id']}'),
                name: '${row['name'] ?? row['user_name'] ?? ''}',
                picture: '${row['picture'] ?? ''}',
                verified: isTrue(row['verified']),
                guest: '${row['mode'] ?? 'viewer'}' == 'guest',
                actions: [
                  /* both of these go through live/set-mode, the route the site answers */
                  if (kLiveStageRequests)
                    (label: tr('Viewer'), key: ValueKey('live_member_viewer_${row['user_id']}'), filled: false, tap: () => change(row, 'viewer')),
                  if (kLiveStageRequests)
                    (label: tr('Guest'), key: ValueKey('live_member_guest_${row['user_id']}'), filled: false, tap: () => change(row, 'guest')),
                  /* only a guest who is on the stage can be the other side of a round. The site has
                     no battle route yet, so the button stays off rather than promising a round that
                     never starts. */
                  if (kLiveBattles && '${row['mode'] ?? 'viewer'}' == 'guest' && _battle == null)
                    (label: tr('Battle'), key: ValueKey('live_battle_start_${row['user_id']}'), filled: true, tap: () => _openBattleSheet('${row['user_id']}')),
                  /* the site offers the hand-over on a guest, and only the host can give it */
                  if (_isHost && '${row['mode'] ?? 'viewer'}' == 'guest')
                    (label: tr('Hand over'), key: ValueKey('live_handover_${row['user_id']}'), filled: false, tap: () => handOver(row)),
                  (label: tr('Remove'), key: ValueKey('live_member_remove_${row['user_id']}'), filled: false, tap: () => remove(row)),
                ],
              ),
          ]),
        );
      }),
    );
  }

  /// One person in the host's lists, drawn the way the site draws them: photo, name, and the
  /// answers he can give about that person.
  Widget _personRow({
    Key? key,
    required String name,
    required String picture,
    required List<({String label, Key key, bool filled, VoidCallback tap})> actions,
    bool verified = false,
    bool guest = false,
  }) =>
      Container(
        key: key,
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Row(children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: const Color(0xFF2A2F3A),
            backgroundImage: picture.isEmpty ? null : NetworkImage(picture),
            child: picture.isEmpty
                ? Text(name.isEmpty ? '' : name.characters.first,
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700))
                : null,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Row(children: [
              Flexible(
                child: Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
              ),
              if (verified) ...[
                const SizedBox(width: 3),
                const Icon(Icons.verified, color: Color(0xFF4FA3FF), size: 12),
              ],
              if (guest) ...[
                const SizedBox(width: 4),
                Text(tr('Guest'), style: const TextStyle(color: kLivePink, fontSize: 10.5, fontWeight: FontWeight.w700)),
              ],
            ]),
          ),
          for (final a in actions)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: GestureDetector(
                key: a.key,
                onTap: a.tap,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    color: a.filled ? kLivePink : const Color(0xFF1B2029),
                    border: Border.all(color: a.filled ? kLivePink : const Color(0xFF2A3340)),
                  ),
                  child: Text(a.label,
                      style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
        ]),
      );

  Future<void> _loadViewers() async {
    try {
      final v = await LiveApi.viewers(widget.postId);
      if (mounted) {
        setState(() {
          _viewers
            ..clear()
            ..addAll(v);
        });
      }
    } catch (_) {}
    /* the site's viewers answer can be short: the room's own member list carries everyone the site
       says is inside, with their picture and whether they are a guest. Both are merged by user id,
       so a person is never listed twice and nobody inside is missing from the list. */
    if (!mounted) return;
    setState(() {
      final merged = mergeRoomPeople(_viewers, _state?.members ?? const <Map>[]);
      _viewers
        ..clear()
        ..addAll(merged);
    });
  }

  Future<void> _like() async {
    _hearts.beat();
    try {
      await LiveApi.like(widget.postId, count: 1, targetUid: _aimUid);
    } catch (_) {
      /* the heart already moved; the next poll carries the site's own count */
    }
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    _text.clear();
    try {
      final id = await LiveApi.comment(widget.postId, text, targetUid: _aimUid);
      if (!mounted) return;
      setState(() {
        final meId = _state?.meId ?? '';
        final mine = LiveComment(
            id: id,
            userId: meId,
            name: _nameOfUid(meId),
            picture: _pictureOfUid(meId),
            text: text,
            time: '');
        _comments.add(mine);
        _lines.add(mine);
        if (id.isNotEmpty) _lastCommentId = id;
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('The comment was not sent. Try again.'))));
    }
  }

  Future<void> _openGifts({String giftId = ''}) async {
    final s = _state;
    var catalog = _catalog;
    var wallet = s?.wallet ?? const <String, dynamic>{};
    var frequent = _frequentGiftIds;
    if (catalog.isEmpty || frequent.isEmpty) {
      try {
        final (g, w, _, f) = await LiveApi.gifts();
        catalog = g;
        wallet = w;
        frequent = f;
        _frequentGiftIds = f;
      } catch (_) {}
    }
    if (!mounted) return;
    final raw = wallet['balance'] ?? wallet['wallet_balance'];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      builder: (c) => LiveGiftSheet(
        postId: widget.postId,
        initialGiftId: giftId,
        /* the side of the battle this person picked, otherwise the host: the site credits the
           person the gift was aimed at, and a gift with no target goes to the host */
        targetUid: _aimUid,
        gifts: catalog,
        /* the account's own most-sent gifts, as the site orders them; the sheet falls back to the
           device's history only when the site sends none */
        siteRecentIds: frequent,
        /* the site's own formatting: the balance he reads is the balance he has */
        balanceText: (wallet['balance_formatted'] ?? wallet['wallet_balance_formatted'] ?? '').toString(),
        balanceRaw: raw is num ? raw.toDouble() : double.tryParse('$raw'),
        onSent: (gift) {
          /* the room is re-read after a gift lands: the site reports the gift as an event (which is
             what draws the animation) and the wallet it carries is the current one. Nothing is
             animated here that the site has not confirmed. */
          _load();
        },
      ),
    );
  }

  /// Chat over the site's socket. A failure here is silent on purpose: the poll still carries the
  /// comments, so a socket that cannot open makes the room slower, never wrong.
  Future<void> _openSocketChat() async {
    try {
      final room = widget.realtimeRoom ?? (liveSocketRoomFactory ?? socket_room.LiveRoom.new)();
      _socketRoom = room;
      _socketChatSub = room.states.listen((st) {
        if (!mounted || st.chat.isEmpty) return;
        for (final line in st.chat) {
          if (line.mid.isEmpty || !_socketMids.add(line.mid)) continue;
          setState(() {
            _lines.add(LiveComment(
              id: line.mid,
              userId: line.uid,
              name: _nameOfUid(line.uid),
              picture: _pictureOfUid(line.uid),
              text: line.text,
              time: '',
            ));
          });
          _toEnd();
        }
      });
      if (widget.realtimeRoom == null) await room.join(widget.postId);
    } catch (_) {/* the poll keeps the room honest when the socket cannot open */}
  }

  /// One comment into the talk. The same comment reaches the phone twice: over the socket, which
  /// carries the words and the uid but no name and no picture, and from the site's own list, which
  /// carries all of it. A line already on screen is filled in, never drawn a second time: that is
  /// what left the room with empty circles beside the talk while the viewers list had the photos.
  void _absorb(LiveComment c) {
    if (c.id.isEmpty) return;
    var at = _comments.indexWhere((e) => e.id == c.id);
    if (at < 0 && c.userId.isNotEmpty) {
      /* the socket and the site number the same comment differently, so a line still waiting for
         its picture is recognised by who wrote it and what it says */
      at = _comments.indexWhere((e) => e.picture.isEmpty && e.userId == c.userId && e.text == c.text);
    }
    if (at < 0) {
      _comments.add(c);
      _lines.add(c);
      return;
    }
    final old = _comments[at];
    if (old.name.isNotEmpty && old.picture.isNotEmpty) return;
    final filled = LiveComment(
      id: old.id,
      userId: old.userId.isEmpty ? c.userId : old.userId,
      name: old.name.isEmpty ? c.name : old.name,
      picture: old.picture.isEmpty ? c.picture : old.picture,
      text: old.text,
      time: old.time,
    );
    _comments[at] = filled;
    final li = _lines.indexWhere((e) => e is LiveComment && e.id == old.id);
    if (li >= 0) _lines[li] = filled;
  }

  /// A uid to a picture, from what the room has already told us about that person: the members list
  /// and the viewers list both carry it, and both are the site's own answer.
  String _pictureOfUid(String uid) {
    if (uid.isEmpty) return '';
    for (final c in _comments) {
      if (c.userId == uid && c.picture.isNotEmpty) return c.picture;
    }
    for (final m in _state?.members ?? const <Map>[]) {
      if ('${m['user_id'] ?? ''}' == uid && '${m['picture'] ?? ''}'.isNotEmpty) return '${m['picture']}';
    }
    for (final v in _viewers) {
      if ('${v['user_id'] ?? ''}' == uid && '${v['picture'] ?? ''}'.isNotEmpty) return '${v['picture']}';
    }
    return '';
  }

  /// A uid to a name, from what the room has already told us about that person.
  String _nameOfUid(String uid) {
    if (uid.isEmpty) return '';
    for (final c in _comments) {
      if (c.userId == uid && c.name.isNotEmpty) return c.name;
    }
    for (final m in _state?.members ?? const <Map>[]) {
      if ('${m['user_id'] ?? ''}' == uid) return '${m['name'] ?? ''}';
    }
    return '';
  }

  /// How long the broadcast has run, from the room's own start time, in the site's mm:ss.
  String get _elapsed {
    final raw = _state?.room.startedAt ?? '';
    if (raw.isEmpty) return '';
    var t = DateTime.tryParse(raw);
    if (t == null) {
      final n = int.tryParse(raw);
      if (n == null) return '';
      t = DateTime.fromMillisecondsSinceEpoch(n > 100000000000 ? n : n * 1000);
    }
    var d = DateTime.now().difference(t.toLocal());
    if (d.isNegative) d = Duration.zero;
    String two(int v) => v < 10 ? '0$v' : '$v';
    return d.inHours > 0 ? '${d.inHours}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}' : '${two(d.inMinutes)}:${two(d.inSeconds % 60)}';
  }

  /// The host's picture in its own frame: the stream keeps its ratio inside the cell, so a portrait
  /// camera stays portrait instead of becoming a slice of forehead.
  /// The host's own picture. In a room with a guest the stage is split, so the camera fills its
  /// half; alone in the room it keeps the stream's own frame and is letterboxed like a video.
  Widget _hostMedia(LiveRoom room, {bool fill = false}) {
    /* the host watches their own camera in their own tile, and everything else on this screen is
       the room a viewer sees */
    /* never cover: the picture fits its tile instead of losing its edges to it */
    final rtc = widget.participantVideo?.call(room.hostId, false);
    Widget coverImage({required double blur}) {
      final provider = (liveCoverImage ?? (u) => NetworkImage(u))(room.cover);
      final image = Image(
        image: provider,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black),
      );
      return blur > 0
          ? ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur, tileMode: TileMode.clamp),
              child: image,
            )
          : image;
    }

    /* A viewer can walk in before the host's camera is up: an empty television icon reads as a
       broken room, so the stage says what is happening and keeps a spinner on it. */
    Widget waiting() => ColoredBox(
          key: const ValueKey('live_waiting_for_stream'),
          color: Colors.black,
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              /* a spinner caught in one frame is a dot; the live mark reads as a room that is
                 about to start, in a still and in motion */
              const Icon(Icons.sensors_rounded, color: Colors.white24, size: 34),
              const SizedBox(height: 12),
              Text(tr('Waiting for the broadcast'),
                  style: const TextStyle(
                      color: Colors.white70, fontSize: 14.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(tr('The host has not started yet.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white38, fontSize: 12.5)),
            ]),
          ),
        );
    Widget cover() => room.cover.isEmpty
        ? const ColoredBox(
            color: Colors.black,
            child: Center(child: Icon(Icons.live_tv, color: Colors.white24, size: 64)),
          )
        : coverImage(blur: 0);
    final ratio = (widget.streamAspect != null && widget.streamAspect! > 0) ? widget.streamAspect! : 9 / 16;
    if (fill) {
      /* side by side, each person fills their square */
      if (rtc != null) return SizedBox.expand(key: const ValueKey('live_stream_frame'), child: rtc);
      final media = widget.hostVideo?.call() ?? widget.videoBuilder?.call(room, _ended) ?? cover();
      /* cover, not contain: a portrait frame letterboxed inside a square tile was a thin strip in
         the middle of the square with the tile's own grey either side - the tile is what the person
         is, so the frame fills it and loses its edges to it, the way every grid does it */
      return SizedBox.expand(
        key: const ValueKey('live_stream_frame'),
        child: FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(
          /* the frame's shape, readable on its own: the picture fills the phone now, so the ratio
             lives on this box instead of on an AspectRatio the whole screen had to fit into */
          key: const ValueKey('live_stream_ratio'),
          width: ratio * 1000,
          height: 1000,
          child: media,
        )),
      );
    }
    /* alone in the room the picture keeps its own shape, and the room's cover fills the rest
       behind it, blurred: two black bars either side of a portrait camera is what the site had
       before it did the same. The stream itself cannot be drawn twice - it is one texture - so the
       fill is the room's own still. */
    final media = rtc ??
        widget.hostVideo?.call() ??
        widget.videoBuilder?.call(room, _ended) ??
        (room.cover.isEmpty ? waiting() : cover());
    /* The stream covers the room. A letterboxed AspectRatio made a portrait camera a thin strip in
       the middle of a phone screen with black either side, which is not what a live room looks like
       anywhere else. The room's own still stays behind, so a frame that has not arrived yet is the
       room's picture rather than black. */
    return Stack(
      key: const ValueKey('live_single_stage'),
      fit: StackFit.expand,
      children: [
        if (room.cover.isNotEmpty)
          coverImage(blur: 24)
        else
          const ColoredBox(color: Colors.black),
        SizedBox.expand(
          key: const ValueKey('live_stream_frame'),
          child: rtc != null
              ? rtc
              : FittedBox(
                  fit: BoxFit.cover,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(
                      key: const ValueKey('live_stream_ratio'),
                      width: ratio * 1000,
                      height: 1000,
                      child: media),
                ),
        ),
      ],
    );
  }

  Future<void> _followHost() async {
    if (_followBusy || _followConfirmed) return;
    setState(() => _followBusy = true);
    bool confirmed;
    try {
      confirmed = await LiveApi.followHost(widget.postId);
    } catch (_) {
      confirmed = false;
    }
    if (!mounted) return;
    setState(() {
      _followBusy = false;
      _followConfirmed = confirmed;
    });
    if (!confirmed) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Could not follow'))));
    }
  }

  Widget? _hostFollowControl(LiveRoomState state) {
    if (state.meId.isEmpty || _isHost || state.followsHost == null) return null;
    final following = _followConfirmed || state.followsHost!;
    return TextButton(
      key: const ValueKey('live_follow_host'),
      onPressed: following || _followBusy ? null : _followHost,
      style: TextButton.styleFrom(
        minimumSize: const Size(42, 28), padding: const EdgeInsets.symmetric(horizontal: 5),
        foregroundColor: Colors.white, disabledForegroundColor: Colors.white70,
        side: const BorderSide(color: Colors.white54),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(tr(following ? 'Following' : 'Follow'), style: const TextStyle(fontSize: 11)),
    );
  }

  Map<String, String> get _levels => _state?.levels ?? const {};

  bool get _isHost {
    final s = _state;
    if (s == null) return false;
    return s.meId.isNotEmpty && s.meId == s.room.hostId;
  }

  Map<String, dynamic>? get _battle {
    final b = _state?.battle;
    if (b == null) return null;
    return '${b['state'] ?? ''}' == 'live' ? b : null;
  }

  /// The battle as the site states it, with the clock this phone is drawing. The flat scores the
  /// server counts are what the bar shows: the two sets of fields are the same numbers and are
  /// never added together.
  LiveBattle? get _liveBattle {
    final b = LiveBattle.from(_state?.battle);
    if (b == null) return null;
    if (b.on) return b.withSeconds(b.live ? _battleSeconds : b.inviteLeft);
    /* the site keeps the row at `done` until the next round starts, so the winner is shown on a
       clock of this phone's own: eight seconds from the first sight of it, or until it is closed */
    if (b.finished && b.id == _doneBattleId && _doneUntil != null) return b.withSeconds(0);
    return null;
  }

  /// The finished round being announced, and when the announcement ends.
  int _doneBattleId = 0;
  DateTime? _doneUntil;
  Timer? _doneTimer;

  /// The side a douse or a comment is aimed at: 'a' the host, 'b' the guest. Empty means the
  /// person has not picked a side, and the room falls back to the host.
  String _battleSide = '';

  /// The uid a like or a comment counts for inside a battle.
  String get _aimUid {
    final b = _liveBattle;
    if (b != null && _battleSide.isNotEmpty) {
      final uid = b.targetUid(_battleSide);
      if (uid.isNotEmpty) return uid;
    }
    return _state?.room.hostId ?? '';
  }

  /// Whether this person is the guest a battle invitation is waiting on.
  bool get _invitedToBattle {
    final b = LiveBattle.from(_state?.battle);
    final me = _state?.meId ?? '';
    return b != null &&
        b.pending &&
        me.isNotEmpty &&
        b.b.userId == me &&
        b.a.userId != me;
  }

  void _syncBattle(LiveRoomState s) {
    final b = s.battle;
    _announceWinner(b);
    final live = b != null && '${b['state'] ?? ''}' == 'live';
    if (!live) {
      _battleTick?.cancel();
      _battleTick = null;
      _battleSeconds = 0;
      return;
    }
    _battleSeconds = int.tryParse('${b['seconds_left'] ?? 0}') ?? 0;
    _battleTick ??= Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() {
        if (_battleSeconds > 0) _battleSeconds -= 1;
      });
    });
  }

  /// The first time a round reads `done`, the bar carries its winner for eight seconds.
  ///
  /// The site leaves the row at `done` until the next round starts and sends no end time, so the
  /// clock that closes the announcement is this phone's, keyed to the round's own id: a new id
  /// starts a new announcement, and the same id never restarts one.
  void _announceWinner(Map<String, dynamic>? raw) {
    final b = LiveBattle.from(raw);
    if (b == null || !b.finished) return;
    if (b.id == _doneBattleId) return;
    _doneBattleId = b.id;
    _doneUntil = DateTime.now().add(const Duration(seconds: 8));
    _doneTimer?.cancel();
    _doneTimer = Timer(const Duration(seconds: 8), () {
      if (!mounted) return;
      setState(() => _doneUntil = null);
    });
    if (mounted) setState(() {});
  }

  /// The person closed the winner's line before its eight seconds were up.
  void _closeWinner() {
    _doneTimer?.cancel();
    setState(() => _doneUntil = null);
  }

  Future<void> _startBattle(String opponentId) async {
    try {
      /* the site's routes are dashed: `live/battle-start`, not `live/battle_start`, which the
         route probe found 404 on every call */
      await LiveBattleApi().start(postId: widget.postId, opponentUid: opponentId);
      await _load(silent: true);
    } on BattleRefused catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message.isNotEmpty ? e.message : tr('That did not go through. Try again.'))));
    } on LiveRefused catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message.isNotEmpty ? e.message : tr('That did not go through. Try again.'))));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('That did not go through. Try again.'))));
    }
  }

  Future<void> _endBattle() async {
    try {
      await LiveBattleApi().end(postId: widget.postId);
      await _load(silent: true);
    } catch (_) {/* the next poll carries the site's own answer */}
  }

  /// The guest's answer to an invitation: the site is what accepts or refuses, and its sentence
  /// comes back to the room.
  Future<void> _answerBattle(bool accept) async {
    try {
      await LiveBattleApi().answer(postId: widget.postId, accept: accept);
      await _load(silent: true);
    } on BattleRefused catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message.isNotEmpty ? e.message : tr('That did not go through. Try again.'))));
    } catch (_) {/* the next poll carries the site's own answer */}
  }

  /// The host picks who to challenge: the guests on the stage, one choice, then the site starts it.
  Future<void> _openBattleSheet(String uid) async {
    final me = _state?.meId ?? '';
    final guests = <BattleGuest>[
      for (final g in (_state?.guests ?? const <Map>[]))
        if ('${g['user_id'] ?? ''}'.isNotEmpty && '${g['user_id']}' != me)
          BattleGuest(
            uid: '${g['user_id']}',
            name: '${g['name'] ?? ''}',
            picture: fullImageUrl('${g['picture'] ?? ''}'),
          ),
    ];
    /* the tapped row is the guest the host aimed at: when the stage list has not arrived yet, that
       one is the choice, so the button never opens a sheet with nobody in it */
    if (guests.isEmpty && uid.isNotEmpty && uid != me) {
      guests.add(BattleGuest(uid: uid, name: ''));
    }
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF15171E),
      isScrollControlled: true,
      builder: (c) => LiveBattleStartSheet(guests: guests),
    );
    if (!mounted || picked == null || picked.isEmpty) return;
    await _startBattle(picked);
  }

  /// The site's own sentence for a person waiting: «قبلك N في الانتظار.» when anyone asked before
  /// them, and nothing when they are first.
  void _toEnd() {
    if (!_scroll.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _state;
    if (_loading) {
      return const Scaffold(backgroundColor: kLiveInk, body: Center(child: CircularProgressIndicator()));
    }
    if (_error != null && s == null) {
      return Scaffold(
        backgroundColor: kLiveInk,
        appBar: AppBar(backgroundColor: kLiveInk, foregroundColor: Colors.white),
        body: Center(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(_error!, style: const TextStyle(color: Colors.white)),
            const SizedBox(height: 12),
            FilledButton.tonal(
                key: const ValueKey('live_room_retry'), onPressed: _load, child: Text(tr('Retry'))),
          ]),
        ),
      );
    }
    final room = s!.room;
    // Approved guest rows also exist before a guest connects; keep one tile per ID.
    final guests = <String, Map>{
      for (final m in [...s.guests, ...s.members.where((m) => m['mode'] == 'guest')])
        if ('${m['user_id'] ?? m['id'] ?? ''}'.isNotEmpty && '${m['user_id'] ?? m['id'] ?? ''}' != room.hostId)
          '${m['user_id'] ?? m['id']}': m,
    };
    /* who is on the stage: the host, then every member the room marks as a guest */
    final tiles = <LiveTile>[
      LiveTile(
        id: room.hostId,
        name: room.hostName,
        picture: room.hostPicture,
        isHost: true,
        nameAction: _hostFollowControl(s),
        media: _hostMedia(room,
            fill: guests.isNotEmpty),
      ),
      for (final m in guests.values)
          LiveTile(
            id: '${m['user_id'] ?? m['id'] ?? ''}',
            name: '${m['name'] ?? m['user_name'] ?? ''}',
            picture: '${m['picture'] ?? m['user_picture'] ?? ''}',
            media: widget.participantVideo?.call('${m['user_id'] ?? m['id'] ?? ''}', false),
          ),
    ];
    /* The picture comes first, the way the site's room reads: whatever is pressed or read sits
       under the video, and only what moves as an effect stays on it - hearts, gifts, the score row
       and the hand-over note. The name, the viewers, the close button and the whole action bar are
       all below the band now, on solid black. */
    /* a live room owns the whole screen: the app's dock drew over the comment field */
    return HidesDock(
        child: Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(builder: (context, constraints) {
          /* two people are two squares side by side, so the band is exactly as tall as one of
             them: a fixed 44% band left a third of the screen black between the picture and the
             header that now sits under it */
          /* The seats and the talk each get their own band: a portrait frame (9:16, cropped) per
             person, then the talk under them. Sizing the tiles by the whole stage made a 1:3 strip
             that no camera has, and the talk rode over the guest's face. */
          /* The seats were capped at the 9:16 width, which left a wide black band under them on a
             tall phone. They now take more height and crop the sides instead (the stream is a
             portrait frame either way), so the two pictures fill the space above the talk. */
          final seatW = (constraints.maxWidth - 16) / 2;
          final seatH = math.min(seatW * 16 / 9 * 1.35, constraints.maxHeight * 0.58);
          /* a battle strip sits under the room's top bar, and the seats start below it: the strip
             appearing mid-broadcast moves the picture down instead of covering a face */
          final battleInset =
              _liveBattle == null ? 0.0 : LiveBattleBar.heightFor(_liveBattle!) + 6;
          final stageTop = 96 + battleInset;
          final stageBottom = stageTop + seatH + 10;
          final talkH = math.max(120.0, constraints.maxHeight - stageBottom - 128);
          final band = tiles.length == 2
              ? math.min(constraints.maxWidth / 2, constraints.maxHeight * 0.44)
              : constraints.maxHeight * 0.44;
          /* The picture fills the screen and every control sits over it. Before this the video was
             a letterboxed band at 44% height: on a 360 phone a portrait stream came out as a thin
             strip in the middle with black either side. */
          final body = Stack(fit: StackFit.expand, children: [
            /* With one picture it fills the phone and the talk reads over it. With seats, the
               squares sit above the talk: the chat used to be drawn across the guests' faces. */
            Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: tiles.length > 1 ? stageBottom : constraints.maxHeight,
                child: LiveStageGrid(
                    tiles: tiles, chipTop: 12, chipBottom: 6, topInset: stageTop)),
            Positioned.fill(child: LiveHearts(controller: _hearts)),
            Positioned.fill(
              child: GiftOverlay(
                  key: const ValueKey('live_gift_overlay'),
                  controller: _gifts,
                  captionAtBandEdge: true,
                  captionBottom: 8),
            ),
            /* the site's own sentence when the room changes hands, over the picture */
            if (_hostNote.isNotEmpty)
              Positioned(
                key: const ValueKey('live_host_note'),
                top: 12,
                left: 16,
                right: 16,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF101016).withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                    ),
                    child: Text(_hostNote,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
            Column(children: [
              SafeArea(
                bottom: false,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  /* who is hosting, how many are watching, and the way out - over the picture */
                  LiveStageTopBar(
                    key: const ValueKey('live_room_header'),
                    hostName: room.hostName,
                    hostPicture: room.hostPicture,
                    verified: room.hostVerified,
                    /* the host sees how long they have been on; a viewer's stage does not carry it */
                    elapsed: _isHost ? _elapsed : '',
                    viewers: s.viewers,
                    onClose: () => Navigator.of(context).maybePop(),
                    flat: true,
                  ),
                  if (_liveBattle != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(10, 2, 10, 0),
                      child: SizedBox(
                        height: LiveBattleBar.heightFor(_liveBattle!),
                        child: LiveBattleBar(
                          battle: _liveBattle!,
                          pickedSide: _battleSide,
                          onClose: _closeWinner,
                          /* a tap picks the side the person's douse and comments count for, and a
                             second tap on the same side lets go of it */
                          onPickSide: (side) => setState(
                              () => _battleSide = _battleSide == side ? '' : side),
                        ),
                      ),
                    ),
                  _pillRow(s),
                  /* the host's door, on the stage: a request that only shows up after opening a
                     sheet reads as a request that never arrived */
                  if (_isHost && s.requests.isNotEmpty)
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(14, 2, 14, 0),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: GestureDetector(
                          key: const ValueKey('live_requests_banner'),
                          onTap: () => _openRequests(s.requests),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration:
                                BoxDecoration(color: kLivePink, borderRadius: BorderRadius.circular(999)),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              const Icon(Icons.how_to_reg, color: Colors.white, size: 15),
                              const SizedBox(width: 6),
                              Text('${s.requests.length} ${tr('waiting to join')}',
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                            ]),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
              const Spacer(),
              /* the talk reads over a scrim: the picture is behind it now */
              Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0xD9000000)]),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (kLiveBattles && _isHost && _battle != null && !_ended)
                      TextButton(
                          key: const ValueKey('live_battle_end'),
                          onPressed: _endBattle,
                          child: Text(tr('End battle'))),
                    if (tiles.length > 1)
                      /* the talk owns the band under the seats: it starts where the picture ends
                         and runs down to the input bar, never over a guest's face. It sits on the
                         bar and grows upward, the way a live room's chat moves, so the empty space
                         is above the oldest line instead of a hole between the talk and the field */
                      SizedBox(
                        width: double.infinity,
                        height: talkH,
                        child: Align(alignment: Alignment.bottomCenter, child: _chatList()),
                      )
                    else
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.34),
                        child: _chatList(),
                      ),
                    /* the looks sit above the interaction bar with their own gap: inside the bar
                       they rode over the hearts and the field, which is what he photographed */
                    if (!_ended && _isHost && widget.onLook != null && _looksOpen)
                      Padding(
                          padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
                          child: _looksStrip()),
                    if (_invitedToBattle)
                      Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(8, 0, 8, 8),
                        child: LiveBattleInvite(
                          hostName: LiveBattle.from(_state?.battle)?.a.name ?? '',
                          secondsLeft: LiveBattle.from(_state?.battle)?.inviteLeft ?? 0,
                          onAccept: () => _answerBattle(true),
                          onDecline: () => _answerBattle(false),
                        ),
                      ),
                    if (!_ended)
                      Padding(
                          /* 16 off the bottom: the bar sat on the home indicator */
                          padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
                          child: _inputBar(s)),
                  ]),
                ),
              ),
            ]),
            /* the site stopped answering while the room is on screen: say so, and give the one
               button that tries again. Silence here is a room that looks live and is not. */
            if (_lost && !_ended)
              Positioned(
                key: const ValueKey('live_offline_banner'),
                top: 96,
                left: 16,
                right: 16,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF101016).withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: const Color(0xFFFF2D6E).withValues(alpha: 0.5)),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.wifi_off_rounded, color: Colors.white70, size: 15),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(tr('The connection dropped. Still trying.'),
                            style: const TextStyle(color: Colors.white, fontSize: 12)),
                      ),
                      TextButton(
                        key: const ValueKey('live_offline_retry'),
                        onPressed: () => _load(silent: true),
                        child: Text(tr('Retry'), style: const TextStyle(fontSize: 12)),
                      ),
                    ]),
                  ),
                ),
              ),
          ]);
          if (!_ended) return body;
          return Stack(children: [
            body,
            Positioned.fill(
              child: LiveEndCard(
                title: room.title.isEmpty ? tr('The live ended') : room.title,
                peak: s.viewers,
                total: s.viewers,
                onBack: () => Navigator.of(context).maybePop(),
              ),
            ),
          ]);
        }),
      ),
    ));
  }

  /// The reference room's second row: the room's own category, when the site names one. The
  /// counters live in the top bar, so nothing here repeats them.
  Widget _pillRow(LiveRoomState s) {
    final category = s.room.categoryName.trim();
    /* the top bar already counts the viewers and runs the clock: a second pill of the same number
       is a duplicate on the picture, so this row carries only the room's own category */
    if (category.isEmpty) return const SizedBox.shrink();
    final pills = <Widget>[
      _pill(category, key: 'live_pill_category', icon: Icons.local_fire_department),
      const Spacer(),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 0),
      child: Row(children: pills),
    );
  }

  Widget _pill(String label, {required String key, IconData? icon}) => Container(
        key: ValueKey(key),
        margin: const EdgeInsetsDirectional.only(end: 6),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.42),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: Colors.white70),
            const SizedBox(width: 4),
          ],
          Text(label,
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
        ]),
      );

  /// The input bar the reference room has: the rounded field, then the room's own actions as round
  /// icons. The host's controls join this row rather than forming a bar of their own.
  /// The four looks, as a strip of its own above the interaction bar.
  Widget _looksStrip() {
    return Container(
      key: const ValueKey('live_looks_strip'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final l in const [
          ('', 'بدون'),
          ('soft', 'ناعم'),
          ('strong', 'ناعم قوي'),
          ('bright', 'إشراق'),
        ])
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 6),
            child: GestureDetector(
              key: ValueKey('live_look_${l.$1.isEmpty ? 'none' : l.$1}'),
              onTap: () {
                setState(() => _look = l.$1);
                widget.onLook!(l.$1);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                decoration: BoxDecoration(
                  color: _look == l.$1 ? kLivePink : Colors.black.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(l.$2,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _inputBar(LiveRoomState s) {
    /* The tools and the field were one row: with the host's own controls the icons took the
       width and the field collapsed under them. The tools get their own row above the field. */
    final tools = <Widget>[
      _barIcon('live_bar_people', Icons.people_alt_outlined, () => _openPeople(s)),
      if (!_ended) _barIcon('live_bar_gift', Icons.card_giftcard, () => _openGifts()),
      if (!_ended) _barIcon('live_bar_like', Icons.favorite, _like),
      if (_isHost && widget.onEndLive != null)
        _barIcon('live_bar_end', Icons.stop_circle, widget.onEndLive!,
            color: kLivePink.withValues(alpha: 0.22), iconColor: kLivePink),
      if (widget.onGuestCamera != null)
        _barIcon('live_guest_camera',
            widget.guestCameraOn ? Icons.videocam : Icons.videocam_off, widget.onGuestCamera!),
      if (_isHost && widget.onToggleCamera != null)
        _barIcon('live_bar_cam', widget.cameraOn ? Icons.videocam : Icons.videocam_off,
            widget.onToggleCamera!),
      if (_isHost && widget.onToggleMic != null)
        _barIcon('live_bar_mic', widget.micOn ? Icons.mic : Icons.mic_off, widget.onToggleMic!),
      if (_isHost && widget.onFlipCamera != null)
        _barIcon('live_bar_flip', Icons.cameraswitch, widget.onFlipCamera!),
      if (_isHost && widget.onLook != null)
        _barIcon('live_bar_looks', Icons.auto_awesome,
            () => setState(() => _looksOpen = !_looksOpen),
            color: _looksOpen ? kLivePink.withValues(alpha: 0.9) : null),
    ];
    return Container(
      key: const ValueKey('live_input_bar'),
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.38),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (tools.isNotEmpty)
          Padding(
            /* 10 between the tools and the comment field: at 2 they read as one stuck block, which
               is what he photographed */
            padding: const EdgeInsets.only(bottom: 10),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              /* the row is laid out at its natural width and scaled as one piece when a phone is
                 too narrow for seven tools. Giving each one an equal share instead made the gaps
                 uneven, which is what read as the buttons being stuck together. */
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: tools),
              ),
            ),
          ),
        Container(
          height: 44,
          /* 8 between the send button and the field's edge: at 4 the circle touched the text */
          padding: const EdgeInsetsDirectional.only(start: 14, end: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF141922),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
          ),
          child: Row(children: [
            Expanded(
              child: TextField(
                key: const ValueKey('live_comment_field'),
                controller: _text,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: tr('Say something'),
                  hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                ),
              ),
            ),
            const SizedBox(width: 6),
            /* inside the field's own bar: a circle floating over the field's edge is what read as
               the send button sitting on top of the comment box */
            GestureDetector(
              key: const ValueKey('live_send'),
              onTap: _send,
              child: Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: kLivePink),
                child: const Icon(Icons.send, color: Colors.white, size: 17),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  /* A thumb-sized circle, not a 30 px dot: the icon is half the circle, so a wider glyph such as
     the gift can never be clipped by a fixed size. */
  static const double _toolSize = 40;
  Widget _barIcon(String key, IconData icon, VoidCallback onTap, {Color? color, Color? iconColor}) =>
      Padding(
        /* 9 apart: at 5 the eight tools touched, which is what read as one button running into
           the next */
        padding: const EdgeInsets.symmetric(horizontal: 9),
        child: SizedBox(
          width: _toolSize,
          height: _toolSize,
          child: IconButton(
            key: ValueKey(key),
            onPressed: onTap,
            style: IconButton.styleFrom(
              backgroundColor: color ?? Colors.white.withValues(alpha: 0.18),
              foregroundColor: iconColor ?? Colors.white,
              padding: EdgeInsets.zero,
              minimumSize: const Size(_toolSize, _toolSize),
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
            icon: Icon(icon, size: _toolSize * 0.52),
          ),
        ),
      );

  /// Who is in the room, from the site's own lists: the viewers pane and the members pane, in one
  /// sheet, because the reference room has no tab strip under the picture.
  Future<void> _openPeople(LiveRoomState s) async {
    _loadViewers();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: kLiveSurface,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(builder: (sheet, setSheet) {
        /* as tall as its content, capped at 60% of the screen: two rows should not open a sheet
           that is mostly empty */
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.6),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 8),
            Row(children: [
              _paneTab('viewers', tr('Viewers'), setSheet),
              if (s.members.isNotEmpty) _paneTab('members', tr('Members'), setSheet),
              /* the same queue the banner over the stage opens, for a host already inside the sheet */
              if (kLiveStageRequests && s.requests.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 10, right: 10),
                  child: GestureDetector(
                    key: const ValueKey('live_requests_chip'),
                    onTap: () => _openRequests(s.requests),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: kLivePink, borderRadius: BorderRadius.circular(999)),
                      child: Text('${s.requests.length}',
                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
            ]),
            /* loose, not tight: the sheet takes the height its rows need and stops there */
            Flexible(
              fit: FlexFit.loose,
              child: _pane == 'members' ? _membersList(s.members) : _viewersList(),
            ),
          ]),
        );
      }),
    );
  }

  /// The sheet's own tabs. The pane lives on the screen, but the sheet is a route of its own: a
  /// screen setState never repaints it, so the host's member list could not be reached at all until
  /// the sheet's own setter was handed in here.
  Widget _paneTab(String key, String label, [StateSetter? setSheet]) => Expanded(
        child: InkWell(
          key: ValueKey('live_tab_$key'),
          onTap: () {
            void apply() => _pane = key;
            if (setSheet != null) {
              setSheet(apply);
            } else {
              setState(apply);
            }
            if (key == 'viewers') _loadViewers();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: _pane == key ? kLivePink : Colors.transparent, width: 2),
              ),
            ),
            alignment: Alignment.center,
            child: Text(label,
                style: TextStyle(
                    color: _pane == key ? Colors.white : Colors.white54,
                    fontSize: 13,
                    fontWeight: _pane == key ? FontWeight.w700 : FontWeight.w500)),
          ),
        ),
      );

  Widget _chatList() {
    if (_lines.isEmpty) {
      return Center(
        child: Text(tr('No comments yet.'),
            key: const ValueKey('live_chat_empty'),
            style: const TextStyle(color: Colors.white38, fontSize: 12.5)),
      );
    }
    _toEnd();
    /* shrinkWrap: a room with two lines put them at the top of a fixed box and left a black band
       between the talk and the input bar. The list is as tall as its lines, and it sits on the bar. */
    return ListView.builder(
      key: const ValueKey('live_chat_list'),
      controller: _scroll,
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      itemCount: _lines.length,
      itemBuilder: (context, i) {
        final line = _lines[i];
        if (line is LiveComment) {
          return LiveCommentLine(
            id: line.id.isEmpty ? 'local$i' : line.id,
            name: line.name,
            picture: line.picture,
            text: line.text,
            level: _levels[line.userId] ?? '',
            isHost: line.userId.isNotEmpty && line.userId == _state?.room.hostId,
          );
        }
        if (line is Map) {
          final id = '${line['id'] ?? ''}';
          final uid = '${line['user_id'] ?? ''}';
          final name = '${line['name'] ?? ''}';
          /* a heart row has no user_id, only the name; a join row has both */
          final isLike = !line.containsKey('user_id');
          return LiveNoticeLine(
            id: isLike ? 'h$id' : 'j$id',
            name: name,
            picture: '${line['picture'] ?? ''}',
            level: _levels[uid] ?? '',
            like: isLike,
          );
        }
        return const SizedBox.shrink();
      },
    );
  }

  /// The host's own list: who is inside, and what they are. Tapping a row opens the sheet that moves
  /// a person between viewer and guest, or takes a guest off the stage.
  Widget _membersList(List<Map> members) => ListView.builder(
        key: const ValueKey('live_members_list'),
        shrinkWrap: true,
        itemCount: members.length,
        itemBuilder: (context, i) {
          final m = members[i];
          final guest = '${m['mode'] ?? 'viewer'}' == 'guest';
          final name = '${m['name'] ?? m['user_name'] ?? ''}';
          return ListTile(
            key: ValueKey('live_member_row_${m['user_id']}'),
            dense: true,
            leading: CircleAvatar(
              radius: 14,
              backgroundColor: const Color(0xFF2A2F3A),
              backgroundImage: '${m['picture'] ?? ''}'.isEmpty ? null : NetworkImage('${m['picture']}'),
              child: '${m['picture'] ?? ''}'.isEmpty ? const Icon(Icons.person, size: 14, color: Colors.white54) : null,
            ),
            title: Text(name, style: const TextStyle(color: Colors.white, fontSize: 13)),
            subtitle: Text(guest ? tr('Guest') : tr('Viewer'),
                style: const TextStyle(color: Colors.white54, fontSize: 11)),
            onTap: () => _openMembers(members),
          );
        },
      );

  Widget _viewersList() => ListView.builder(
        key: const ValueKey('live_viewers_list'),
        shrinkWrap: true,
        itemCount: _viewers.length,
        itemBuilder: (context, i) {
          final v = _viewers[i];
          final name = '${v['name'] ?? v['user_name'] ?? ''}';
          return ListTile(
            dense: true,
            leading: CircleAvatar(
              radius: 14,
              backgroundColor: const Color(0xFF2A2F3A),
              backgroundImage: '${v['picture'] ?? ''}'.isEmpty ? null : NetworkImage('${v['picture']}'),
              child: '${v['picture'] ?? ''}'.isEmpty ? const Icon(Icons.person, size: 14, color: Colors.white54) : null,
            ),
            title: Text(name.isEmpty ? tr('Viewer') : name,
                style: const TextStyle(color: Colors.white, fontSize: 13)),
          );
        },
      );

}

/// The host's invitation box: the site's member search, and a tap to invite.
///
/// Inviting is open to any member now, closed room or open, so this is a search by username or
/// display name against the site's own route rather than a friends list. The site's refusals are
/// shown in its own words: the minimum of two characters, a blocked member, a duplicate invite, and
/// the hourly budget.
class _InviteBox extends StatefulWidget {
  final String postId;
  const _InviteBox({required this.postId});

  @override
  State<_InviteBox> createState() => _InviteBoxState();
}

class _InviteBoxState extends State<_InviteBox> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<Map> _results = const [];
  String _hint = '';
  bool _busy = false;
  bool _searching = false;
  int? _invitesLeft;

  @override
  void initState() {
    super.initState();
    _loadBudget();
  }

  Future<void> _loadBudget() async {
    try {
      final q = await LiveApi.requests(widget.postId);
      if (mounted) setState(() => _invitesLeft = q.invitesLeft);
    } catch (_) {/* the budget is a courtesy line; a failure is not the host's problem here */}
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    final q = v.trim();
    if (q.length < 2) {
      setState(() {
        _results = const [];
        _hint = '';
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(q));
  }

  Future<void> _search(String q) async {
    setState(() => _searching = true);
    try {
      final r = await LiveApi.memberSearch(widget.postId, q);
      if (!mounted) return;
      setState(() {
        _results = r;
        _hint = '';
      });
    } on LiveRefused catch (e) {
      /* the site's own sentence: two characters, a block, the hourly budget, a viewer asking */
      if (!mounted) return;
      setState(() {
        _results = const [];
        _hint = e.message.isNotEmpty ? e.message : tr('The search did not go through. Try again.');
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _results = const [];
        _hint = tr('The search did not go through. Try again.');
      });
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _invite(Map m) async {
    final id = '${m['id'] ?? m['user_id'] ?? ''}';
    if (id.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      await LiveApi.invite(widget.postId, id);
      if (!mounted) return;
      setState(() {
        _hint = tr('Invited');
        _results = _results.where((r) => '${r['id'] ?? r['user_id']}' != id).toList();
        final left = _invitesLeft;
        if (left != null && left > 0) _invitesLeft = left - 1;
      });
    } on LiveRefused catch (e) {
      if (!mounted) return;
      setState(() => _hint = e.message.isNotEmpty ? e.message : tr('That did not go through. Try again.'));
    } catch (_) {
      if (!mounted) return;
      setState(() => _hint = tr('That did not go through. Try again.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final left = _invitesLeft;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
          key: const ValueKey('live_invite_search'),
          controller: _q,
          onChanged: _onChanged,
          decoration: InputDecoration(
            labelText: tr('Search a member to invite'),
            helperText: _hint.isEmpty ? null : _hint,
            isDense: true,
            suffixIcon: _searching
                ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)))
                : null,
          ),
        ),
        if (left != null && left <= 5)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${tr('Invites left this hour')}: $left',
                key: const ValueKey('live_invites_left'),
                style: const TextStyle(fontSize: 12, color: Colors.white54)),
          ),
        for (final m in _results)
          ListTile(
            key: ValueKey('live_invite_result_${m['id'] ?? m['user_id']}'),
            dense: true,
            leading: CircleAvatar(
              backgroundImage: '${m['picture'] ?? ''}'.isEmpty ? null : NetworkImage('${m['picture']}'),
              child: '${m['picture'] ?? ''}'.isEmpty ? const Icon(Icons.person) : null,
            ),
            title: Text(cleanServerText('${m['name'] ?? m['user_name'] ?? ''}')),
            subtitle: '${m['user_name'] ?? ''}'.isEmpty ? null : Text('@${cleanServerText('${m['user_name'] ?? ''}')}'),
            trailing: TextButton(
              key: ValueKey('live_invite_send_${m['id'] ?? m['user_id']}'),
              onPressed: _busy ? null : () => _invite(m),
              child: Text(tr('Invite')),
            ),
          ),
      ]),
    );
  }
}
