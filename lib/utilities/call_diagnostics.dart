import 'package:flutter/foundation.dart';

/// What a call actually did, in numbers, on the phone itself.
///
/// The call screen used to say "connected" because the site's own call row was answered, which is
/// a fact about an HTTP poll and not about the media: a call that carried nothing looked exactly
/// like one that worked. Every fact the screen needs to tell those two apart is counted here -
/// how many candidates this side gathered, how many the other side's arrived, what the two
/// connection states say, and which pair was picked - and one line summarises it so it can be
/// copied off the phone and sent.
@immutable
class CallDiagnostic {
  const CallDiagnostic({
    this.socketOpen = false,
    this.socketUrl = '',
    this.socketClose = '',
    this.callId = '',
    this.room = '',
    this.peer = '',
    this.offerSent = '',
    this.answerReceived = '',
    this.siteState = '',
    this.localCandidates = 0,
    this.remoteCandidates = 0,
    this.iceState = '',
    this.connectionState = '',
    this.iceServers = 0,
    this.turnServers = 0,
    this.iceNote = '',
    this.selectedPair = '',
  });

  /// Whether the signalling socket was open when the call started, and the server had already
  /// greeted it: a socket the server never answered is not a socket the other side can reach.
  final bool socketOpen;

  /// The URL the socket actually opened on, with the token masked, and why it ended when it did
  /// (`code reason`, or the error that arrived instead). Both turn "connecting" into a fact.
  final String socketUrl;
  final String socketClose;

  /// The close read back in words, for the two cases that look like a network fault and are not:
  /// the server never greeting the socket, and the account holding too many sockets open.
  String get socketNote {
    if (socketClose.isEmpty) return '';
    if (socketClose.contains('no hello')) {
      return 'opened but the server never greeted it';
    }
    if (socketClose.contains('503')) {
      return 'the server refused it (503): too many open sockets on this account';
    }
    return '';
  }
  final String callId;
  final String room;
  final String peer;

  /// When this side's offer went out and when the other side's answer arrived, as `HH:mm:ss`.
  final String offerSent;
  final String answerReceived;

  /// What the site's own row says (`chat/calls/status`) and when: the answer that the socket may
  /// never deliver still shows here, so "the row was answered and the screen says not received"
  /// is visible in one line instead of being a contradiction to argue about.
  final String siteState;

  /// Candidates gathered here, and candidates that arrived from the other side. The second number
  /// is the decisive one: zero means the exchange never happened and no pair can ever be found.
  final int localCandidates;
  final int remoteCandidates;

  /// `new`/`checking`/`connected`/`failed`/`disconnected`/`closed`, and the same for the peer
  /// connection as a whole.
  final String iceState;
  final String connectionState;

  /// How many ICE servers the site handed over, and how many of them are relays.
  final int iceServers;
  final int turnServers;

  /// What the site said when it was asked for the list: how many servers and relays it handed
  /// over, or the exact reason the call was refused instead of started on STUN alone.
  final String iceNote;

  /// The kind of the pair the connection picked: host, srflx, prflx or relay. Empty until known.
  final String selectedPair;

  CallDiagnostic copyWith({
    bool? socketOpen,
    String? socketUrl,
    String? socketClose,
    String? callId,
    String? room,
    String? peer,
    String? offerSent,
    String? answerReceived,
  String? siteState,
    int? localCandidates,
    int? remoteCandidates,
    String? iceState,
    String? connectionState,
    int? iceServers,
    int? turnServers,
    String? iceNote,
    String? selectedPair,
  }) =>
      CallDiagnostic(
        socketOpen: socketOpen ?? this.socketOpen,
        socketUrl: socketUrl ?? this.socketUrl,
        socketClose: socketClose ?? this.socketClose,
        callId: callId ?? this.callId,
        room: room ?? this.room,
        peer: peer ?? this.peer,
        offerSent: offerSent ?? this.offerSent,
        answerReceived: answerReceived ?? this.answerReceived,
        siteState: siteState ?? this.siteState,
        localCandidates: localCandidates ?? this.localCandidates,
        remoteCandidates: remoteCandidates ?? this.remoteCandidates,
        iceState: iceState ?? this.iceState,
        connectionState: connectionState ?? this.connectionState,
        iceServers: iceServers ?? this.iceServers,
        turnServers: turnServers ?? this.turnServers,
        iceNote: iceNote ?? this.iceNote,
        selectedPair: selectedPair ?? this.selectedPair,
      );

  /// The panel's rows, in the order they answer "why did no picture arrive".
  List<(String, String)> get rows => <(String, String)>[
        ('signaling socket', socketOpen ? 'open' : 'closed'),
        ('socket url', socketUrl.isEmpty ? '-' : socketUrl),
        ('socket close', socketClose.isEmpty ? '-' : socketClose),
        if (socketNote.isNotEmpty) ('socket note', socketNote),
        ('callId', callId.isEmpty ? '-' : callId),
        ('room', room.isEmpty ? '-' : room),
        ('peer uid', peer.isEmpty ? '-' : peer),
        ('offer sent', offerSent.isEmpty ? 'not sent' : offerSent),
        ('answer received', answerReceived.isEmpty ? 'not received' : answerReceived),
        ('site row', siteState.isEmpty ? '-' : siteState),
        ('local candidates', '$localCandidates'),
        ('remote candidates', '$remoteCandidates'),
        ('iceConnectionState', iceState.isEmpty ? '-' : iceState),
        ('connectionState', connectionState.isEmpty ? '-' : connectionState),
        ('iceServers', '$iceServers (turn: $turnServers)'),
        ('ice list', iceNote.isEmpty ? '-' : iceNote),
        ('selected pair', selectedPair.isEmpty ? '-' : selectedPair),
      ];

  /// One line, meant to be copied and sent as it is.
  String get summary => [
        'call ${callId.isEmpty ? '?' : callId}',
        'peer ${peer.isEmpty ? '?' : peer}',
        'socket ${socketOpen ? 'open' : 'closed'}',
        'offer ${offerSent.isEmpty ? '-' : offerSent}',
        'answer ${answerReceived.isEmpty ? '-' : answerReceived}',
        'site ${siteState.isEmpty ? '-' : siteState}',
        'ice ${iceState.isEmpty ? '-' : iceState}',
        'conn ${connectionState.isEmpty ? '-' : connectionState}',
        'cand $localCandidates/$remoteCandidates',
        'servers $iceServers/turn $turnServers',
        'pair ${selectedPair.isEmpty ? '-' : selectedPair}',
      ].join(' | ');
}

/// The live state of the call on screen. One call at a time, so one notifier.
final ValueNotifier<CallDiagnostic> callDiagnostic =
    ValueNotifier<CallDiagnostic>(const CallDiagnostic());

/// The clock the timestamps read, so a test can pin it.
String Function() callDiagnosticClock = () {
  final now = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
};

/// Start a fresh record for a call that is about to ring or dial.
void callDiagStart({
  String callId = '',
  String room = '',
  String peer = '',
  bool socketOpen = false,
  String socketUrl = '',
  String socketClose = '',
}) {
  callDiagnostic.value = CallDiagnostic(
    callId: callId,
    room: room,
    peer: peer,
    socketOpen: socketOpen,
    socketUrl: socketUrl,
    socketClose: socketClose,
  );
}

/// Change what is known, leaving every other field as it was.
void callDiagUpdate({
  bool? socketOpen,
  String? callId,
  String? room,
  String? peer,
  String? offerSent,
  String? answerReceived,
  String? siteState,
  int? localCandidates,
  int? remoteCandidates,
  String? iceState,
  String? connectionState,
  int? iceServers,
  int? turnServers,
  String? iceNote,
  String? selectedPair,
}) {
  callDiagnostic.value = callDiagnostic.value.copyWith(
    socketOpen: socketOpen,
    callId: callId,
    room: room,
    peer: peer,
    offerSent: offerSent,
    answerReceived: answerReceived,
    localCandidates: localCandidates,
    remoteCandidates: remoteCandidates,
    iceState: iceState,
    connectionState: connectionState,
    iceServers: iceServers,
    turnServers: turnServers,
    iceNote: iceNote,
    selectedPair: selectedPair,
  );
}

/// One more candidate gathered here.
void callDiagLocalCandidate() =>
    callDiagUpdate(localCandidates: callDiagnostic.value.localCandidates + 1);

/// One more candidate arrived from the other side.
void callDiagRemoteCandidate() =>
    callDiagUpdate(remoteCandidates: callDiagnostic.value.remoteCandidates + 1);

/// The answer arrived: the only proof that the other side got the offer.
void callDiagAnswered() => callDiagUpdate(answerReceived: callDiagnosticClock());

/// The offer went out.
void callDiagOffered() => callDiagUpdate(offerSent: callDiagnosticClock());

/// Clear it when the call is over, so the next one starts from nothing.
void callDiagClear() => callDiagnostic.value = const CallDiagnostic();

/// A call that cannot be prepared, with the reason in words the panel can show.
///
/// The app used to fall back to a STUN-only list in silence, and a call on STUN alone reaches the
/// "connected" screen with no media in either direction - the worst outcome, because it looks like
/// it worked. A call that cannot be given a relay is now refused before it starts.
class CallSetupRefused implements Exception {
  const CallSetupRefused(this.reason);
  final String reason;
  @override
  String toString() => 'CallSetupRefused: $reason';
}
