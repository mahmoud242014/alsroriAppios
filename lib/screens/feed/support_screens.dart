import 'dart:math';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import '../../utilities/status_text.dart';
import '../../common/app_tokens.dart';
import '../../widgets/empty_state.dart';

/// Support center (tickets only). Replaceable in tests.
Future<Map<String, dynamic>> Function(String endpoint, {String method, Map<String, dynamic>? body, Map<String, dynamic>? query}) supportApi =
    (endpoint, {method = 'GET', body, query}) => sendAPIRequest(endpoint, method: method, body: body, queryParameters: query);

Duration supportTimeout = const Duration(seconds: 20);

String _eid() {
  const abc = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final r = Random.secure();
  return 'sp_${DateTime.now().millisecondsSinceEpoch}_${List.generate(10, (_) => abc[r.nextInt(abc.length)]).join()}';
}

String _s(dynamic v) => v == null ? '' : '$v';

/// Reads a response: data map on success, otherwise the site's message (4xx) or null (unknown).
/// `ok` is the site's own success verdict, and it does not depend on the shape of `data`: a write
/// that answers 200 with `data: null` did happen, and calling that unknown would tell the user
/// a ticket they just opened was not created.
({Map? data, String? error, bool unknown, bool ok}) _read(Map<String, dynamic> r) {
  final b = r['body'];
  final c = r['statusCode'];
  if (c == 200 && b is Map && b['status'] == 'success') {
    final d = b['data'];
    return (data: d is Map ? d : null, error: null, unknown: false, ok: true);
  }
  if (c is int && c >= 400 && c < 500 && b is Map && b['message'] != null) {
    return (data: null, error: serverMessage('${b['message']}'), unknown: false, ok: false);
  }
  return (data: null, error: null, unknown: true, ok: false);
}

/// The site's own message, but only when it is Arabic. The API answers an unsupported route with
/// an English sentence ("Please use the website for the support center"), and an English sentence
/// in an Arabic screen reads as a bug. Anything without Arabic letters becomes our own line, which
/// says what is actually happening instead of pointing the user somewhere else.
final _arabic = RegExp(r'[\u0600-\u06FF]');
String serverMessage(String? message) {
  final m = (message ?? '').trim();
  if (m.isEmpty || !_arabic.hasMatch(m)) return tr('Support is not reachable right now.');
  return m;
}

const kTicketStatuses = ['opened', 'in_progress', 'pending', 'solved', 'closed'];
/// Whether a reply is the author's own. The site sends `mine` as a boolean and `author` as
/// "me" or "Support Agent"; either one is enough, so a row that carries only `author` is still
/// drawn on the right side instead of looking like the agent's.
bool replyIsMine(Map r) {
  final m = r['mine'];
  if (m == true || m == 1 || m == 'true') return true;
  return _s(r['author']).toLowerCase() == 'me';
}

String ticketStatusLabel(String s) => ticketStatusText(s);

class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});
  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  final List<Map> _tickets = [];
  Map _stats = {};
  String _status = '';
  int _page = 1;
  bool _more = false, _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      if (reset) _page = 1;
    });
    String? err;
    try {
      final r = _read(await supportApi('feed/support', query: {if (_status.isNotEmpty) 'status': _status, 'page': '$_page'}));
      if (r.data != null) {
        if (reset) _tickets.clear();
        for (final t in (r.data!['tickets'] as List? ?? [])) {
          if (t is Map) _tickets.add(t);
        }
        _stats = r.data!['stats'] is Map ? r.data!['stats'] as Map : {};
        _more = r.data!['has_more'] == true;
        _page++;
      } else {
        err = r.error ?? tr('Could not load your tickets');
      }
    } catch (_) {
      err = tr('Could not load your tickets');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
  }

  Future<void> _new() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const NewTicketScreen()));
    if (ok == true) _load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Support'))),
      floatingActionButton: FloatingActionButton.extended(key: const Key('support_new'), onPressed: _new, icon: const Icon(Icons.add), label: Text(tr('New ticket'))),
      body: Column(children: [
        SizedBox(
          height: 52,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), children: [
            for (final s in ['', ...kTicketStatuses])
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: ChoiceChip(
                  key: Key('support_filter_$s'),
                  label: Text(s.isEmpty ? '${tr('All')} ${_s(_stats['total'])}'.trim() : '${ticketStatusLabel(s)} ${_s(_stats[s])}'.trim()),
                  selected: _status == s,
                  onSelected: (_) {
                    _status = s;
                    _load(reset: true);
                  },
                ),
              ),
          ]),
        ),
        Expanded(
          child: _error != null && _tickets.isEmpty
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_error!, key: const Key('support_error')),
                  TextButton(key: const Key('support_retry'), onPressed: () => _load(reset: true), child: Text(tr('Retry'))),
                ]))
              : _tickets.isEmpty && !_busy
                  ? EmptyState(
                      key: const Key('support_empty'),
                      icon: Icons.support_agent,
                      title: tr('No tickets yet'),
                      hint: tr('Open a ticket and the answer lands here.'))
                  : ListView(children: [
                      for (final t in _tickets)
                        ListTile(
                          key: Key('ticket_${t['ticket_id']}'),
                          title: Text(_s(t['subject']), maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text('${ticketStatusLabel(_s(t['status']))} · ${_s(t['replies'])} ${tr('replies')}'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () async {
                            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => TicketScreen(ticketId: int.tryParse(_s(t['ticket_id'])) ?? 0)));
                            if (mounted) _load(reset: true);
                          },
                        ),
                      if (_busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
                      if (_more && !_busy) TextButton(key: const Key('support_more'), onPressed: _load, child: Text(tr('Load more'))),
                      const SizedBox(height: 80),
                    ]),
        ),
      ]),
    );
  }
}

class NewTicketScreen extends StatefulWidget {
  const NewTicketScreen({super.key});
  @override
  State<NewTicketScreen> createState() => _NewTicketScreenState();
}

class _NewTicketScreenState extends State<NewTicketScreen> {
  final _subject = TextEditingController();
  final _text = TextEditingController();
  bool _sending = false;
  String? _eventId, _sig, _msg;

  Future<void> _send() async {
    final sub = _subject.text.trim(), txt = _text.text.trim();
    if (_sending) return;
    if (sub.length < 3 || txt.length < 10) {
      setState(() => _msg = tr('Subject needs 3 or more characters and the message 10 or more.'));
      return;
    }
    setState(() {
      _sending = true;
      _msg = null;
    });
    final sig = '$sub\u0000$txt';
    if (_eventId == null || _sig != sig) {
      _eventId = _eid();
      _sig = sig;
    }
    String? msg;
    var done = false;
    try {
      final r = _read(await supportApi('feed/support/ticket', method: 'POST', body: {'subject': sub, 'text': txt, 'event_id': _eventId}).timeout(supportTimeout));
      if (r.ok) {
        done = true;
      } else if (r.error != null) {
        msg = r.error;
        _eventId = null;
      } else {
        msg = tr('Could not confirm the ticket. Tap send to try again, it will not be created twice.');
      }
    } catch (_) {
      msg = tr('Could not confirm the ticket. Tap send to try again, it will not be created twice.');
    }
    if (!mounted) return;
    if (done) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _sending = false;
      _msg = msg;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('New ticket'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(key: const Key('ticket_subject'), controller: _subject, maxLength: 255, enabled: !_sending, decoration: InputDecoration(labelText: tr('Subject'), border: const OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(key: const Key('ticket_text'), controller: _text, maxLength: 10000, minLines: 6, maxLines: 12, enabled: !_sending, decoration: InputDecoration(labelText: tr('Message'), border: const OutlineInputBorder())),
        if (_msg != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_msg!, key: const Key('ticket_msg'), style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 12),
        FilledButton(key: const Key('ticket_send'), onPressed: _sending ? null : _send, child: Text(tr('Send'))),
      ]),
    );
  }
}

class TicketScreen extends StatefulWidget {
  final int ticketId;
  const TicketScreen({super.key, required this.ticketId});
  @override
  State<TicketScreen> createState() => _TicketScreenState();
}

class _TicketScreenState extends State<TicketScreen> {
  Map? _ticket;
  List<Map> _replies = [];
  String? _error, _msg;
  bool _loading = true, _sending = false;
  final _reply = TextEditingController();
  String? _eventId, _eventText;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    String? err;
    try {
      final r = _read(await supportApi('feed/support/ticket', query: {'id': '${widget.ticketId}'}));
      if (r.data != null) {
        _ticket = r.data!['ticket'] is Map ? r.data!['ticket'] as Map : null;
        _replies = [for (final x in (r.data!['replies'] as List? ?? [])) if (x is Map) x];
      } else {
        err = r.error ?? tr('Could not load this ticket');
      }
    } catch (_) {
      err = tr('Could not load this ticket');
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = err;
    });
  }

  Future<void> _send() async {
    final txt = _reply.text.trim();
    if (_sending) return;
    if (txt.length < 10) {
      setState(() => _msg = tr('A reply needs 10 or more characters.'));
      return;
    }
    setState(() {
      _sending = true;
      _msg = null;
    });
    if (_eventId == null || _eventText != txt) {
      _eventId = _eid();
      _eventText = txt;
    }
    String? msg;
    var done = false;
    try {
      final r = _read(await supportApi('feed/support/reply', method: 'POST', body: {'ticket_id': widget.ticketId, 'text': txt, 'event_id': _eventId}).timeout(supportTimeout));
      if (r.ok) {
        done = true;
      } else if (r.error != null) {
        msg = r.error;
        _eventId = null;
        _eventText = null;
      } else {
        msg = tr('Could not confirm the reply. Tap send to try again, it will not be sent twice.');
      }
    } catch (_) {
      msg = tr('Could not confirm the reply. Tap send to try again, it will not be sent twice.');
    }
    if (!mounted) return;
    if (done) {
      _reply.clear();
      _eventId = null;
      _eventText = null;
      setState(() => _sending = false);
      _load();
      return;
    }
    setState(() {
      _sending = false;
      _msg = msg;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = _ticket;
    return Scaffold(
      appBar: AppBar(title: Text(t == null ? tr('Ticket') : _s(t['subject']), maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: _loading && t == null
          ? const Center(child: CircularProgressIndicator())
          : t == null
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_error ?? tr('Could not load this ticket'), key: const Key('ticket_error')),
                  TextButton(onPressed: _load, child: Text(tr('Retry'))),
                ]))
              : Column(children: [
                  Expanded(
                    child: ListView(padding: const EdgeInsets.all(16), children: [
                      Row(children: [
                        Text(ticketStatusLabel(_s(t['status'])), key: const Key('ticket_status'), style: const TextStyle(fontWeight: FontWeight.w600)),
                        /* the thread ticket counts its replies under replies_count, not replies */
                        if (t['replies_count'] != null)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(start: 10),
                            child: Text('${_s(t['replies_count'])} ${tr('replies')}',
                                key: const Key('ticket_replies_count'),
                                style: TextStyle(color: context.tokens.textSecondary, fontSize: 12)),
                          ),
                      ]),
                      const SizedBox(height: 8),
                      Text(_s(t['text'])),
                      const Divider(height: 28),
                      for (final r in _replies)
                        Align(
                          key: Key('reply_${r['reply_id']}'),
                          alignment: replyIsMine(r) ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            padding: const EdgeInsets.all(10),
                            constraints: const BoxConstraints(maxWidth: 300),
                            decoration: BoxDecoration(
                                color: replyIsMine(r)
                                    ? Color.alphaBlend(context.tokens.brand.withValues(alpha: 0.14), context.tokens.surface)
                                    : context.tokens.surfaceHigh,
                                borderRadius: BorderRadius.circular(12)),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(replyIsMine(r) ? tr('You') : tr('Support Agent'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: context.tokens.textSecondary)),
                              Text(_s(r['text']), style: TextStyle(color: context.tokens.textPrimary)),
                            ]),
                          ),
                        ),
                    ]),
                  ),
                  if (_msg != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(_msg!, key: const Key('reply_msg'), style: const TextStyle(color: Colors.red))),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                      child: Row(children: [
                        Expanded(child: TextField(key: const Key('reply_text'), controller: _reply, enabled: !_sending, minLines: 1, maxLines: 4, decoration: InputDecoration(hintText: tr('Write a reply'), border: const OutlineInputBorder(), isDense: true))),
                        IconButton(key: const Key('reply_send'), onPressed: _sending ? null : _send, icon: const Icon(Icons.send)),
                      ]),
                    ),
                  ),
                ]),
    );
  }
}
