import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/live_api.dart';
import '../../widgets/gift_overlay.dart';
import 'live_gift_sheet.dart';

/// The live room, as a screen: the video surface on top, then three tabs underneath so nothing
/// ever sits on top of the picture.
///
/// The video itself is injected through [videoBuilder]. Until the RTC SDK is in, that builder
/// draws the cover and a live badge; when the SDK lands the same screen passes a real surface and
/// nothing else about the layout changes.
class LiveRoomScreen extends StatefulWidget {
  final String postId;

  /// Where the video goes. Given the room and whether the room has ended.
  final Widget Function(LiveRoom room, bool ended)? videoBuilder;

  /// How often the room is re-read while it is on show.
  final Duration poll;

  /// The incoming stream's own width divided by its height. Null until the media surface reports
  /// one, in which case a portrait frame stands in, because a phone camera is portrait far more often
  /// than not and a wrong landscape guess is exactly the slice-of-forehead defect. A fixed 16:9 frame is what turned a portrait camera
  /// into a thin slice of forehead with a black band under it on the site, so the surface is shaped
  /// to the stream and letterboxed inside its box instead.
  final double? streamAspect;

  const LiveRoomScreen({
    super.key,
    required this.postId,
    this.videoBuilder,
    this.poll = const Duration(seconds: 3),
    this.streamAspect,
  });

  @override
  State<LiveRoomScreen> createState() => _LiveRoomScreenState();
}

class _LiveRoomScreenState extends State<LiveRoomScreen> with SingleTickerProviderStateMixin {
  LiveRoomState? _state;
  final List<LiveComment> _comments = [];
  final List<Map> _viewers = [];

  /// Every gift event already drawn or already history, by the event's own id.
  final Set<String> _seenGiftEvents = <String>{};
  final List<LiveGift> _catalog = [];
  String _lastCommentId = '';
  String _lastGiftId = '';
  final GiftOverlayController _gifts = GiftOverlayController();
  bool _firstPoll = true;
  String _tab = 'chat';
  bool _ended = false;
  bool _loading = true;
  String? _error;
  Timer? _timer;
  final _text = TextEditingController();
  late final AnimationController _heart;

  @override
  void initState() {
    super.initState();
    _heart = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
    _load();
    _timer = Timer.periodic(widget.poll, (_) {
      if (mounted && !_ended) _load(silent: true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _gifts.dispose();
    _heart.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = _state == null);
    try {
      final s = await LiveApi.room(widget.postId,
          lastCommentId: _lastCommentId, lastGiftId: _lastGiftId);
      if (!mounted) return;
      setState(() {
        _state = s;
        _ended = s.ended;
        if (s.catalog.isNotEmpty) {
          _catalog
            ..clear()
            ..addAll(s.catalog);
        }
        /* comments arrive newest-last from the site; keep the ones already shown and add the new */
        for (final c in s.comments) {
          if (c.id.isEmpty || _comments.any((e) => e.id == c.id)) continue;
          _comments.add(c);
          _lastCommentId = c.id;
        }
        /* Gifts already in the room when the screen opens are history: they belong in the chat,
           not as an animation for somebody who just walked in. The site skips its first poll the
           same way, so both sides start quiet. */
        for (final g in s.events) {
          final n = int.tryParse(g.id) ?? 0;
          final cursor = int.tryParse(_lastGiftId) ?? 0;
          if (n > cursor) _lastGiftId = g.id;
          /* The room's gifts list is one entry per send, so the same gift id repeats by design, and
             a poll that answers with the last few again must not draw them twice. The event's own id
             is what makes one send one animation. */
          if (g.id.isEmpty || !_seenGiftEvents.add(g.id)) continue;
          if (!_firstPoll) _gifts.push(g);
        }
        _firstPoll = false;
        _error = null;
        _loading = false;
      });
      if (_ended) _timer?.cancel();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (_state == null) _error = tr('Could not load. Try again later.');
        _loading = false;
      });
    }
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
                child: Text(tr('No one is waiting.'), key: const ValueKey('live_no_requests')),
              )
            else
              for (final row in list)
                ListTile(
                  key: ValueKey('live_request_${row['user_id']}'),
                  title: Text('${row['name'] ?? row['user_name'] ?? ''}'),
                  /* the site's three answers: in as a viewer, in as a guest, or refused */
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    TextButton(
                      key: ValueKey('live_refuse_${row['user_id']}'),
                      onPressed: () => decide(row, false),
                      child: Text(tr('Refuse')),
                    ),
                    TextButton(
                      key: ValueKey('live_guest_${row['user_id']}'),
                      onPressed: () => decide(row, true, mode: 'guest'),
                      child: Text(tr('Guest')),
                    ),
                    FilledButton(
                      key: ValueKey('live_accept_${row['user_id']}'),
                      onPressed: () => decide(row, true, mode: 'viewer'),
                      child: Text(tr('Viewer')),
                    ),
                  ]),
                ),
            const Divider(height: 1),
            _InviteBox(postId: widget.postId),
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

        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Text(tr('Members'),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
            if (list.isEmpty)
              Padding(padding: const EdgeInsets.all(16), child: Text(tr('Nobody is inside yet.')))
            else
              for (final row in list)
                ListTile(
                  key: ValueKey('live_member_${row['user_id']}'),
                  title: Text('${row['name'] ?? row['user_name'] ?? ''}'),
                  subtitle: Text('${row['mode'] ?? 'viewer'}' == 'guest' ? tr('Guest') : tr('Viewer')),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    TextButton(
                      key: ValueKey('live_member_mode_${row['user_id']}'),
                      onPressed: () => change(row, '${row['mode'] ?? 'viewer'}' == 'guest' ? 'viewer' : 'guest'),
                      child: Text('${row['mode'] ?? 'viewer'}' == 'guest' ? tr('Viewer') : tr('Guest')),
                    ),
                    TextButton(
                      key: ValueKey('live_member_remove_${row['user_id']}'),
                      onPressed: () => remove(row),
                      child: Text(tr('Remove')),
                    ),
                  ]),
                ),
          ]),
        );
      }),
    );
  }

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
  }

  Future<void> _like() async {
    _heart.forward(from: 0);
    setState(() {
      final s = _state;
      if (s != null) {
        _state = LiveRoomState(
          room: s.room,
          viewers: s.viewers,
          likes: s.likes + 1,
          ended: s.ended,
          comments: s.comments,
          gifts: s.gifts,
          catalog: s.catalog,
          wallet: s.wallet,
        );
      }
    });
    try {
      final n = await LiveApi.like(widget.postId, count: 1);
      if (mounted && n > 0) {
        final s = _state;
        if (s != null) {
          setState(() => _state = LiveRoomState(
                room: s.room,
                viewers: s.viewers,
                likes: n,
                ended: s.ended,
                comments: s.comments,
                gifts: s.gifts,
                catalog: s.catalog,
                wallet: s.wallet,
              ));
        }
      }
    } catch (_) {
      /* the heart already moved; the next poll carries the site's own count */
    }
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    _text.clear();
    try {
      final id = await LiveApi.comment(widget.postId, text);
      if (!mounted) return;
      setState(() {
        _comments.add(LiveComment(id: id, userId: '', name: '', picture: '', text: text, time: ''));
        if (id.isNotEmpty) _lastCommentId = id;
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('The comment was not sent. Try again.'))));
    }
  }

  Future<void> _openGifts() async {
    final s = _state;
    var catalog = _catalog;
    var wallet = s?.wallet ?? const <String, dynamic>{};
    if (catalog.isEmpty) {
      try {
        final (g, w, _) = await LiveApi.gifts();
        catalog = g;
        wallet = w;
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
        /* the tapped tile when there is one, otherwise the host: the site credits the
           person the gift was aimed at, not the room */
        targetUid: _state?.room.hostId ?? '',
        gifts: catalog,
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

  @override
  Widget build(BuildContext context) {
    final s = _state;
    final theme = Theme.of(context);
    if (_loading) {
      return const Scaffold(backgroundColor: Colors.black, body: Center(child: CircularProgressIndicator()));
    }
    if (_error != null && s == null) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: Center(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(_error!, style: const TextStyle(color: Colors.white)),
            const SizedBox(height: 12),
            FilledButton.tonal(key: const ValueKey('live_room_retry'), onPressed: _load, child: Text(tr('Retry'))),
          ]),
        ),
      );
    }
    final room = s!.room;
    final video = widget.videoBuilder?.call(room, _ended) ??
        Container(
          color: Colors.black,
          alignment: Alignment.center,
          child: room.cover.isEmpty
              ? const Icon(Icons.live_tv, color: Colors.white24, size: 64)
              : Image.network(room.cover, fit: BoxFit.cover),
        );
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          /* the picture keeps its own box, and the tabs start under it: nothing overlaps the video.
             The box is bounded by the screen, and the stream is drawn inside it at its own ratio,
             so a portrait camera stays portrait and nothing is cropped or stretched. */
          LayoutBuilder(builder: (context, constraints) {
            final ratio = (widget.streamAspect != null && widget.streamAspect! > 0)
                ? widget.streamAspect!
                : 9 / 16;
            return ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.55),
              child: Container(
                color: Colors.black,
                width: double.infinity,
                child: Stack(children: [
                  Positioned.fill(
                    child: Center(
                      child: AspectRatio(
                        key: const ValueKey('live_stream_frame'),
                        aspectRatio: ratio,
                        child: video,
                      ),
                    ),
                  ),
              Positioned(
                top: 6,
                left: 6,
                right: 6,
                child: Row(children: [
                  _pill(tr('LIVE'), Colors.red),
                  const SizedBox(width: 6),
                  _pill('${s.viewers}', Colors.black54, icon: Icons.visibility),
                  if (s.requests.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    GestureDetector(
                      key: const ValueKey('live_requests_chip'),
                      onTap: () => _openRequests(s.requests),
                      child: _pill('${s.requests.length}', Colors.black54, icon: Icons.person_add_alt_1),
                    ),
                  ],
                  if (s.members.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    GestureDetector(
                      key: const ValueKey('live_members_chip'),
                      onTap: () => _openMembers(s.members),
                      child: _pill('${s.members.length}', Colors.black54, icon: Icons.group),
                    ),
                  ],
                  const Spacer(),
                  IconButton(
                    key: const ValueKey('live_close'),
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.close, color: Colors.white),
                  ),
                ]),
              ),
                  /* the gift fills the picture the way it does on the site: over the stream,
                     under the close button and the pills */
                  Positioned.fill(
                    child: GiftOverlay(
                      key: const ValueKey('live_gift_overlay'),
                      controller: _gifts,
                    ),
                  ),
                  if (_ended)
                    Positioned.fill(
                      child: Container(
                        key: const ValueKey('live_ended'),
                        color: Colors.black.withValues(alpha: 0.6),
                        alignment: Alignment.center,
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.videocam_off, color: Colors.white70, size: 40),
                          const SizedBox(height: 8),
                          Text(tr('The live ended'),
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                        ]),
                      ),
                    ),
                ]),
              ),
            );
          }),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(children: [
              Expanded(
                child: Text(room.title.isEmpty ? tr('Live') : room.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              ),
              Text(room.hostName, style: TextStyle(color: theme.hintColor, fontSize: 12)),
            ]),
          ),
          _tabBar(),
          Expanded(
            child: Container(
              color: const Color(0xFF111214),
              child: switch (_tab) {
                'viewers' => _viewersList(),
                'gifts' => _giftsList(),
                _ => _chatList(),
              },
            ),
          ),
          if (!_ended) _composer(),
        ]),
      ),
    );
  }

  Widget _pill(String label, Color color, {IconData? icon}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: Colors.white),
            const SizedBox(width: 3),
          ],
          Text(label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _tabBar() => Row(children: [
        for (final (key, label) in [
          ('chat', tr('Chat')),
          ('viewers', tr('Viewers')),
          ('gifts', tr('Gifts')),
        ])
          Expanded(
            child: InkWell(
              key: ValueKey('live_tab_$key'),
              onTap: () {
                setState(() => _tab = key);
                if (key == 'viewers') _loadViewers();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: _tab == key ? theme0(context) : Colors.transparent, width: 2),
                  ),
                ),
                alignment: Alignment.center,
                child: Text(label,
                    style: TextStyle(
                        color: _tab == key ? Colors.white : Colors.white54,
                        fontWeight: _tab == key ? FontWeight.w700 : FontWeight.w500)),
              ),
            ),
          ),
      ]);

  Color theme0(BuildContext context) => Theme.of(context).colorScheme.primary;

  Widget _chatList() => ListView.builder(
        key: const ValueKey('live_chat_list'),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        itemCount: _comments.length,
        itemBuilder: (context, i) {
          final c = _comments[i];
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: RichText(
              text: TextSpan(children: [
                if (c.name.isNotEmpty)
                  TextSpan(
                      text: '${c.name}  ',
                      style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700, fontSize: 13)),
                TextSpan(text: c.text, style: const TextStyle(color: Colors.white, fontSize: 13)),
              ]),
            ),
          );
        },
      );

  Widget _viewersList() => ListView.builder(
        key: const ValueKey('live_viewers_list'),
        itemCount: _viewers.length,
        itemBuilder: (context, i) {
          final v = _viewers[i];
          final name = '${v['name'] ?? v['user_name'] ?? ''}';
          return ListTile(
            dense: true,
            title: Text(name.isEmpty ? tr('Viewer') : name, style: const TextStyle(color: Colors.white)),
          );
        },
      );

  Widget _giftsList() => ListView.builder(
        key: const ValueKey('live_gifts_list'),
        itemCount: _catalog.length,
        itemBuilder: (context, i) => ListTile(
          dense: true,
          title: Text(_catalog[i].name, style: const TextStyle(color: Colors.white)),
          trailing: Text('${_catalog[i].price}', style: const TextStyle(color: Colors.white70)),
        ),
      );

  Widget _composer() => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom + 6, left: 8, right: 8),
        child: Row(children: [
          Expanded(
            child: TextField(
              key: const ValueKey('live_comment_field'),
              controller: _text,
              style: const TextStyle(color: Colors.white),
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(
                hintText: tr('Say something'),
                hintStyle: const TextStyle(color: Colors.white38),
                filled: true,
                fillColor: const Color(0xFF1E1F22),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('live_send'),
            onPressed: _send,
            icon: const Icon(Icons.send, color: Colors.white),
          ),
          ScaleTransition(
            scale: Tween<double>(begin: 1, end: 1.6).animate(CurvedAnimation(parent: _heart, curve: Curves.easeOut)),
            child: IconButton(
              key: const ValueKey('live_like'),
              onPressed: _like,
              icon: const Icon(Icons.favorite, color: Colors.redAccent),
            ),
          ),
          IconButton(
            key: const ValueKey('live_gift'),
            onPressed: _openGifts,
            icon: const Icon(Icons.card_giftcard, color: Colors.amber),
          ),
        ]),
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
            title: Text('${m['name'] ?? m['user_name'] ?? ''}'),
            subtitle: '${m['user_name'] ?? ''}'.isEmpty ? null : Text('@${m['user_name']}'),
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
