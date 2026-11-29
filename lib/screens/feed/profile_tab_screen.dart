import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import 'feed_screen.dart' show PostCard;
import 'post_detail_screen.dart';
import 'profile_screen.dart';
import 'space_screen.dart';

/// GET feed/profile/tab. Replaceable in tests.
Future<Map<String, dynamic>> Function(Map<String, String> query) profileTabFetcher =
    (q) => sendAPIRequest('feed/profile/tab', queryParameters: q);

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
  const ProfileTabScreen({super.key, required this.username, required this.view, this.albumId, this.title});

  @override
  State<ProfileTabScreen> createState() => _ProfileTabScreenState();
}

class _ProfileTabScreenState extends State<ProfileTabScreen> {
  final List<Map> _rows = [];
  int _page = 0;
  bool _loading = true, _more = false, _failed = false, _off = false, _subscribers = false;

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
  }

  void _next() {
    _page += 1;
    _load();
  }

  void _openPhoto(String url) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        child: Stack(children: [
          Positioned.fill(child: InteractiveViewer(child: CachedNetworkImage(imageUrl: url, fit: BoxFit.contain))),
          PositionedDirectional(
            top: 8,
            end: 8,
            child: IconButton(tooltip: tr('Close'), icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
          ),
        ]),
      ),
    );
  }

  Widget _thumb(String url, {double size = 48, bool round = true}) => ClipRRect(
        borderRadius: BorderRadius.circular(round ? size / 2 : 8),
        child: SizedBox(
          width: size,
          height: size,
          child: url.isEmpty ? const ColoredBox(color: Color(0x22888888)) : CachedNetworkImage(imageUrl: url, fit: BoxFit.cover),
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
          title: Text(name),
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
        for (final r in _rows)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            key: Key(media ? 'ptab_${widget.view}_${_s(r['post_id'])}' : albums ? 'ptab_album_${_s(r['album_id'])}' : 'ptab_photo_${_s(r['photo_id'])}'),
            onTap: media
                ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PostDetailScreen(postId: _s(r['post_id']))))
                : albums
                ? () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ProfileTabScreen(username: widget.username, view: 'album', albumId: _s(r['album_id']), title: _s(r['title']))))
                : () => _openPhoto(_s(r['source'])),
            child: Stack(fit: StackFit.expand, children: [
              (media ? _s(r['thumbnail']) : _s(albums ? r['cover'] : r['source'])).isEmpty
                  ? const ColoredBox(color: Color(0x22888888))
                  : CachedNetworkImage(imageUrl: media ? _s(r['thumbnail']) : _s(albums ? r['cover'] : r['source']), fit: BoxFit.cover),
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
          ),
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
      body = Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(tr('This content is for subscribers only.'), key: const Key('ptab_sub'), textAlign: TextAlign.center)));
    } else if (_rows.isEmpty) {
      body = Center(child: Text(tr('Nothing to show here.'), key: const Key('ptab_empty')));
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
    return Scaffold(appBar: AppBar(title: Text(widget.title ?? profileTabTitle(widget.view))), body: body);
  }
}
