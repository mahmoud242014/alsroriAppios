import 'package:auto_route/auto_route.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../modals/report_modal.dart';
import '../../routes/router.gr.dart';
import '../../utilities/functions.dart';
import '../../widgets/post_engagement.dart';
import '../../widgets/post_card.dart' show PostCard;
import 'post_composer_screen.dart';
import 'group_pending_screen.dart';
import 'space_admin_screen.dart';
import '../../utilities/ar_count.dart';
import '../notifications/notifications_screen.dart';

/// key = "type|id" where type is page | group | event
/// Test seam: replaces the GET feed/space call (type, id) -> response map like sendAPIRequest returns.
@visibleForTesting
Future<Map<String, dynamic>> Function(String type, String id)? debugSpaceLoader;

/// Test seam: replaces the two group reads, groups/get and feed/posts with group_id.
Future<Map<String, dynamic>> Function(String path, Map<String, String> query)? debugGroupReader;

Future<Map<String, dynamic>> _groupRead(String path, Map<String, String> query) =>
    debugGroupReader != null ? debugGroupReader!(path, query) : sendAPIRequest(path, queryParameters: query);

/// Test seam: replaces the POST feed/connect call of Like / Join / Go (action, id). Never called by opening a screen.
@visibleForTesting
Future<Map<String, dynamic>> Function(String action, String id)? debugConnectSender;

/// Test seam: replaces the GET feed/space/info call (type, id) -> response map like sendAPIRequest returns.
@visibleForTesting
Future<Map<String, dynamic>> Function(String type, String id)? debugSpaceInfoLoader;

/* Composer visibility is the server's answer only: GET feed/space/info says can_post (a page admin,
   an approved group member or an event member, with the space's publish switch applied; an admin can
   always post). No answer, a 400 or a 404 (module off / space gone) means no entry, never a client-side
   membership guess. */
final _spaceInfoProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, key) async {
  final p = key.split('|');
  final r = debugSpaceInfoLoader != null
      ? await debugSpaceInfoLoader!(p[0], p[1])
      : await sendAPIRequest('feed/space/info', queryParameters: {'type': p[0], 'id': p[1]});
  if (r['statusCode'] != 200) return const {};
  final d = r['body'] is Map ? r['body']['data'] : null;
  return d is Map ? Map<String, dynamic>.from(d) : const {};
}, retry: (_, __) => null);

/// A page, group or event id the site accepts: a positive integer (the server rejects empty and non-numeric ids with 400).
bool isSpaceId(Object? id) => RegExp(r'^[1-9][0-9]*$').hasMatch((id ?? '').toString());

final _spaceProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, key) async {
  final p = key.split('|');
  if (debugSpaceLoader != null) {
    final r = await debugSpaceLoader!(p[0], p[1]);
    if (r['statusCode'] != 200) throw 'error';
    return Map<String, dynamic>.from(r['body']['data'] as Map);
  }
  /* A group is read from the site's groups routes: the header from groups/get, the wall from
     feed/posts with group_id, which is the same row shape the feed already parses. Pages and
     events keep feed/space, which is what the site serves them. */
  if (p[0] == 'group') {
    final g = await _groupRead('groups/get', {'group_id': p[1]});
    if (g['statusCode'] != 200) throw 'error';
    final gd = g['body']?['data'];
    final row = gd is Map && gd['group'] is Map
        ? Map<String, dynamic>.from(gd['group'] as Map)
        : (gd is Map ? Map<String, dynamic>.from(gd) : <String, dynamic>{});
    Map<String, dynamic> wall = const {};
    /* an id that is not a positive integer would be a 400 from feed/posts, so it is not asked for */
    final w = isSpaceId(p[1])
        ? await _groupRead('feed/posts', {'group_id': p[1], 'offset': '0'})
        : <String, dynamic>{'statusCode': 400};
    if (w['statusCode'] == 200 && w['body']?['data'] is Map) {
      wall = Map<String, dynamic>.from(w['body']['data'] as Map);
    }
    final joined = row['i_joined'] == true || row['i_joined'] == 1 || row['i_joined'] == '1';
    /* the screen reads the header out of an `info` block, so the group's own row is placed there
       under the names the header already uses */
    return {
      'group_id': p[1],
      'info': {
        'title': '${row['group_title'] ?? row['group_name'] ?? ''}',
        'name': '${row['group_name'] ?? ''}',
        'picture': '${row['group_picture'] ?? ''}',
        'privacy': '${row['group_privacy'] ?? 'open'}',
        'members': row['group_members'] ?? 0,
        'i_am_in': joined,
        'i_admin': row['i_admin'] ?? row['group_admin'] ?? false,
        'description': '',
      },
      'posts': wall['posts'] ?? const [],
      'has_more': wall['has_more'] == true,
      'is_admin': wall['is_admin'] == true,
      'pending': wall['pending'] ?? 0,
    };
  }
  final r = await sendAPIRequest('feed/space', queryParameters: {'type': p[0], 'id': p[1]});
  if (r['statusCode'] != 200) throw 'error';
  return Map<String, dynamic>.from(r['body']['data'] as Map);
}, retry: (_, __) => null /* a 404/400 is the site's answer (secret, disabled, bad id): show it, never re-ask on a timer */);

/// Page, group or event detail: header, join/like/go actions and its posts.
/// Reads GET feed/space (the site applies secret/closed/locked rules: 404 or locked=true).
/// The composer entry follows GET feed/space/info can_post only. Admin tools are not in the app yet.
class SpaceScreen extends ConsumerStatefulWidget {
  final String type;
  final String id;
  const SpaceScreen({super.key, required this.type, required this.id});

  @override
  ConsumerState<SpaceScreen> createState() => _SpaceScreenState();
}

class _SpaceScreenState extends ConsumerState<SpaceScreen> {
  String? _state; /* override after an action */
  bool _busy = false;
  /* which tab of a page is showing: the wall, its photos, or its reels */
  String _mediaTab = 'all';
  List<Map<String, dynamic>>? _media;

  Future<void> _loadMedia(String kind) async {
    setState(() {
      _mediaTab = kind;
      _media = null;
    });
    if (kind == 'all') return;
    try {
      final r = await sendAPIRequest('feed/space/media',
          queryParameters: {'type': widget.type, 'id': widget.id, 'kind': kind});
      final data = (r['body'] is Map) ? r['body']['data'] : null;
      final rows = (data is List)
          ? data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() => _media = rows);
    } catch (_) {
      if (!mounted) return;
      setState(() => _media = const []);
    }
  }

  String get _key => '${widget.type}|${widget.id}';

  Future<void> _act(String action, String next) async {
    if (_busy) return;
    setState(() => _busy = true);
    var ok = false;
    try {
      if (widget.type == 'group' && debugConnectSender == null) {
        final path = action == 'leave' ? 'groups/leave' : 'groups/join';
        ok = (await sendAPIRequest(path, method: 'POST', body: {'group_id': widget.id}))['statusCode'] == 200;
      } else {
        ok = (debugConnectSender != null
                ? await debugConnectSender!(action, widget.id)
                : await sendAPIRequest('feed/connect', method: 'POST', body: {'do': action, 'id': widget.id}))['statusCode'] ==
            200;
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _state = next;
    });
    if (!ok) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content: Text(tr('Could not complete the action')), action: SnackBarAction(label: tr('Retry'), onPressed: () => _act(action, next))));
    } else {
      ref.invalidate(_spaceProvider(_key));
    }
  }


  Future<void> _write(Map info) async {
    final r = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PostComposerScreen(spaceType: widget.type, spaceId: widget.id, spaceTitle: decodeHtml('${info['title']}')),
      ),
    );
    if (r != null) {
      ref.invalidate(_spaceProvider(_key));
      ref.invalidate(_spaceInfoProvider(_key));
    }
  }

  /// A conversation with this page: the one that already exists, or a new one that the first
  /// message opens. The site keeps a page's conversations under the page, so an existing one is
  /// looked for by the page's own id and name before a second thread is started.
  Future<void> _messagePage(Map info) async {
    final pageId = '${widget.id}'.trim();
    final title = decodeHtml('${info['title'] ?? ''}');
    String existing = '';
    try {
      final r = await sendAPIRequest('chat/conversations', queryParameters: {'offset': '0'});
      final data = (r['body'] is Map) ? r['body']['data'] : null;
      if (data is List) {
        for (final row in data) {
          if (row is! Map) continue;
          final pid = '${row['page_id'] ?? ''}'.trim();
          final pname = '${row['page_name'] ?? row['page_title'] ?? ''}'.trim();
          final hit = (pid.isNotEmpty && pid != '0' && pid == pageId) ||
              (pid.isEmpty && pname.isNotEmpty && pname == title);
          if (hit) {
            existing = '${row['conversation_id'] ?? ''}'.trim();
            if (existing.isNotEmpty) break;
          }
        }
      }
    } catch (_) {
      /* the list is a shortcut to the thread that already exists; when it cannot be read the chat
         still opens and the site decides whether it is new */
    }
    if (!mounted) return;
    if (existing.isNotEmpty) {
      context.router.push(ConversationRoute(conversationId: existing));
      return;
    }
    context.router.push(ConversationRoute(
      userId: pageId,
      user: {
        'user_id': pageId,
        'user_fullname': title,
        'user_name': title,
        'user_picture': '${info['picture'] ?? ''}',
        'user_is_online': '0',
        'user_last_seen': '',
      },
    ));
  }

  Widget _buttons(Map info) {
    final cur = _state ?? (info['i_am_in'] ?? 'off').toString();
    switch (widget.type) {
      case 'page':
        /* the page's wall offers the two things a page is for: liking it, and writing to it. The
           message opens the thread that exists, or starts the one the first word creates */
        return Wrap(spacing: 8, runSpacing: 8, children: [
          cur == 'on'
              ? OutlinedButton(onPressed: _busy ? null : () => _act('page-unlike', 'off'), child: Text(tr('Liked')))
              : FilledButton(onPressed: _busy ? null : () => _act('page-like', 'on'), child: Text(tr('Like'))),
          OutlinedButton.icon(
            key: Key('space_page_message_${widget.id}'),
            onPressed: _busy ? null : () => _messagePage(info),
            icon: const Icon(Icons.chat_bubble_outline, size: 17),
            label: Text(tr('Message')),
          ),
        ]);
      case 'group':
        if (cur == 'approved' || cur == 'on') {
          return OutlinedButton(onPressed: _busy ? null : () => _act('group-leave', 'off'), child: Text(tr('Joined')));
        }
        if (cur == 'pending') {
          return OutlinedButton(onPressed: _busy ? null : () => _act('group-leave', 'off'), child: Text(tr('Cancel request')));
        }
        return FilledButton(
            onPressed: _busy ? null : () => _act('group-join', info['privacy'] == 'public' ? 'approved' : 'pending'), child: Text(tr('Join')));
      default:
        return Wrap(spacing: 8, children: [
          cur == 'going'
              ? FilledButton(onPressed: _busy ? null : () => _act('event-ungo', 'off'), child: Text(tr('Going')))
              : OutlinedButton(onPressed: _busy ? null : () => _act('event-go', 'going'), child: Text(tr('Go'))),
          cur == 'interested'
              ? FilledButton(onPressed: _busy ? null : () => _act('event-uninterest', 'off'), child: Text(tr('Interested')))
              : OutlinedButton(onPressed: _busy ? null : () => _act('event-interest', 'interested'), child: Text(tr('Interest'))),
        ]);
    }
  }

  void _reportSpace(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (_, controller) =>
            ReportContentModal(id: '${widget.id}', handle: widget.type),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(_spaceProvider(_key));
    return Scaffold(
      appBar: AppBar(
        title: Text(async.hasValue ? decodeHtml('${(async.value!['info'] as Map)['title']}') : ''),
        actions: [
          if (async.hasValue &&
              widget.type == 'group' &&
              (async.value!['is_admin'] == true || isTrue((async.value!['info'] as Map)['i_admin'])) &&
              (int.tryParse('${async.value!['pending'] ?? 0}') ?? 0) >= 0)
            IconButton(
              key: const Key('space_pending_queue'),
              tooltip: tr('Waiting for approval'),
              icon: Badge(
                isLabelVisible: (int.tryParse('${async.value!['pending'] ?? 0}') ?? 0) > 0,
                label: Text('${async.value!['pending'] ?? 0}'),
                child: const Icon(Icons.pending_actions),
              ),
              onPressed: () async {
                final approved = await Navigator.of(context).push<bool>(MaterialPageRoute(
                    builder: (_) => GroupPendingScreen(groupId: widget.id)));
                /* an approved post leaves the queue and belongs on the wall: re-read it */
                if (approved == true) ref.invalidate(_spaceProvider(_key));
              },
            ),
          /* the page's own unread notifications, for an admin: the site counts them per page and
             every admin of that page sees the same number */
          if (async.hasValue &&
              widget.type == 'page' &&
              (int.tryParse('${(async.value!['info'] as Map)['unread_notifications'] ?? 0}') ?? 0) > 0)
            IconButton(
              key: const Key('space_page_unread'),
              tooltip: tr('Notifications'),
              icon: Badge(
                label: Text('${(async.value!['info'] as Map)['unread_notifications']}'),
                child: const Icon(Icons.notifications_none),
              ),
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const NotificationsScreen())),
            ),
          PopupMenuButton<String>(
            key: const Key('space_menu'),
            icon: const Icon(Icons.more_vert),
            onSelected: (v) {
              if (v == 'report') _reportSpace(context);
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'report', key: const Key('space_report'), child: Text(tr('Report'))),
            ],
          ),
          // only the server's can_manage answer opens the admin tools
          if (async.hasValue && isTrue(ref.watch(_spaceInfoProvider(_key)).value?['can_manage']))
            IconButton(
              key: const Key('space_manage'),
              tooltip: tr('Manage'),
              icon: const Icon(Icons.admin_panel_settings_outlined),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => SpaceAdminScreen(type: widget.type, id: widget.id, title: decodeHtml('${(async.value!['info'] as Map)['title']}')),
              )),
            ),
        ],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr('Could not load')),
            TextButton(onPressed: () => ref.invalidate(_spaceProvider(_key)), child: Text(tr('Retry'))),
          ]),
        ),
        data: (d) {
          final info = Map<String, dynamic>.from(d['info'] as Map);
          final posts = (d['posts'] as List?) ?? const [];
          final cover = (info['cover'] ?? '').toString();
          final pic = (info['picture'] ?? '').toString();
          /* each fact is its own text run (date, place, counts), so right-to-left text never reorders them into one string */
          String iso(String v) => '\u2066$v\u2069';
          final metaRuns = <String>[
            if (widget.type == 'event') ...[
              if ((info['start'] ?? '').toString().isNotEmpty) iso('${info['start']}'),
              if ((info['location'] ?? '').toString().isNotEmpty) '${info['location']}',
            ] else
              /* the site names the page's follower count `likes` on feed/space/info and `count` on
                 a group: the header read only `count`, so every page showed 0 beside the real
                 number the At a glance card was already drawing */
              arCount(
                int.tryParse('${info['count'] ?? info['likes'] ?? 0}') ?? 0,
                arabic: Localizations.localeOf(context).languageCode == 'ar',
                one: widget.type == 'page' ? tr('like one') : tr('member one'),
                two: widget.type == 'page' ? tr('like two') : tr('member two'),
                few: widget.type == 'page' ? tr('like few') : tr('member few'),
                many: widget.type == 'page' ? tr('like many') : tr('member many'),
                plural: widget.type == 'page' ? tr('likes') : tr('members'),
              ),
          ];
          final eventCounts = widget.type == 'event'
              ? '${iso('${info['count'] ?? 0}')} ${tr('going')}  ·  ${iso('${info['interested'] ?? 0}')} ${tr('interested')}'
              : '';
          return ListView(padding: const EdgeInsets.only(bottom: 96), children: [
            if (cover.isNotEmpty)
              AspectRatio(aspectRatio: 16 / 7, child: CachedNetworkImage(imageUrl: cover, fit: BoxFit.cover, errorWidget: (_, __, ___) => const SizedBox()))
            else
              Container(height: 90, color: Theme.of(context).colorScheme.surfaceContainerHighest),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  CircleAvatar(radius: 28, backgroundImage: pic.isEmpty ? null : CachedNetworkImageProvider(pic, maxWidth: 192)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(decodeHtml('${info['title']}'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
                ]),
                const SizedBox(height: 8),
                for (final r in metaRuns) Text(r, style: const TextStyle(color: Colors.grey)),
                if (eventCounts.isNotEmpty) Text(eventCounts, key: const Key('space_event_counts'), style: const TextStyle(color: Colors.grey)),
                /* Attendees, natively, whenever the answer carries them. Until the site sends an
                   attendees list for the space, the site's own page stays one tap away rather than
                   pretending to have a list it does not have. */
                if (widget.type == 'event') ...[
                  /* The payload always carries attendees as an array, so this is drawn natively
                     whether it has people in it or not: an event nobody has joined says so,
                     and no version of this row sends anyone to the site. */
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _AttendeesRow(
                      key: const Key('space_event_attendees_native'),
                      people: ((info['attendees'] as List?) ?? const [])
                          .whereType<Map>()
                          .map((e) => Map<String, dynamic>.from(e))
                          .toList(),
                    ),
                  ),
                ],
                if ((info['description'] ?? '').toString().isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 8), child: Text(decodeHtml('${info['description']}'))),
                /* At a glance: only the facts this answer actually carries. A field the server left
                   empty is not drawn, so the card never shows a blank row or an invented value. */
                if (widget.type == 'page')
                  _AtAGlance(
                    key: const Key('space_at_a_glance'),
                    rows: <(IconData, String)>[
                      if ('${info['category_name'] ?? ''}'.isNotEmpty) (Icons.flag_outlined, '${info['category_name']}'),
                      if ('${info['company'] ?? ''}'.isNotEmpty) (Icons.business_outlined, '${info['company']}'),
                      if ('${info['location'] ?? ''}'.isNotEmpty)
                        (Icons.place_outlined, [info['location'], info['country_name']].where((e) => '${e ?? ''}'.isNotEmpty).join(', ')),
                      if ('${info['website'] ?? ''}'.isNotEmpty) (Icons.link, '${info['website']}'),
                      if ('${info['phone'] ?? ''}'.isNotEmpty) (Icons.call_outlined, '${info['phone']}'),
                      if ('${info['language_name'] ?? ''}'.isNotEmpty) (Icons.translate, '${info['language_name']}'),
                    ],
                    likes: int.tryParse('${info['likes'] ?? info['count'] ?? 0}') ?? 0,
                  ),
                /* contract D: page events carry read-only ticketing facts; the app never sells tickets */
                if (widget.type == 'event' && isTrue(info['is_page_event'])) ...[
                  if ((info['prices'] ?? '').toString().isNotEmpty)
                    Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text("${tr('Tickets')}: ${info['prices']}", key: const Key('space_event_prices'))),
                  if ((info['tickets_link'] ?? '').toString().isNotEmpty)
                    Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(iso('${info['tickets_link']}'), key: const Key('space_event_tickets'), style: const TextStyle(color: Color(0xFF1877F2)))),
                ],
                const SizedBox(height: 12),
                _buttons(info),
                /* Admin quick access: the same door the app bar's manage icon opens, put where the
                   owner actually looks. Only the server's can_manage answer draws it. */
                if (widget.type == 'page' && isTrue(info['can_manage']))
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: InkWell(
                      key: const Key('space_admin_card'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => SpaceAdminScreen(
                            type: widget.type, id: widget.id, title: decodeHtml('${info['title']}')),
                      )),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(children: [
                          Icon(Icons.admin_panel_settings_outlined,
                              color: Theme.of(context).colorScheme.primary),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(tr('Admin quick access'),
                                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                              Text(tr('Manage this page'),
                                  style: Theme.of(context).textTheme.bodySmall),
                            ]),
                          ),
                          const Icon(Icons.chevron_right),
                        ]),
                      ),
                    ),
                  ),
                if (isTrue(ref.watch(_spaceInfoProvider(_key)).value?['can_post']))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: OutlinedButton.icon(
                      key: const Key('space_write'),
                      onPressed: () => _write(info),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: Text(tr('Write post')),
                    ),
                  ),
              ]),
            ),
            if (widget.type == 'page') ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(children: [
                  for (final tab in const [('all', 'All'), ('photos', 'Photos'), ('reels', 'Reels')])
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: ChoiceChip(
                        key: ValueKey('space_tab_${tab.$1}'),
                        label: Text(tr(tab.$2)),
                        selected: _mediaTab == tab.$1,
                        onSelected: (_) => _loadMedia(tab.$1),
                      ),
                    ),
                ]),
              ),
            ],
            if (widget.type == 'page' && _mediaTab != 'all')
              _media == null
                  ? const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
                  : _media!.isEmpty
                      ? Padding(padding: const EdgeInsets.all(32), child: Center(child: Text(tr('Nothing here yet'))))
                      : GridView.builder(
                          key: const Key('space_media_grid'),
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(2),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 2, crossAxisSpacing: 2),
                          itemCount: _media!.length,
                          itemBuilder: (context, i) {
                            final m = _media![i];
                            final thumb = '${m['source_thumb'] ?? m['source'] ?? ''}';
                            return thumb.isEmpty
                                ? const ColoredBox(color: Color(0xFF222222))
                                : CachedNetworkImage(imageUrl: thumb, fit: BoxFit.cover, errorWidget: (_, __, ___) => const ColoredBox(color: Color(0xFF222222)));
                          },
                        ),
            const Divider(height: 1),
            if (widget.type == 'page' && _mediaTab != 'all')
              const SizedBox.shrink()
            else if (isTrue(d['locked']))
              Padding(padding: const EdgeInsets.all(32), child: Center(child: Text(tr('Join to see the posts'))))
            else if (posts.isEmpty)
              Padding(padding: const EdgeInsets.all(32), child: Center(child: Text(tr('No posts yet'))))
            else
              for (final post in posts) PostCard(key: ValueKey('space-post-${post['post_id']}'), post: post),
          ]);
        },
      ),
    );
  }
}


/// Who is going, as faces and a count, with the full list one tap away.
///
/// This is the last piece of the event page that used to live only on the site. It renders
/// whenever the space answer carries an attendees list; with none, the caller keeps the site link.
class _AttendeesRow extends StatelessWidget {
  final List<Map<String, dynamic>> people;
  const _AttendeesRow({super.key, required this.people});

  @override
  Widget build(BuildContext context) {
    if (people.isEmpty) {
      return Row(key: const Key('space_event_attendees_empty'), children: [
        const Icon(Icons.groups_outlined, size: 18, color: Colors.grey),
        const SizedBox(width: 6),
        Text(tr('Nobody is going yet.'), style: const TextStyle(color: Colors.grey)),
      ]);
    }
    final shown = people.take(6).toList();
    return InkWell(
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useRootNavigator: true,
        builder: (c) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Text('${people.length} ${tr('going')}',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              ),
              for (final p in people)
                ListTile(
                  dense: true,
                  leading: CircleAvatar(
                    backgroundImage: ('${p['picture'] ?? p['user_picture'] ?? ''}').isEmpty
                        ? null
                        : CachedNetworkImageProvider('${p['picture'] ?? p['user_picture']}'),
                  ),
                  title: Text('${p['name'] ?? p['user_name'] ?? ''}'),
                ),
            ],
          ),
        ),
      ),
      child: Row(children: [
        for (final p in shown)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: CircleAvatar(
              radius: 14,
              backgroundImage: ('${p['picture'] ?? p['user_picture'] ?? ''}').isEmpty
                  ? null
                  : CachedNetworkImageProvider('${p['picture'] ?? p['user_picture']}'),
              child: ('${p['picture'] ?? p['user_picture'] ?? ''}').isEmpty ? const Icon(Icons.person, size: 14) : null,
            ),
          ),
        if (people.length > shown.length)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text('+${people.length - shown.length}', style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        const SizedBox(width: 8),
        Text(tr('Attendees'), style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12)),
      ]),
    );
  }
}


/// The page's own facts, in the shape the site's "At a glance" block uses: an icon, a value, and a
/// follower count that is only drawn when the server sent one.
class _AtAGlance extends StatelessWidget {
  const _AtAGlance({super.key, required this.rows, required this.likes});

  final List<(IconData, String)> rows;
  final int likes;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty && likes <= 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('At a glance'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Icon(row.$1, size: 18, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 10),
                Expanded(child: Text(row.$2, maxLines: 2, overflow: TextOverflow.ellipsis)),
              ]),
            ),
          if (likes > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Icon(Icons.favorite_border, size: 18, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(arCount(likes,
                      arabic: Localizations.localeOf(context).languageCode == 'ar',
                      one: tr('like one'),
                      two: tr('like two'),
                      few: tr('like few'),
                      many: tr('like many'),
                      plural: tr('likes'))),
                ),
              ]),
            ),
        ]),
      ),
    );
  }
}
