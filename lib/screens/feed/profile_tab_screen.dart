import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/user_provider.dart';
import '../../utilities/functions.dart';
import '../../widgets/purchases_soon.dart';
import '../../utilities/purchases_api.dart' show purchasesLive;
import '../../widgets/profile_plans_sheet.dart' show ProfilePlans, loadProfilePlans, showProfilePlansSheet;
import '../../widgets/family_badge.dart';
import '../../widgets/post_card.dart' show PostCard;
import '../../widgets/photo_gallery.dart';
import '../../widgets/gallery_post_footer.dart';
import 'post_detail_screen.dart';
import 'profile_screen.dart';
import 'space_screen.dart';
import '../../widgets/empty_state.dart';

/// GET feed/profile/tab. Replaceable in tests.
Future<Map<String, dynamic>> Function(Map<String, String> query) profileTabFetcher =
    (q) => sendAPIRequest('feed/profile/tab', queryParameters: q);

/// GET feed/photo/resolve {id}: the photo's owning post, its photos and the index.
/// Replaceable in tests.
Future<Map<String, dynamic>> Function(Map<String, String> query) profilePhotoResolve =
    (q) => sendAPIRequest('feed/photo/resolve', queryParameters: q);

/// POST feed/album/edit {album_id, title}. Replaceable in tests.
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) albumEditor =
    (body) => sendAPIRequest('feed/album/edit', method: 'POST', body: body);

/// POST feed/album/delete {album_id}. Replaceable in tests.
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) albumDeleter =
    (body) => sendAPIRequest('feed/album/delete', method: 'POST', body: body);

String _s(dynamic v) => v == null ? '' : v.toString();

/// The views the site's profile offers that the server's read-only tab route serves.
const profileTabViews = ['photos', 'albums', 'videos', 'reels', 'blogs', 'products', 'followers', 'followings', 'subscribers', 'subscriptions', 'pages', 'groups', 'events'];

String profileTabTitle(String view) {
  switch (view) {
    case 'photos':
      return tr('Photos');
    case 'albums':
      return tr('Albums');
    case 'videos':
      return tr('Videos');
    case 'reels':
      return tr('Reels');
    case 'blogs':
      return tr('Blogs');
    case 'products':
      return tr('Products');
    case 'subscribers':
      return tr('Subscribers');
    case 'subscriptions':
      return tr('Subscriptions');
    case 'followers':
      return tr('Followers');
    case 'followings':
      return tr('Followings');
    case 'pages':
      return tr('Pages');
    case 'groups':
      return tr('Groups');
    default:
      return tr('Events');
  }
}

/// One profile tab as a paged, read only list. The server applies the site's own privacy rules,
/// so an empty list can mean the owner hides it.
class ProfileTabScreen extends StatefulWidget {
  final String username;
  final String view;
  final String? albumId;
  final String? title;

  /// The profile owner's id, needed to read the plans they sell. Empty means the caller did not
  /// know it, and then the subscribe button is not offered.
  final String userId;

  const ProfileTabScreen({super.key, required this.username, required this.view, this.albumId, this.title, this.userId = ''});

  @override
  State<ProfileTabScreen> createState() => _ProfileTabScreenState();
}

class _ProfileTabScreenState extends State<ProfileTabScreen> {
  final List<Map> _rows = [];
  int _page = 0;
  bool _loading = true, _more = false, _failed = false, _off = false, _subscribers = false;

  /// The plans this creator sells, read only when the tab comes back gated.
  ProfilePlans? _plans;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final r = await profileTabFetcher({'username': widget.username, 'view': widget.view, 'offset': '$_page', if (widget.albumId != null) 'id': widget.albumId!});
      final body = r['body'];
      if (r['statusCode'] == 200 && body is Map) {
        _rows.addAll([for (final e in (body['data'] is List ? body['data'] as List : const []) ) if (e is Map) e]);
        _more = body['has_more'] == true;
        _subscribers = body['needs_subscription'] == true;
      } else if (r['statusCode'] == 404) {
        _off = true;
      } else {
        _failed = true;
      }
    } catch (_) {
      _failed = true;
    }
    if (mounted) setState(() => _loading = false);
    if (purchasesLive && _subscribers && widget.userId.isNotEmpty) {
      final plans = await loadProfilePlans(widget.userId);
      if (mounted) setState(() => _plans = plans);
    }
  }

  /// The plans, then the wallet PIN. A completed subscription re-reads the tab, because the site
  /// is the one that now answers with the content instead of the gate.
  Future<void> _subscribe() async {
    final plans = _plans;
    if (!purchasesLive || plans == null || !plans.eligible) return;
    final ok = await showProfilePlansSheet(context, userId: widget.userId, plans: plans);
    if (!ok || !mounted) return;
    setState(() {
      _rows.clear();
      _page = 0;
      _subscribers = false;
      _plans = null;
    });
    await _load();
  }

  void _next() {
    _page += 1;
    _load();
  }

  String? _renamedTitle;

  void _albumSnack(String m) {
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  /* The tab rows carry no manage flags: the site answers edit/delete with its own 403/404/400
     (a system album's 400 says it can't be deleted). A missing or odd answer is unknown: the
     change may be stored, so re-read before retrying; nothing is auto-resent. */
  Future<void> _renameAlbum() async {
    final cur = _renamedTitle ?? widget.title ?? '';
    final ctl = TextEditingController(text: cur);
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: TextField(key: const Key('album_rename_field'), controller: ctl, maxLength: 255, decoration: InputDecoration(labelText: tr('Album name'))),
        actions: [
          TextButton(key: const Key('album_rename_cancel'), onPressed: () => Navigator.of(ctx).pop(), child: Text(tr('Cancel'))),
          TextButton(key: const Key('album_rename_ok'), onPressed: () => Navigator.of(ctx).pop(ctl.text.trim()), child: Text(tr('Save'))),
        ],
      ),
    );
    if (title == null || title.isEmpty || title == cur || !mounted) return;
    Map<String, dynamic> r;
    try {
      r = await albumEditor({'album_id': widget.albumId!, 'title': title});
    } catch (_) {
      r = {'statusCode': 0};
    }
    if (!mounted) return;
    final code = r['statusCode'];
    final b = r['body'];
    if (code == 200 && b is Map && b['status'] == 'success') {
      setState(() => _renamedTitle = title);
    } else if (code is int && const [400, 401, 403, 404].contains(code) && b is Map && b['status'] == 'error') {
      _albumSnack((b['message'] ?? tr('Could not complete the action')).toString());
    } else {
      _albumSnack(tr('Not confirmed as saved. Check the album before trying again.'));
    }
  }

  Future<void> _deleteAlbum() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(tr('Delete this album?')),
        actions: [
          TextButton(key: const Key('album_delete_cancel'), onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Cancel'))),
          TextButton(key: const Key('album_delete_confirm'), onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Delete'))),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    Map<String, dynamic> r;
    try {
      r = await albumDeleter({'album_id': widget.albumId!});
    } catch (_) {
      r = {'statusCode': 0};
    }
    if (!mounted) return;
    final code = r['statusCode'];
    final b = r['body'];
    if (code == 200 && b is Map && b['status'] == 'success') {
      Navigator.of(context).pop(true);
    } else if (code is int && const [400, 401, 403, 404].contains(code) && b is Map && b['status'] == 'error') {
      _albumSnack((b['message'] ?? tr('Could not complete the action')).toString());
    } else {
      _albumSnack(tr('Not confirmed as deleted. Check your albums before trying again.'));
    }
  }

  /// Opens the native full-screen viewer over the whole Photos tab, on the tile
  /// that was tapped. The bar under the photo comes from the post the site
  /// resolves the photo to; when that fails the viewer still opens, without it.
  Future<void> _openPhotoAt(int index) async {
    final urls = [
      for (final r in _rows)
        if (_s(r['source']).isNotEmpty) _s(r['source'])
    ];
    if (urls.isEmpty || index < 0 || index >= urls.length) return;
    Map? post;
    final id = _s(_rows[index]['photo_id']);
    if (id.isNotEmpty) {
      try {
        final r = await profilePhotoResolve({'id': id});
        final d = r['statusCode'] == 200 && r['body']?['data'] is Map
            ? r['body']!['data'] as Map
            : null;
        final p = d?['post'];
        if (p is Map) post = p;
      } catch (_) {}
    }
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PhotoGalleryScreen(
              urls: urls,
              initialIndex: index,
              footerBuilder:
                  post == null ? null : (ctx) => GalleryPostFooter(post: post!),
            )));
  }


  Widget _thumb(String url, {double size = 48, bool round = true}) => ClipRRect(
        borderRadius: BorderRadius.circular(round ? size / 2 : 8),
        child: SizedBox(
          width: size,
          height: size,
          child: url.isEmpty
              ? const ColoredBox(color: Color(0x22888888))
              : CachedNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => siteImageFallback()),
        ),
      );

  void _space(String type, dynamic id) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => SpaceScreen(type: type, id: _s(id))));

  Widget _row(Map r) {
    switch (widget.view) {
      case 'subscriptions':
        final t = _s(r['node_type']);
        if (t == 'page') {
          return ListTile(
            key: Key('ptab_subscription_page_${_s(r['page_id'])}'),
            leading: _thumb(_s(r['page_picture'])),
            title: Text(_s(r['page_title'])),
            onTap: () => _space('page', r['page_id']),
          );
        }
        if (t == 'group') {
          return ListTile(
            key: Key('ptab_subscription_group_${_s(r['group_id'])}'),
            leading: _thumb(_s(r['group_picture'])),
            title: Text(_s(r['group_title'])),
            onTap: () => _space('group', r['group_id']),
          );
        }
        continue person;
      person:
      case 'followers':
      case 'followings':
      case 'subscribers':
        final name = '${_s(r['user_firstname'])} ${_s(r['user_lastname'])}'.trim();
        return ListTile(
          key: Key('ptab_user_${_s(r['user_id'])}'),
          leading: _thumb(_s(r['user_picture'])),
          title: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: Text(name, overflow: TextOverflow.ellipsis)),
            if (isTrue(r['user_verified']) || familyFlagOf(r)) ...[
              const SizedBox(width: 4),
              VerifiedMarks(verified: isTrue(r['user_verified']), family: familyFlagOf(r), size: 15),
            ],
          ]),
          subtitle: Align(alignment: AlignmentDirectional.centerStart, child: Text('@${_s(r['user_name'])}', textDirection: ui.TextDirection.ltr)),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfileScreen(username: _s(r['user_name'])))),
        );
      case 'pages':
        return ListTile(
          key: Key('ptab_page_${_s(r['page_id'])}'),
          leading: _thumb(_s(r['page_picture'])),
          title: Text(_s(r['page_title'])),
          subtitle: Text('${tr('Likes')}: ${_s(r['page_likes'])}'),
          onTap: () => _space('page', r['page_id']),
        );
      case 'groups':
        return ListTile(
          key: Key('ptab_group_${_s(r['group_id'])}'),
          leading: _thumb(_s(r['group_picture'])),
          title: Text(_s(r['group_title'])),
          subtitle: Text('${tr('Members')}: ${_s(r['group_members'])}'),
          onTap: () => _space('group', r['group_id']),
        );
      default:
        return ListTile(
          key: Key('ptab_event_${_s(r['event_id'])}'),
          leading: _thumb(_s(r['event_cover']), round: false),
          title: Text(_s(r['event_title'])),
          subtitle: Text(_s(r['event_start_date']), textDirection: ui.TextDirection.ltr),
          onTap: () => _space('event', r['event_id']),
        );
    }
  }

  Widget _grid() {
    final albums = widget.view == 'albums';
    final media = widget.view == 'videos' || widget.view == 'reels';
    return GridView.count(
      crossAxisCount: 3,
      mainAxisSpacing: 4,
      crossAxisSpacing: 4,
      padding: const EdgeInsets.all(4),
      children: [
        for (var i = 0; i < _rows.length; i++)
          Builder(builder: (context) {
            final r = _rows[i];
            return GestureDetector(
            behavior: HitTestBehavior.opaque,
            key: Key(media ? 'ptab_${widget.view}_${_s(r['post_id'])}' : albums ? 'ptab_album_${_s(r['album_id'])}' : 'ptab_photo_${_s(r['photo_id'])}'),
            onTap: media
                ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PostDetailScreen(postId: _s(r['post_id']))))
                : albums
                ? () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ProfileTabScreen(username: widget.username, view: 'album', albumId: _s(r['album_id']), title: _s(r['title'])))).then((back) {
                      /* a deleted album pops with true: drop the stale rows and re-read the list */
                      if (back == true) {
                        _rows.clear();
                        _page = 0;
                        _load();
                      }
                    })
                : () => _openPhotoAt(i),
            child: Stack(fit: StackFit.expand, children: [
              (media ? _s(r['thumbnail']) : _s(albums ? r['cover'] : r['source'])).isEmpty
                  ? const ColoredBox(color: Color(0x22888888))
                  : CachedNetworkImage(errorWidget: (_, __, ___) => siteImageFallback(), imageUrl: media ? _s(r['thumbnail']) : _s(albums ? r['cover'] : r['source']), fit: BoxFit.cover),
              if (media) const Center(child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 36)),
              if (albums)
                PositionedDirectional(
                  start: 0,
                  end: 0,
                  bottom: 0,
                  child: Container(
                    color: Colors.black54,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    child: Text(_s(r['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12)),
                  ),
                ),
            ]),
            );
          }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_loading && _rows.isEmpty) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_failed && _rows.isEmpty) {
      body = Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('Could not load. Try again later.'), key: const Key('ptab_error')),
          TextButton(key: const Key('ptab_retry'), onPressed: _load, child: Text(tr('Retry'))),
        ]),
      );
    } else if (_off) {
      body = Center(child: Text(tr('Nothing to show here.'), key: const Key('ptab_off')));
    } else if (_subscribers) {
      body = Center(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(tr('This content is for subscribers only.'),
                    key: const Key('ptab_sub'), textAlign: TextAlign.center),
                if (purchasesLive && _plans?.eligible == true) ...[
                  const SizedBox(height: 12),
                  FilledButton(
                      key: const Key('ptab_subscribe'),
                      onPressed: _subscribe,
                      child: Text(tr('Subscribe'))),
                ] else if (!purchasesLive) ...[
                  const SizedBox(height: 12),
                  PurchasesSoon(label: tr('Subscribe'), name: 'ptab_subscribe'),
                ],
              ])));
    } else if (_rows.isEmpty) {
      body = EmptyState(
          key: const Key('ptab_empty'),
          icon: Icons.grid_view_outlined,
          title: tr('Nothing to show here.'));
    } else {
      final grid = widget.view == 'photos' || widget.view == 'albums' || widget.view == 'album' || widget.view == 'videos' || widget.view == 'reels';
      final more = _more
          ? Center(child: TextButton(key: const Key('ptab_more'), onPressed: _loading ? null : _next, child: Text(tr('Load more'))))
          : const SizedBox.shrink();
      final posts = widget.view == 'blogs' || widget.view == 'products';
      body = posts
          ? ListView(children: [for (final r in _rows) PostCard(key: ValueKey('ptab-post-${_s(r['post_id'])}'), post: Map<String, dynamic>.from(r)), more])
          : grid
          ? Column(children: [Expanded(child: _grid()), more])
          : ListView(children: [for (final r in _rows) _row(r), more]);
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(_renamedTitle ?? widget.title ?? profileTabTitle(widget.view)),
        actions: [
          if (widget.view == 'album' && widget.albumId != null)
            Consumer(builder: (context, ref, _) {
              final own = (ref.watch(userProvider)['user_name'] ?? '').toString() == widget.username;
              if (!own) return const SizedBox.shrink();
              return PopupMenuButton<String>(
                key: const Key('album_manage'),
                onSelected: (v) => v == 'rename' ? _renameAlbum() : _deleteAlbum(),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'rename', key: const Key('album_rename'), child: Text(tr('Rename album'))),
                  PopupMenuItem(value: 'delete', key: const Key('album_delete'), child: Text(tr('Delete album'))),
                ],
              );
            }),
        ],
      ),
      body: body,
    );
  }
}
