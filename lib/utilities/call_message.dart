/// One call, as a chat row: what kind it was, which way it went, and how long it lasted.
///
/// The site writes a chat message for every call it places, answered or not, so the row is read from
/// that message rather than from a call log the app keeps. The fields the site sends today are
/// `call_kind` (0 for an ordinary message) and `call_duration`; the direction is the row's own
/// `user_id` against the viewer, and the outcome is read from whichever status field the answer
/// carries, falling back to the duration (a call with no seconds was never answered).
library;

enum CallKind { audio, video }

enum CallOutcome {
  /// Both sides were connected; [CallLog.duration] says for how long.
  answered,

  /// It rang and nobody picked up.
  unanswered,

  /// The person being called refused it.
  declined,

  /// The caller hung up before it was answered.
  cancelled,
}

class CallLog {
  final CallKind kind;
  final CallOutcome outcome;
  final bool outgoing;
  final Duration duration;

  const CallLog({
    required this.kind,
    required this.outcome,
    required this.outgoing,
    this.duration = Duration.zero,
  });

  /// True when this message is a call row rather than something somebody typed.
  static bool isCallMessage(Map message) => from(message, outgoing: false) != null;

  /// Reads a chat message as a call row, or null when it is an ordinary message.
  static CallLog? from(Map message, {required bool outgoing}) {
    final kind = _kindOf(message);
    if (kind == null) return null;
    final duration = _durationOf(message);
    return CallLog(
      kind: kind,
      outcome: _outcomeOf(message, duration: duration),
      outgoing: outgoing,
      duration: duration,
    );
  }

  static const _audioWords = ['audio', 'voice', 'صوتية', 'صوت'];
  static const _videoWords = ['video', 'فيديو', 'مرئية'];

  static CallKind? _kindOf(Map message) {
    final raw = '${message['call_kind'] ?? ''}'.trim().toLowerCase();
    final text = _text(message).toLowerCase();
    if (raw.isNotEmpty && raw != '0' && raw != 'false' && raw != 'null') {
      if (_videoWords.any(raw.contains)) return CallKind.video;
      if (_audioWords.any(raw.contains)) return CallKind.audio;
      /* the site's own numbering: 1 voice, 2 video. Anything else numeric is a call we cannot
         name, which the text still can */
      if (raw == '1') return CallKind.audio;
      if (raw == '2') return CallKind.video;
    }
    if (_videoWords.any(text.contains) && text.contains('call') ||
        text.contains('مكالمة فيديو')) {
      return CallKind.video;
    }
    if (text.contains('voice call') || text.contains('مكالمة صوتية')) {
      return CallKind.audio;
    }
    return null;
  }

  static Duration _durationOf(Map message) {
    final raw = message['call_duration'];
    final seconds = raw is int ? raw : int.tryParse('${raw ?? ''}');
    if (seconds != null && seconds > 0) return Duration(seconds: seconds);
    /* the site prints the length inside the row's own words ("Voice Call 0:16"), so a payload
       without call_duration still carries the answer there */
    final match = RegExp(r'(\d{1,3}):(\d{2})').firstMatch(_text(message));
    if (match == null) return Duration.zero;
    return Duration(minutes: int.parse(match.group(1)!), seconds: int.parse(match.group(2)!));
  }

  static CallOutcome _outcomeOf(Map message, {required Duration duration}) {
    /* call_state is the field the server keeps for this; it is set on every state but the one
       the call module has not shipped yet, so the duration covers an answered call without it */
    final said = '${message['call_state'] ?? ''}'.trim().toLowerCase();
    if (said == 'answered') return CallOutcome.answered;
    if (said == 'declined') return CallOutcome.declined;
    if (said == 'cancelled' || said == 'canceled') return CallOutcome.cancelled;
    if (said == 'missed') return CallOutcome.unanswered;
    if (duration > Duration.zero) return CallOutcome.answered;
    /* a call row with neither a state nor a length was never answered */
    return CallOutcome.unanswered;
  }

  static String _text(Map message) =>
      '${message['message_decoded'] ?? message['message_orginal_decoded'] ?? message['message'] ?? ''}';
}
