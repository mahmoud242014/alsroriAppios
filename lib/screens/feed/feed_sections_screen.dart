import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import '../../widgets/post_card.dart' show PostCard;

/// The site's own Popular, Discover, Saved, Scheduled and Memories pages, read through
/// GET feed/posts?section=. Read only: nothing here writes.
const kFeedSections = <String>['popular', 'discover', 'saved', 'scheduled', 'memories'];

String feedSectionTitle(String s) => tr(const {
      'popular': 'Popular posts',
      'discover': 'Discover posts',
      'saved': 'Saved posts',
      'scheduled': 'Scheduled posts',
      'memories': 'Memories',
    }[s]!);

/// Test seam: the request. Returns the decoded API response like sendAPIRequest.
Future<Map<String, dynamic>> Function(String endpoint, Map<String, dynamic> query) debugSectionRequest =
    (endpoint, query) => sendAPIRequest(endpoint, queryParameters: query);

/// Sections the server says are on: exactly 1 (or true) counts, anything else, a failed read or a
/// missing block means the section is not offered. Order is fixed.
Future<List<String>> loadAvailableSections() async {
  try {
    final r = await debugSectionRequest('feed/modules', const {});
    if (r['statusCode'] != 200) return const [];
    final b = r['body'];
    final d = b is Map ? b['data'] : null;
    final s = d is Map ? d['sections'] : null;
    if (s is! Map) return const [];
    return [for (final k in kFeedSections) if (s[k] == 1 || s[k] == true) k];
  } catch (_) {
    return const [];
  }
}

class FeedSectionScreen extends StatefulWidget {
  final String section;

  const FeedSectionScreen({super.key, required this.section});

  @override
  State<FeedSectionScreen> createState() => _FeedSectionScreenState();
}

class _FeedSectionScreenState extends State<FeedSectionScreen> {
  final List<dynamic> _posts = [];
  final Set<String> _ids = {};
  int _page = 0;
  bool _more = false;
  bool _busy = false;
  /* 'all' or 'reel': only the scheduled section offers the filter */
  String _type = 'all';
  bool _loaded = false;
  /* null = fine; otherwise the server's message (404 section off, 400, other) or a generic one */
  String? _error;
  /* the failed request was a next page: keep what is loaded */
  bool _tailError = false;

  @override
  void initState() {
    super.initState();
    _fetch(reset: true);
  }

  void _pickType(String t) {
    if (t == _type) return;
    setState(() {
      _type = t;
      _posts.clear();
      _ids.clear();
      _page = 0;
      _more = false;
      _loaded = false;
    });
    _fetch(reset: true);
  }

  Future<void> _fetch({bool reset = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _tailError = false;
    });
    final page = reset ? 0 : _page + 1;
    try {
      final r = await debugSectionRequest('feed/posts', {
        'section': widget.section,
        'offset': '$page',
        /* the scheduled page is the one section the site filters: type=all|reel */
        if (widget.section == 'scheduled') 'type': _type,
      });
      final b = r['body'];
      final ok = r['statusCode'] == 200 && b is Map && b['status'] == 'success' && b['data'] is List;
      if (!mounted) return;
      if (!ok) {
        final m = b is Map && b['message'] is String && (r['statusCode'] == 404 || r['statusCode'] == 400 || r['statusCode'] == 403)
            ? b['message'] as String
            : tr('Could not load. Try again later.');
        setState(() {
          _busy = false;
          _loaded = true;
          _error = m;
          _tailError = !reset;
        });
        return;
      }
      setState(() {
        if (reset) {
          _posts.clear();
          _ids.clear();
        }
        for (final p in b['data'] as List) {
          final id = p is Map ? (p['post_id'] ?? '').toString() : '';
          if (id.isEmpty || !_ids.add(id)) continue;
          _posts.add(p);
        }
        _page = page;
        _more = b['has_more'] == true && (b['data'] as List).isNotEmpty;
        _busy = false;
        _loaded = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _loaded = true;
        _error = tr('Could not load. Try again later.');
        _tailError = !reset;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (!_loaded) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null && !_tailError) {
      body = Center(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_error!, key: const Key('section_error'), textAlign: TextAlign.center),
                const SizedBox(height: 12),
                OutlinedButton(key: const Key('section_retry'), onPressed: () => _fetch(reset: true), child: Text(tr('Retry'))),
              ])));
    } else if (_posts.isEmpty) {
      body = Center(child: Text(tr('Nothing to show here.'), key: const Key('section_empty')));
    } else {
      body = RefreshIndicator(
        onRefresh: () => _fetch(reset: true),
        child: ListView(children: [
          for (final p in _posts) PostCard(key: ValueKey('section-${widget.section}-${p['post_id']}'), post: p),
          if (_tailError)
            TextButton(key: const Key('section_tail_retry'), onPressed: _fetch, child: Text(tr('Retry'))),
          if (_more && !_tailError)
            TextButton(key: const Key('section_more'), onPressed: _busy ? null : _fetch, child: Text(tr('Load more'))),
        ]),
      );
    }
    final filter = widget.section != 'scheduled'
        ? null
        : Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(children: [
              ChoiceChip(
                key: const ValueKey('section_filter_all'),
                label: Text(tr('All')),
                selected: _type == 'all',
                onSelected: (_) => _pickType('all'),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                key: const ValueKey('section_filter_reel'),
                label: Text(tr('Reels')),
                selected: _type == 'reel',
                onSelected: (_) => _pickType('reel'),
              ),
            ]),
          );
    return Scaffold(
      appBar: AppBar(title: Text(feedSectionTitle(widget.section))),
      body: filter == null ? body : Column(children: [filter, Expanded(child: body)]),
    );
  }
}
