import 'dart:async';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../utilities/functions.dart';

/// Who can be mentioned, as the site describes a member.
@immutable
class MentionCandidate {
  const MentionCandidate({
    required this.userId,
    required this.username,
    required this.fullname,
    this.picture = '',
    this.verified = false,
  });

  final String userId;
  final String username;
  final String fullname;
  final String picture;
  final bool verified;

  /// What goes into the text. The site does not link `@name`: it stores and notifies a mention as
  /// `[name]` (the server proved it: a mention written that way made a notifications row), so the
  /// brackets are the form that actually reaches the person.
  String get insertion => '[$username]';

  String get label => fullname.trim().isEmpty ? username : fullname.trim();
}

/// The search behind the suggestions. Swapped in tests; the default asks the site's own member
/// search, which is the same `feed/search` the search screen uses with its users tab.
Future<List<MentionCandidate>> Function(String query) mentionSearch = (query) async {
  /* one char is a 400 on the site, and the limit is 1..20, so the caller's minChars and maxResults
     are mirrored here to keep the request inside the contract */
  final answer = await sendAPIRequest('feed/search',
      queryParameters: {'q': query, 'tab': 'users', 'limit': '8', 'offset': '0'});
  return parseMentionRows(answer['body']);
};

/// Reads the site's answer into candidates.
///
/// The server's own example row is `{user_id, user_name, user_firstname, user_lastname,
/// user_picture, user_verified}` with the picture already a finished URL, and the search screen
/// reads the name the same way; a row with no handle is dropped because there is nothing to insert.
List<MentionCandidate> parseMentionRows(dynamic body) {
  final data = body is Map ? body['data'] : null;
  final rows = data is List ? data : (data is Map && data['items'] is List ? data['items'] as List : const []);
  final out = <MentionCandidate>[];
  for (final row in rows.whereType<Map>()) {
    final username = plainText('${row['user_name'] ?? ''}').trim();
    if (username.isEmpty) continue;
    final first = plainText('${row['user_firstname'] ?? ''}').trim();
    final last = plainText('${row['user_lastname'] ?? ''}').trim();
    final combined = '$first $last'.trim();
    out.add(MentionCandidate(
      userId: '${row['user_id'] ?? ''}',
      username: username,
      fullname: combined.isNotEmpty
          ? combined
          : plainText('${row['user_fullname'] ?? row['name'] ?? ''}').trim(),
      picture: '${row['user_picture'] ?? ''}'.trim(),
      verified: isTrue(row['user_verified']),
    ));
  }
  return out;
}

/// The `@token` the caret is inside, or null when it is not in one.
///
/// A mention is only live while the token has no space in it and the `@` sits at the start of the
/// text or right after a space: an email address in a message must never open the list.
({int start, String query})? activeMention(String text, int caret) {
  if (caret < 0 || caret > text.length) return null;
  final before = text.substring(0, caret);
  final at = before.lastIndexOf('@');
  if (at < 0) return null;
  if (at > 0) {
    final prev = before[at - 1];
    if (prev != ' ' && prev != '\n' && prev != '\t') return null;
  }
  final token = before.substring(at + 1);
  if (token.contains(' ') || token.contains('\n') || token.contains('@')) return null;
  return (start: at, query: token);
}

/// Replaces the live token with the chosen handle and leaves the caret after it.
void insertMention(TextEditingController controller, MentionCandidate pick, {int? caret}) {
  final text = controller.text;
  final at = caret ?? controller.selection.baseOffset;
  final live = activeMention(text, at < 0 ? text.length : at);
  if (live == null) return;
  final end = at < 0 ? text.length : at;
  final next = text.replaceRange(live.start, end, '${pick.insertion} ');
  controller.value = TextEditingValue(
    text: next,
    selection: TextSelection.collapsed(offset: live.start + pick.insertion.length + 1),
  );
}

/// The suggestion list that sits above a text field.
///
/// It draws nothing at all until a live `@token` of at least [minChars] characters exists, so an
/// ordinary composer looks exactly as it did. The search waits [debounce] after the last keystroke
/// and keeps only [maxResults], which is what makes it feel like the list people know.
class MentionSuggestions extends StatefulWidget {
  const MentionSuggestions({
    super.key,
    required this.controller,
    this.search,
    this.minChars = 2,
    this.maxResults = 8,
    this.debounce = const Duration(milliseconds: 250),
    this.onPicked,
    this.style,
  });

  final TextEditingController controller;
  final Future<List<MentionCandidate>> Function(String query)? search;
  final int minChars;
  final int maxResults;
  final Duration debounce;
  final void Function(MentionCandidate pick)? onPicked;
  final TextStyle? style;

  @override
  State<MentionSuggestions> createState() => _MentionSuggestionsState();
}

class _MentionSuggestionsState extends State<MentionSuggestions> {
  Timer? _timer;
  int _generation = 0;
  String _query = '';
  List<MentionCandidate> _results = const [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(MentionSuggestions old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.controller.removeListener(_onText);
    super.dispose();
  }

  void _onText() {
    final caret = widget.controller.selection.baseOffset;
    final live = activeMention(widget.controller.text, caret < 0 ? widget.controller.text.length : caret);
    if (live == null || live.query.length < widget.minChars) {
      _timer?.cancel();
      _generation++;
      if (_query.isNotEmpty || _results.isNotEmpty || _loading) {
        setState(() {
          _query = '';
          _results = const [];
          _loading = false;
        });
      }
      return;
    }
    if (live.query == _query) return;
    _query = live.query;
    _timer?.cancel();
    final mine = ++_generation;
    setState(() => _loading = true);
    _timer = Timer(widget.debounce, () async {
      List<MentionCandidate> found;
      try {
        final ask = widget.search ?? mentionSearch;
        found = await ask(live.query);
      } catch (_) {
        found = const [];
      }
      if (!mounted || mine != _generation) return;
      setState(() {
        _results = found.take(widget.maxResults).toList();
        _loading = false;
      });
    });
  }

  void _pick(MentionCandidate pick) {
    insertMention(widget.controller, pick);
    widget.onPicked?.call(pick);
    setState(() {
      _query = '';
      _results = const [];
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_query.length < widget.minChars) return const SizedBox.shrink();
    if (_loading && _results.isEmpty) return const SizedBox.shrink();
    if (_results.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(tr('No one found'),
            style: widget.style ?? TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );
    }
    final theme = Theme.of(context);
    return Container(
      key: const ValueKey('mention_suggestions'),
      constraints: const BoxConstraints(maxHeight: 240),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 12)],
      ),
      child: ListView.builder(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: _results.length,
        itemBuilder: (context, i) {
          final c = _results[i];
          return ListTile(
            key: ValueKey('mention_${c.username}'),
            dense: true,
            leading: _avatar(c),
            title: Row(children: [
              Flexible(
                child: Text(c.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              ),
              if (c.verified)
                const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: Icon(Icons.verified, size: 14, color: Color(0xFF1DA1F2)),
                ),
            ]),
            subtitle: Text('@${c.username}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: ui.TextDirection.ltr,
                style: const TextStyle(fontSize: 12)),
            onTap: () => _pick(c),
          );
        },
      ),
    );
  }

  Widget _avatar(MentionCandidate c) {
    final url = c.picture.trim().isEmpty ? '' : absoluteImageUrl(c.picture);
    final initials = c.label.isEmpty
        ? '?'
        : c.label.split(RegExp(r'\s+')).take(2).map((w) => w.characters.first).join();
    return CircleAvatar(
      radius: 16,
      backgroundColor: const Color(0xFF3B4A6B),
      backgroundImage: url.isEmpty ? null : NetworkImage(url),
      child: url.isEmpty
          ? Text(initials, style: const TextStyle(color: Colors.white, fontSize: 12))
          : null,
    );
  }
}

/// A text field with the suggestions stacked above it, ready to drop into any composer.
class MentionField extends StatelessWidget {
  const MentionField({
    super.key,
    required this.controller,
    required this.child,
    this.search,
    this.onPicked,
    this.minChars = 2,
    this.maxResults = 8,
  });

  final TextEditingController controller;
  final Widget child;
  final Future<List<MentionCandidate>> Function(String query)? search;
  final void Function(MentionCandidate pick)? onPicked;
  final int minChars;
  final int maxResults;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MentionSuggestions(
            controller: controller,
            search: search,
            onPicked: onPicked,
            minChars: minChars,
            maxResults: maxResults,
          ),
          child,
        ],
      );
}
