import 'dart:async';

import 'live_socket.dart';

/// A live room on top of [LiveSocket]: who is in it, what they are, and what this
/// side is allowed to do.
///
/// This layer owns no media and draws nothing. It turns the server's pushes into one
/// state a screen can read, sends the room's own messages, and - the part that matters -
/// keeps its place across a reconnect: a host who drops gets his room back by joining it
/// again (never by creating it twice, which would end the room for everyone), and a
/// viewer waiting at a closed door is still waiting after a rejoin instead of being
/// thrown back to the start.

enum LiveRole { host, guest, viewer }

LiveRole liveRoleOf(Object? value) {
  switch ('$value') {
    case 'host':
      return LiveRole.host;
    case 'guest':
      return LiveRole.guest;
    default:
      return LiveRole.viewer;
  }
}

/// One person on the stage.
class LiveMember {
  final String uid;
  final LiveRole role;
  final DateTime? joinedAt;
  const LiveMember({required this.uid, this.role = LiveRole.viewer, this.joinedAt});

  LiveMember copyWith({LiveRole? role}) =>
      LiveMember(uid: uid, role: role ?? this.role, joinedAt: joinedAt);

  @override
  String toString() => 'LiveMember($uid, ${role.name})';
}

/// One line of room chat.
class LiveChatLine {
  final String uid;
  final String text;
  final String mid;
  final DateTime? at;
  const LiveChatLine({required this.uid, required this.text, this.mid = '', this.at});

  String get key => mid.isNotEmpty ? mid : '$uid|${at?.millisecondsSinceEpoch ?? 0}|$text';
}

/// Where this side stands with the room.
enum LivePhase {
  /// Nothing joined yet.
  idle,

  /// A closed room has not let us in. We are in the room's socket list but the host
  /// has not approved, so nothing is subscribed and no picture is offered.
  waiting,

  /// In the room, approved, on the roster.
  joined,

  /// The host removed this side.
  removed,

  /// The room ended, or was gone when we tried to join.
  ended,
}

class LiveRoomState {
  final LivePhase phase;
  final String roomId;
  final String hostUid;
  final String myUid;
  final String privacy;
  final LiveRole myRole;
  final List<LiveMember> members;
  final int count;
  final int guests;
  final List<LiveChatLine> chat;

  /// Why the room ended, or why the join was refused, in the server's own words.
  final String endedReason;

  /// The last error the server sent, as `code` (its `op` in [lastErrorOp]).
  final String lastError;
  final String lastErrorOp;

  const LiveRoomState({
    this.phase = LivePhase.idle,
    this.roomId = '',
    this.hostUid = '',
    this.myUid = '',
    this.privacy = 'open',
    this.myRole = LiveRole.viewer,
    this.members = const [],
    this.count = 0,
    this.guests = 0,
    this.chat = const [],
    this.endedReason = '',
    this.lastError = '',
    this.lastErrorOp = '',
  });

  bool get isHost => myRole == LiveRole.host;
  bool get isGuest => myRole == LiveRole.guest;

  /// The room's own answer about who hosts it, independent of this side's role line: a handover
  /// moves the host uid, and the old host is no longer the host the moment the roster names
  /// somebody else - the site's room page reads the same roster for the same reason.
  bool get iAmHost => myUid.isNotEmpty && hostUid.isNotEmpty && myUid == hostUid;

  /// Everyone who can put a picture on the stage, host first.
  List<LiveMember> get publishers {
    final out = members.where((m) => m.role != LiveRole.viewer).toList()
      ..sort((a, b) {
        if (a.role != b.role) return a.role == LiveRole.host ? -1 : 1;
        return 0;
      });
    return out;
  }

  List<String> get guestUids =>
      members.where((m) => m.role == LiveRole.guest).map((m) => m.uid).toList();

  LiveRoomState copyWith({
    LivePhase? phase,
    String? roomId,
    String? hostUid,
    String? myUid,
    String? privacy,
    LiveRole? myRole,
    List<LiveMember>? members,
    int? count,
    int? guests,
    List<LiveChatLine>? chat,
    String? endedReason,
    String? lastError,
    String? lastErrorOp,
  }) =>
      LiveRoomState(
        phase: phase ?? this.phase,
        roomId: roomId ?? this.roomId,
        hostUid: hostUid ?? this.hostUid,
        myUid: myUid ?? this.myUid,
        privacy: privacy ?? this.privacy,
        myRole: myRole ?? this.myRole,
        members: members ?? this.members,
        count: count ?? this.count,
        guests: guests ?? this.guests,
        chat: chat ?? this.chat,
        endedReason: endedReason ?? this.endedReason,
        lastError: lastError ?? this.lastError,
        lastErrorOp: lastErrorOp ?? this.lastErrorOp,
      );
}

/// The room, as this side sees it.
class LiveRoom {
  LiveRoom({LiveSocket? socket, this.ownsSocket = true})
      : socket = socket ?? LiveSocket() {
    _wire();
  }

  final LiveSocket socket;

  /// Whether [dispose] should close the socket too.
  final bool ownsSocket;

  final _states = StreamController<LiveRoomState>.broadcast();
  final _cancels = <void Function()>[];
  LiveRoomState _state = const LiveRoomState();

  /// The room as it stands right now.
  LiveRoomState get state => _state;

  /// Every change, for a screen to rebuild on.
  Stream<LiveRoomState> get states => _states.stream;

  /// The room id this side asked for, kept so a reconnect can rejoin the same room.
  String _roomId = '';
  String _privacy = 'open';
  bool _hosting = false;

  void _wire() {
    void on(String type, void Function(Map<String, dynamic> m) fn) {
      _cancels.add(socket.on(type, fn));
    }

    on('live:created', (m) {
      _hosting = true;
      /* the server does not send a roster on create, and the host's own screen has to
         stand up while he is alone in a closed room before anyone is approved: he is
         his own first member, and the first publisher on the stage */
      _emit(_state.copyWith(
        phase: LivePhase.joined,
        roomId: _s(m['roomId']),
        hostUid: _s(m['hostUid']),
        myUid: socket.uid,
        myRole: LiveRole.host,
        members: [LiveMember(uid: socket.uid, role: LiveRole.host)],
        count: 1,
        privacy: _s(m['privacy']).isEmpty ? _privacy : _s(m['privacy']),
      ));
    });

    on('live:joined', (m) {
      final waiting = m['waiting'] == true;
      final uids = (m['viewers'] as List? ?? const []).map(_s).where((u) => u.isNotEmpty);
      _emit(_state.copyWith(
        /* a rejoin while still at the door keeps the waiting phase: the screen must not
           flash back to "not in the room" and then to waiting again */
        phase: waiting ? LivePhase.waiting : LivePhase.joined,
        roomId: _s(m['roomId']),
        hostUid: _s(m['hostUid']),
        myUid: socket.uid,
        privacy: _s(m['privacy']).isEmpty ? _state.privacy : _s(m['privacy']),
        members: _mergeUids(uids),
      ));
    });

    on('live:waiting', (m) {
      _emit(_state.copyWith(
        phase: LivePhase.waiting,
        roomId: _s(m['roomId']).isEmpty ? _state.roomId : _s(m['roomId']),
      ));
    });

    on('live:approved', (m) {
      _emit(_state.copyWith(phase: LivePhase.joined, myRole: liveRoleOf(m['role'])));
    });

    on('live:role', (m) {
      final role = liveRoleOf(m['role']);
      _emit(_state.copyWith(myRole: role, members: _setRole(socket.uid, role)));
    });

    on('live:removed', (m) {
      _emit(_state.copyWith(phase: LivePhase.removed, endedReason: 'removed'));
    });

    on('live:roster', (m) {
      final viewers = m['viewers'];
      final list = <LiveMember>[];
      if (viewers is List) {
        for (final raw in viewers) {
          if (raw is! Map) continue;
          final uid = _s(raw['uid']);
          if (uid.isEmpty) continue;
          final joined = raw['joinedAt'];
          list.add(LiveMember(
            uid: uid,
            role: liveRoleOf(raw['role']),
            joinedAt: joined is num
                ? DateTime.fromMillisecondsSinceEpoch(joined.toInt())
                : DateTime.tryParse(_s(joined)),
          ));
        }
      }
      final mine = list.where((m2) => m2.uid == socket.uid).toList();
      final host = _s(m['hostUid']).isEmpty ? _state.hostUid : _s(m['hostUid']);
      var role = mine.isNotEmpty ? mine.first.role : _state.myRole;
      /* a handover moves the host uid: this side stops being the host as soon as the roster names
         somebody else, even when its own role line has not arrived yet */
      if (role == LiveRole.host && host.isNotEmpty && host != socket.uid) role = LiveRole.viewer;
      _emit(_state.copyWith(
        members: list,
        hostUid: host,
        count: _i(m['count']),
        myRole: role,
        /* the roster is the room's truth: if this side is in it and we were waiting,
           the door opened without us catching live:approved */
        phase: _state.phase == LivePhase.waiting && mine.isNotEmpty && !_isClosedDoor
            ? LivePhase.joined
            : _state.phase,
      ));
    });

    on('live:count', (m) {
      _emit(_state.copyWith(count: _i(m['count']), guests: _i(m['guests'])));
    });

    on('live:viewer_joined', (m) {
      final uid = _s(m['uid']);
      final role = liveRoleOf(m['role']);
      final list = _setRole(uid, role);
      _emit(_state.copyWith(members: list, count: _i(m['count'])));
    });

    on('live:viewer_left', (m) {
      final uid = _s(m['uid']);
      _emit(_state.copyWith(
        members: _state.members.where((x) => x.uid != uid).toList(),
        count: _i(m['count']),
      ));
    });

    on('live:chat_history', (m) {
      final lines = <LiveChatLine>[];
      for (final raw in (m['messages'] as List? ?? const [])) {
        if (raw is! Map) continue;
        lines.add(_line(raw));
      }
      _emit(_state.copyWith(chat: _mergeChat(lines, _state.chat)));
    });

    on('live:chat', (m) {
      _emit(_state.copyWith(chat: _mergeChat([_line(m)], _state.chat)));
    });

    on('live:ended', (m) {
      _emit(_state.copyWith(phase: LivePhase.ended, endedReason: _s(m['reason'])));
    });

    on('live:denied', (m) {
      _emit(_state.copyWith(phase: LivePhase.ended, endedReason: _s(m['reason'])));
    });

    on('error', (m) {
      _emit(_state.copyWith(lastError: _s(m['error']), lastErrorOp: _s(m['op'])));
    });

    /* the socket came back: rejoin, never recreate. Creating again would end the room
       the server already holds and throw every viewer out with live:ended. */
    on('reconnected', (_) {
      if (_roomId.isEmpty) return;
      if (_hosting) {
        socket.send('live:join', {'roomId': _roomId});
      } else {
        socket.send('live:join', {'roomId': _roomId});
      }
    });
  }

  bool get _isClosedDoor => _state.privacy == 'closed' && _state.phase != LivePhase.joined;

  /// Host a room. The room id is the site's live post id, and the token carries the
  /// claim for it when this account owns that post.
  Future<void> host({required String roomId, required String title, String privacy = 'open'}) async {
    _roomId = roomId;
    _privacy = privacy;
    _hosting = true;
    await socket.connect(room: roomId);
    socket.send('live:create', {'title': title, 'privacy': privacy, 'roomId': roomId});
  }

  /// Join a room as a viewer or a guest. On a closed room the answer is `waiting`.
  Future<void> join(String roomId) async {
    _roomId = roomId;
    _hosting = false;
    await socket.connect();
    socket.send('live:join', {'roomId': roomId});
  }

  void approve(String uid) => socket.send('live:approve', {'roomId': _roomId, 'uid': _int(uid)});

  void remove(String uid) => socket.send('live:remove', {'roomId': _roomId, 'uid': _int(uid)});

  void promote(String uid, LiveRole role) => socket.send(
      'live:promote', {'roomId': _roomId, 'uid': _int(uid), 'role': role == LiveRole.guest ? 'guest' : 'viewer'});

  /// Hand the broadcast to a guest (host only).
  ///
  /// The message is the site's own, read from its shipped room script: `live:handover` carrying the
  /// room id and the uid of the person taking over. The server drops the op without a room id, and
  /// answers both sides with `live:role` plus a roster that carries the new host uid.
  void handover(String uid) => socket.send('live:handover', {'roomId': _roomId, 'uid': _int(uid)});

  void who() => socket.send('live:who', {'roomId': _roomId});

  void chat(String text, {String mid = ''}) {
    final clean = text.trim();
    if (clean.isEmpty) return;
    socket.send('live:chat', {'roomId': _roomId, 'text': clean, 'mid': mid});
  }

  /// Leave the room. The socket stays open: the same connection may join another room.
  void leave() {
    if (_roomId.isNotEmpty) socket.send('live:leave', {'roomId': _roomId});
    _emit(_state.copyWith(phase: LivePhase.idle));
  }

  /// End the broadcast (host only).
  void end() {
    if (_roomId.isNotEmpty) socket.send('live:end', {'roomId': _roomId});
  }

  Future<void> dispose() async {
    for (final cancel in _cancels) {
      cancel();
    }
    _cancels.clear();
    await _states.close();
    if (ownsSocket) await socket.close();
  }

  List<LiveMember> _mergeUids(Iterable<String> uids) {
    final known = {for (final m in _state.members) m.uid: m};
    return [
      for (final uid in uids)
        known[uid] ?? LiveMember(uid: uid, role: uid == _state.hostUid ? LiveRole.host : LiveRole.viewer),
    ];
  }

  List<LiveMember> _setRole(String uid, LiveRole role) {
    if (uid.isEmpty) return _state.members;
    final out = [..._state.members];
    final i = out.indexWhere((m) => m.uid == uid);
    if (i == -1) {
      out.add(LiveMember(uid: uid, role: role));
    } else {
      out[i] = out[i].copyWith(role: role);
    }
    return out;
  }

  LiveChatLine _line(Map raw) => LiveChatLine(
        uid: _s(raw['uid']),
        text: _s(raw['text']),
        mid: _s(raw['mid']),
        at: raw['at'] is num ? DateTime.fromMillisecondsSinceEpoch((raw['at'] as num).toInt()) : null,
      );

  /// History first, then anything new, with the same line never added twice: a
  /// reconnect brings the last fifty lines again and they must not double up.
  List<LiveChatLine> _mergeChat(List<LiveChatLine> incoming, List<LiveChatLine> existing) {
    final seen = {for (final l in existing) l.key};
    final out = [...existing];
    for (final line in incoming) {
      if (seen.add(line.key)) out.add(line);
    }
    return out;
  }

  void _emit(LiveRoomState next) {
    _state = next;
    if (!_states.isClosed) _states.add(next);
  }
}

String _s(dynamic v) => v == null ? '' : v.toString();
int _i(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
int _int(String v) => int.tryParse(v) ?? 0;
