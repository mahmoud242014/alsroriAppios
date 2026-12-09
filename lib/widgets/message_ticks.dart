import 'package:flutter/material.dart';

/// The three states one of my messages can be in, drawn the way WhatsApp draws them: one tick when
/// the server has the message, two grey ticks when every other person has it, two blue ticks when
/// every other person has read it.
enum MessageTickState { sent, delivered, read }

/// The grey of the sent and delivered ticks, and the blue of a read message. Both read clearly on
/// the light and the dark chat background, which is where these ticks sit beside the time.
const Color kMessageTickGrey = Color(0xFF8696A0);
const Color kMessageTickBlue = Color(0xFF34B7F1);

/// How often the sender asks the site for the receipts of an open thread. The app has no socket,
/// so the site is polled; the contract asks for every four to six seconds.
const Duration kChatReceiptsEvery = Duration(seconds: 5);

/// A flag that arrives as true, "1", 1 or "true". Anything else, including a missing field, is off.
bool _on(dynamic v) {
  if (v == null) return false;
  if (v is bool) return v;
  if (v is num) return v != 0;
  final s = v.toString().trim().toLowerCase();
  return s == '1' || s == 'true' || s == 'yes';
}

/// A whole number in any of the shapes a server sends one, or null when the field is not a number.
int? _int(dynamic v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString().trim());
}

/// A timestamp field counts as set when it holds something other than empty or zero.
bool _stamped(dynamic v) {
  if (v == null) return false;
  if (v is num) return v > 0;
  final s = v.toString().trim();
  return s.isNotEmpty && s != '0';
}

MessageTickState _word(String w) {
  switch (w) {
    case 'read':
    case 'seen':
      return MessageTickState.read;
    case 'delivered':
      return MessageTickState.delivered;
    default:
      return MessageTickState.sent;
  }
}

/// The receipt counts on a message: how many people other than the sender, how many have it, how
/// many have read it. Null when the site sent no counts at all.
class MessageReceiptCounts {
  const MessageReceiptCounts(this.total, this.delivered, this.read);

  final int total;
  final int delivered;
  final int read;

  /// True when the thread has more than one other person, which is when "read of total" is worth
  /// showing beside the ticks.
  bool get isGroup => total > 1;

  static MessageReceiptCounts? of(Map<String, dynamic> message) {
    final total = _int(message['status_total'] ?? message['total']);
    if (total == null || total <= 0) return null;
    return MessageReceiptCounts(
      total,
      _int(message['status_delivered_count'] ?? message['delivered']) ?? 0,
      _int(message['status_read_count'] ?? message['read']) ?? 0,
    );
  }
}

/// The tick state of a message, from the fields the site sends.
///
/// The site's own rule is the first one applied: read when every recipient has read it, delivered
/// when every recipient has it, otherwise sent. Those come as `status` plus `status_total`,
/// `status_delivered_count` and `status_read_count`; the receipt rows use the shorter `total`,
/// `delivered` and `read`, and both are accepted.
///
/// Without counts, a per-message status word, a `seen`/`read`/`delivered` flag or a
/// `seen_at`/`read_at`/`delivered_at` timestamp is used.
///
/// When the site sends none of those, the thread-level seen the app already has stands in: the
/// site's `seen_name_list` says the other person has seen the conversation, so every message of
/// mine in it has been read. A later per-message field simply takes over.
///
/// A message of the other person never carries ticks, and a message nothing is known about counts
/// as sent: it exists on the server, which is all one tick claims.
MessageTickState messageTickStateOf(
  Map<String, dynamic> message, {
  bool mine = true,
  bool threadSeen = false,
}) {
  if (!mine) return MessageTickState.sent;

  final counts = MessageReceiptCounts.of(message);
  if (counts != null) {
    if (counts.read >= counts.total) return MessageTickState.read;
    if (counts.delivered >= counts.total) return MessageTickState.delivered;
    return MessageTickState.sent;
  }

  final word = '${message['status'] ?? message['message_status'] ?? ''}'
      .trim()
      .toLowerCase();
  if (word == 'read' || word == 'seen' || word == 'delivered' || word == 'sent') {
    return _word(word);
  }

  if (_on(message['seen']) ||
      _on(message['is_read']) ||
      _on(message['read']) ||
      _stamped(message['seen_at']) ||
      _stamped(message['read_at'])) {
    return MessageTickState.read;
  }

  if (_on(message['delivered']) ||
      _on(message['is_delivered']) ||
      _stamped(message['delivered_at'])) {
    return MessageTickState.delivered;
  }

  if (threadSeen) return MessageTickState.read;
  return MessageTickState.sent;
}

int _rank(MessageTickState s) {
  switch (s) {
    case MessageTickState.sent:
      return 0;
    case MessageTickState.delivered:
      return 1;
    case MessageTickState.read:
      return 2;
  }
}

/// Merges one row of the site's receipts answer into a message. The status only ever advances, so
/// a late or out-of-order answer can never take a blue tick back to grey, and the counts move with
/// it so a group can show three of four without losing the tick it already had. Returns true when
/// the message changed.
bool applyReceiptRow(Map<dynamic, dynamic> message, Map<dynamic, dynamic> row) {
  final current = messageTickStateOf(Map<String, dynamic>.from(message));
  final incoming = messageTickStateOf(Map<String, dynamic>.from(row));
  if (_rank(incoming) < _rank(current)) return false;

  var changed = false;
  void put(String key, dynamic value) {
    if (value == null) return;
    if (message[key] == value) return;
    message[key] = value;
    changed = true;
  }

  put('status_total', _int(row['total'] ?? row['status_total']));
  put('status_delivered_count',
      _int(row['delivered'] ?? row['status_delivered_count']));
  put('status_read_count', _int(row['read'] ?? row['status_read_count']));

  final word = '${row['status'] ?? ''}'.trim().toLowerCase();
  if (word.isNotEmpty && _rank(_word(word)) >= _rank(current)) {
    put('status', word);
  }
  return changed;
}

/// The ticks beside the time on one of my messages. One tick for sent, two grey for delivered, two
/// blue for read, and on a group thread the read count out of the total while it is still short.
/// Each state has its own key so a test can name what it sees.
class MessageTicks extends StatelessWidget {
  const MessageTicks({
    super.key,
    required this.state,
    this.counts,
    this.size = 15,
    this.grey,
    this.blue,
  });

  final MessageTickState state;
  final MessageReceiptCounts? counts;
  final double size;
  final Color? grey;
  final Color? blue;

  @override
  Widget build(BuildContext context) {
    final c = counts;
    final showCount =
        c != null && c.isGroup && state != MessageTickState.read;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showCount)
          Padding(
            padding: const EdgeInsets.only(right: 2),
            child: Text(
              '${c.read}/${c.total}',
              key: const Key('tick_counts'),
              style: TextStyle(fontSize: size - 3, color: grey ?? kMessageTickGrey),
            ),
          ),
        _icon(),
      ],
    );
  }

  Widget _icon() {
    switch (state) {
      case MessageTickState.sent:
        return Icon(Icons.check,
            key: const Key('tick_sent'),
            size: size,
            color: grey ?? kMessageTickGrey);
      case MessageTickState.delivered:
        return Icon(Icons.done_all,
            key: const Key('tick_delivered'),
            size: size,
            color: grey ?? kMessageTickGrey);
      case MessageTickState.read:
        return Icon(Icons.done_all,
            key: const Key('tick_read'),
            size: size,
            color: blue ?? kMessageTickBlue);
    }
  }
}
