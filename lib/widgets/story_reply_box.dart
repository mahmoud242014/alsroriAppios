import 'dart:math';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../screens/feed/money_gifts.dart' show MoneyStatus, moneyStatusFetcher;
import '../utilities/functions.dart';
import 'story_chrome.dart' show StoryReplySheet;

/// POST feed/story/reply {media_id | story_id, message, event_id}. Replaceable in tests.
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) storyReplyApi =
    (body) => sendAPIRequest('feed/story/reply', method: 'POST', body: body);

/// How long a reply may take before its outcome is treated as unknown.
Duration storyReplyTimeout = const Duration(seconds: 20);

bool _digits(String s) => s.isNotEmpty && RegExp(r'^\d+$').hasMatch(s);

/// The body a story reply sends.
///
/// A real story goes by its media id, or its story id when there is no media. A campaign ad story
/// is not a stories row at all: the site builds it from the ads campaigns table, the advertiser is
/// the campaign's owner, and the site resolves them from campaign_id. A campaign id in story_id
/// would be a not-found by design, so the two never share a field here.
Map<String, dynamic> storyReplyBody({
  required String message,
  required String eventId,
  int mediaId = 0,
  String storyId = '',
  String campaignId = '',
}) {
  final body = <String, dynamic>{'message': message, 'event_id': eventId};
  if (_digits(campaignId)) {
    body['campaign_id'] = int.parse(campaignId);
  } else if (mediaId > 0) {
    body['media_id'] = mediaId;
  } else if (_digits(storyId)) {
    body['story_id'] = int.parse(storyId);
  }
  return body;
}

String _newEventId() {
  const abc = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final r = Random.secure();
  return 'sr_${DateTime.now().millisecondsSinceEpoch}_${List.generate(10, (_) => abc[r.nextInt(abc.length)]).join()}';
}

/// Whether the site lets people reply to stories at all (GET feed/money/status carries the switch).
/// An unreadable answer counts as off, so the reply control stays hidden.
Future<bool> storyReplyEnabled() async {
  try {
    return MoneyStatus.fromBody(await moneyStatusFetcher('feed/money/status')).storyReply;
  } catch (_) {
    return false;
  }
}

/// Reply box under someone else's story. The reply goes to the story owner as a chat message
/// (the site creates or reuses the 1:1 conversation). Shown only when GET feed/money/status says
/// story_reply_app_enabled is 1; unreadable counts as off. The site's message is shown on a 400.
/// An unknown outcome keeps the text and the same event_id, never resends by itself, and the
/// next explicit send reuses that event_id so the site can not deliver it twice.
class StoryReplyBox extends StatefulWidget {
  final int mediaId;
  final int storyId;

  /// The campaign of a campaign ad story. Sent as its own field, never as a story id.
  final String campaignId;
  /// Called with true while the field has focus (the story timer pauses) and false when it loses it.
  final ValueChanged<bool>? onFocusChanged;
  /// Called once the site switch is known, so the page can make room for the box only when it shows.
  final ValueChanged<bool>? onEnabled;
  /// Renders the reply sheet the viewer opens from the message pill instead of the inline field.
  final bool sheet;
  /// Whose story it is, for the sheet's privacy line.
  final String name;
  /// The author's own avatar, for the sheet's field.
  final String avatarUrl;
  /// Set when the caller already read the site switch, so the box does not ask twice.
  final bool? enabledOverride;
  /// Called once the site confirms the reply, so a sheet presentation can close itself.
  final VoidCallback? onSent;
  const StoryReplyBox({
    super.key,
    required this.mediaId,
    this.storyId = 0,
    this.campaignId = '',
    this.onFocusChanged,
    this.onEnabled,
    this.sheet = false,
    this.name = '',
    this.avatarUrl = '',
    this.enabledOverride,
    this.onSent,
  });

  @override
  State<StoryReplyBox> createState() => _StoryReplyBoxState();
}

class _StoryReplyBoxState extends State<StoryReplyBox> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _enabled = false;
  bool _sending = false;
  String? _eventId; // kept while an outcome is unknown
  String? _eventText;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => widget.onFocusChanged?.call(_focus.hasFocus));
    _load();
  }

  Future<void> _load() async {
    final known = widget.enabledOverride;
    if (known != null) {
      _enabled = known;
      widget.onEnabled?.call(known);
      return;
    }
    final on = await storyReplyEnabled();
    if (mounted) {
      setState(() => _enabled = on);
      widget.onEnabled?.call(on);
    }
  }

  @override
  void didUpdateWidget(StoryReplyBox old) {
    super.didUpdateWidget(old);
    if (old.mediaId != widget.mediaId) {
      _text.clear();
      _eventId = null;
      _eventText = null;
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _send() async {
    final msg = _text.text.trim();
    if (_sending || msg.isEmpty) return;
    await _sendText(msg);
  }

  Future<void> _sendText(String msg) async {
    setState(() => _sending = true);
    /* the same text keeps its event id after an unknown outcome; edited text is a new message */
    if (_eventId == null || _eventText != msg) {
      _eventId = _newEventId();
      _eventText = msg;
    }
    var ok = false, unknown = false;
    String? err;
    try {
      final r = await storyReplyApi(storyReplyBody(
        message: msg,
        eventId: _eventId!,
        mediaId: widget.mediaId,
        storyId: widget.storyId > 0 ? '${widget.storyId}' : '',
        campaignId: widget.campaignId,
      )).timeout(storyReplyTimeout);
      final b = r['body'];
      final code = r['statusCode'];
      if (code == 200 && b is Map && b['status'] == 'success') {
        ok = true;
      } else if (code is int && code >= 400 && code < 500 && b is Map && b['message'] != null) {
        err = b['message'].toString();
      } else {
        unknown = true;
      }
    } catch (_) {
      unknown = true;
    }
    if (!mounted) return;
    setState(() => _sending = false);
    if (ok) {
      _text.clear();
      _eventId = null;
      _eventText = null;
      _focus.unfocus();
      _toast(tr('Reply sent'));
      widget.onSent?.call();
    } else if (err != null) {
      _eventId = null; /* the site refused it, nothing was stored */
      _eventText = null;
      _toast(err);
    } else if (unknown) {
      _toast(tr('Could not confirm the reply. Tap send to try again, it will not be sent twice.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return const SizedBox.shrink();
    if (widget.sheet) {
      /* the viewer's sheet: same gating, same send path, same event id, presented over the story */
      return StoryReplySheet(
        name: widget.name,
        avatarUrl: widget.avatarUrl,
        controller: _text,
        focusNode: _focus,
        sending: _sending,
        onEmoji: _sendText,
        onSend: _sendText,
      );
    }
    return Container(
      key: const Key('story_reply_box'),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Row(children: [
        Expanded(
          child: TextField(
            key: const Key('story_reply_field'),
            controller: _text,
            focusNode: _focus,
            maxLength: 2000,
            maxLines: 1,
            style: const TextStyle(color: Colors.white),
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _send(),
            decoration: InputDecoration(
              counterText: '',
              isDense: true,
              hintText: tr('Send message'),
              hintStyle: const TextStyle(color: Colors.white60),
              filled: true,
              fillColor: Colors.black45,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: const BorderSide(color: Colors.white38)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: const BorderSide(color: Colors.white)),
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton(
          key: const Key('story_reply_send'),
          onPressed: _sending ? null : _send,
          icon: _sending
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.send, color: Colors.white),
        ),
      ]),
    );
  }
}
