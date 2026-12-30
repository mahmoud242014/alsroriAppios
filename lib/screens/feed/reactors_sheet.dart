import 'dart:ui' as ui;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import '../../widgets/reaction_strip.dart';
import 'feed_screen.dart' show reactionVisuals;

/// Test hook: replaces the network call (endpoint, query) -> {statusCode, body}.
Future<Map<String, dynamic>> Function(String endpoint, Map<String, dynamic> query)? debugReactorsApi;

Future<Map<String, dynamic>> _api(String e, Map<String, dynamic> q) =>
    debugReactorsApi != null ? debugReactorsApi!(e, q) : sendAPIRequest(e, queryParameters: q);

/// Test hook: local image for an avatar url (the real sheet uses the network image).
ImageProvider Function(String url)? debugReactorAvatar;

const _order = ['like', 'love', 'haha', 'yay', 'wow', 'sad', 'angry'];

/// Per-type counts present on a post (the same fields the count row reads).
Map<String, int> reactionCounts(Map post) {
  final out = <String, int>{};
  final map = post['reactions'];
  for (final t in _order) {
    final v = (map is Map ? map[t] : null) ?? post['reaction_${t}_count'];
    final n = int.tryParse('${v ?? 0}') ?? 0;
    if (n > 0) out[t] = n;
  }
  return out;
}

/// Who reacted to a post: type filter tabs and each person's own reaction badge.
/// Reads GET feed/post/reactors (read-only; the server re-checks that the viewer can see the post).
Future<void> showReactorsSheet(BuildContext context, Map post) {
  return showModalBottomSheet<void>(
    context: context,
    /* the root navigator, so the sheet is above the floating dock: on a tab's own navigator the
       dock was drawn over it */
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => ReactorsSheet(postId: '${post['post_id']}', counts: reactionCounts(post)),
  );
}

class _Tab {
  final List<Map> rows = [];
  bool loading = false, error = false, more = true, started = false;
  int offset = 0;
  int gen = 0;
}

class ReactorsSheet extends StatefulWidget {
  final String postId;
  final Map<String, int> counts;
  const ReactorsSheet({super.key, required this.postId, this.counts = const {}});
  @override
  State<ReactorsSheet> createState() => _ReactorsSheetState();
}

class _ReactorsSheetState extends State<ReactorsSheet> {
  final _tabs = <String, _Tab>{};
  String _sel = 'all';

  List<String> get _types => ['all', for (final t in _order) if (widget.counts.containsKey(t)) t];

  @override
  void initState() {
    super.initState();
    _load('all');
  }

  Future<void> _load(String type, {bool retry = false}) async {
    final tab = _tabs.putIfAbsent(type, _Tab.new);
    if (tab.loading || (!tab.more && !retry)) return;
    tab.loading = true;
    tab.started = true;
    tab.error = false;
    final gen = ++tab.gen;
    if (mounted) setState(() {});
    try {
      final r = await _api('feed/post/reactors', {'id': widget.postId, 'type': type, 'offset': '${tab.offset}'});
      if (gen != tab.gen) return;
      if (r['statusCode'] != 200) throw Exception('status');
      final data = List<dynamic>.from(r['body']?['data'] ?? []);
      tab.rows.addAll(data.whereType<Map>().map((e) => Map.from(e)));
      /* The site pages this list ten at a time and offset is the page index it multiplies by ten,
         so the next request asks for the next page, never for the number of rows already held.
         has_more is honoured when the server sends it, and when it does not a full page means
         there may be more: the old code stopped at the first page whenever has_more was absent,
         which left everyone past the tenth reaction invisible while the count still included them. */
      final hasMore = r['body']?['has_more'];
      /* A page that brings nobody new is the end of the list, whatever the flags say: without
         that guard a server that keeps answering the same page is asked for ever. */
      tab.more = data.isNotEmpty && (hasMore == null ? data.length >= 10 : hasMore == true);
      tab.offset += 1;
    } catch (_) {
      if (gen == tab.gen) tab.error = true;
    }
    if (gen == tab.gen) tab.loading = false;
    if (mounted) setState(() {});
  }

  void _select(String t) {
    setState(() => _sel = t);
    final tab = _tabs[t];
    if (tab == null || !tab.started) _load(t);
  }

  /// One tab, in one shape: the same height and padding whether it says "All" or carries a face,
  /// so the row reads as a row instead of three things floating apart.
  Widget _tabButton(String t) {
    final on = t == _sel;
    final n = t == 'all' ? widget.counts.values.fold<int>(0, (a, b) => a + b) : widget.counts[t] ?? 0;
    const primary = Color(0xFF2D88FF);
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: InkWell(
        key: Key('reactors_tab_$t'),
        borderRadius: BorderRadius.circular(20),
        onTap: () => _select(t),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: on ? primary.withValues(alpha: 0.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: on ? primary : Theme.of(context).colorScheme.outlineVariant, width: 1),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (t == 'all')
              Text(tr('All'),
                  style: TextStyle(
                      color: on ? primary : Theme.of(context).colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                      fontSize: 14))
            else ...[
              reactionFace(t, 22, fallback: Icon(reactionVisuals(t).$1, size: 20, color: reactionVisuals(t).$3)),
              if (n > 0) ...[
                const SizedBox(width: 6),
                Directionality(
                    textDirection: ui.TextDirection.ltr,
                    child: Text('$n',
                        style: TextStyle(
                            color: on ? primary : Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 13,
                            fontWeight: FontWeight.w600))),
              ],
            ],
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tab = _tabs[_sel];
    final rows = tab?.rows ?? const <Map>[];
    /* the sheet is as tall as what it holds, and only grows to 70% of the screen when there are
       enough people to need it: four names used to take half the screen of dead space */
    final maxH = MediaQuery.of(context).size.height * 0.7;
    return Container(
        key: const Key('reactors_sheet'),
        constraints: BoxConstraints(maxHeight: maxH),
        /* the sheet sits on the app's own surface: it follows the theme like every other sheet,
           instead of keeping the dark card it was drawn with on a light screen */
        decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18))),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 10),
          Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [for (final t in _types) _tabButton(t)]),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: Theme.of(context).dividerColor),
          Flexible(
            child: Builder(builder: (_) {
              if (rows.isEmpty && (tab == null || tab.loading)) {
                return const Center(child: CircularProgressIndicator());
              }
              if (rows.isEmpty && tab!.error) {
                return Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(tr('Could not load'),
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  TextButton(key: const Key('reactors_retry'), onPressed: () => _load(_sel, retry: true), child: Text(tr('Retry'))),
                ]));
              }
              if (rows.isEmpty) {
                return Center(
                    child: Text(tr('No reactions yet'),
                        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)));
              }
              return NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n.metrics.pixels > n.metrics.maxScrollExtent - 300) _load(_sel);
                  return false;
                },
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: rows.length + ((tab?.loading ?? false) || (tab?.error ?? false) ? 1 : 0),
                  itemBuilder: (_, i) {
                    if (i >= rows.length) {
                      return tab!.error
                          ? TextButton(onPressed: () => _load(_sel, retry: true), child: Text(tr('Retry')))
                          : const Padding(
                              padding: EdgeInsets.all(16),
                              child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))));
                    }
                    final u = rows[i];
                    final name = (u['user_fullname'] ?? '').toString().isNotEmpty
                        ? u['user_fullname'].toString()
                        : '${u['user_firstname'] ?? ''} ${u['user_lastname'] ?? ''}'.trim();
                    final r = (u['reaction'] ?? 'like').toString();
                    return ListTile(
                      key: Key('reactor_${u['user_id']}'),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      visualDensity: VisualDensity.standard,
                      leading: SizedBox(
                        width: 48,
                        height: 48,
                        child: Stack(clipBehavior: Clip.none, children: [
                          CircleAvatar(
                              radius: 22,
                              backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                              backgroundImage: (u['user_picture'] ?? '').toString().isEmpty
                                  ? null
                                  : (debugReactorAvatar?.call(u['user_picture'].toString()) ?? CachedNetworkImageProvider(u['user_picture'].toString(),
                                      maxWidth: 192))),
                          PositionedDirectional(
                              end: 0,
                              bottom: 0,
                              child: Container(
                                  key: Key('reactor_badge_${u['user_id']}_$r'),
                                  width: 22,
                                  height: 22,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                        color: Theme.of(context).colorScheme.surface, width: 2),
                                  ),
                                  /* the skin belongs to the member who reacted, so this list is
                                     where the rule is most literally true: a verified member's
                                     like is the glossy sphere, an ordinary member's is the old
                                     one, in the same list */
                                  child: reactionFace(r, 16,
                                      verified: isTrue(u['user_verified']),
                                      fallback: Icon(reactionVisuals(r).$1, size: 16, color: reactionVisuals(r).$3)))),
                        ]),
                      ),
                      title: Text(name.isEmpty ? cleanServerText('${u['user_name'] ?? ''}') : cleanServerText(name),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface, fontSize: 14)),
                    );
                  },
                ),
              );
            }),
          ),
        ]),
    );
  }
}
