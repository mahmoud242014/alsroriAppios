import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../utilities/functions.dart' show sendAPIRequest;
import 'post_detail_screen.dart';

String _s(dynamic v) => v == null ? '' : v.toString();

/// Test seam: the memories read, so the grid can be rendered without a site.
Future<Map<String, dynamic>> Function(Map<String, String> query) memoriesRequest =
    (query) async => Map<String, dynamic>.from(
        await sendAPIRequest('profile/memories', queryParameters: query));

/// The member's media archive: their photos, videos and reels in one grid, newest first.
///
/// `GET profile/memories?user_id=|username=&page=` answers one row shape for all three types —
/// `{type, id, post_id, media, thumbnail, time, url}` — with the page's own `words`, its paging
/// and `needs_subscription`. A photo carries no thumbnail on the site, so its `media` is drawn; a
/// video and a reel carry a thumbnail and open in the post, which is where they play.
///
/// Nothing here decides who may see what: the route already applies the site's own sources and
/// visibility rules, and a paid-plan gate arrives as `needs_subscription` rather than as a guess.
class ProfileMemoriesScreen extends StatefulWidget {
  /// One of the two identifies the member; the site accepts either.
  final String userId;
  final String username;

  /// Tests draw their own opener; the app opens the post the item belongs to.
  final void Function(String postId)? onOpenPost;

  /// Tests draw their own picture; the app loads the site's.
  final Widget Function(String url)? imageBuilder;

  const ProfileMemoriesScreen({
    super.key,
    this.userId = '',
    this.username = '',
    this.onOpenPost,
    this.imageBuilder,
  });

  @override
  State<ProfileMemoriesScreen> createState() => _ProfileMemoriesScreenState();
}

class _ProfileMemoriesScreenState extends State<ProfileMemoriesScreen> {
  final _items = <Map>[];
  Map<String, dynamic> _words = const {};
  Map<String, dynamic> _paging = const {};
  bool _loading = true;
  bool _failed = false;
  bool _busy = false;
  bool _gated = false;

  String _word(String key, String fallback) {
    final v = _s(_words[key]).trim();
    return v.isEmpty ? fallback : v;
  }

  @override
  void initState() {
    super.initState();
    _load(first: true);
  }

  Future<void> _load({bool first = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      if (first) {
        _loading = true;
        _failed = false;
      }
    });
    try {
      final query = <String, String>{
        if (widget.userId.isNotEmpty) 'user_id': widget.userId,
        if (widget.username.isNotEmpty) 'username': widget.username,
        'page': first ? '1' : '${((_paging['page'] as num?)?.toInt() ?? 1) + 1}',
      };
      final res = await memoriesRequest(query);
      final body = res['body'] is Map ? res['body'] as Map : const {};
      final data = body['data'] is Map ? body['data'] as Map : const {};
      if (!mounted) return;
      setState(() {
        if (first) _items.clear();
        _words = data['words'] is Map ? Map<String, dynamic>.from(data['words'] as Map) : const {};
        _paging = data['paging'] is Map ? Map<String, dynamic>.from(data['paging'] as Map) : const {};
        _gated = data['needs_subscription'] == true;
        _items.addAll(((data['items'] as List?) ?? const []).whereType<Map>());
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          if (first) _failed = true;
        });
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  void _open(Map item) {
    final postId = _s(item['post_id']);
    if (postId.isEmpty) return;
    if (widget.onOpenPost != null) return widget.onOpenPost!(postId);
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => PostDetailScreen(postId: postId)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_word('title', tr('Memories')))),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator(key: Key('memories_loading')));
    if (_failed) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('Could not load')),
          TextButton(
              key: const Key('memories_retry'),
              onPressed: () => _load(first: true),
              child: Text(tr('Retry'))),
        ]),
      );
    }
    /* the site's own gate: a plan is needed, so the archive is not drawn as an empty one */
    if (_gated) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(tr('This section needs a subscription.'),
              key: const Key('memories_gated'), textAlign: TextAlign.center),
        ),
      );
    }
    if (_items.isEmpty) {
      return Center(child: Text(_word('no_data', tr('There is nothing to show')), key: const Key('memories_empty')));
    }
    final total = int.tryParse(_s(_paging['total']));
    return RefreshIndicator(
      onRefresh: () => _load(first: true),
      child: CustomScrollView(slivers: [
        SliverToBoxAdapter(child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            '${NumberFormat.decimalPattern(context.locale.languageCode).format(total != null && total >= _items.length ? total : _items.length)} ${_word('title', tr('Memories'))}',
            key: const Key('memories_count'),
            style: Theme.of(context).textTheme.labelLarge,
          ),
        )),
        SliverPadding(
          padding: const EdgeInsets.all(2),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3, mainAxisSpacing: 2, crossAxisSpacing: 2),
            delegate: SliverChildBuilderDelegate(
              (context, i) {
                final item = _items[i];
                return _MemoryTile(
                  item: item,
                  imageBuilder: widget.imageBuilder,
                  onTap: () => _open(item),
                );
              },
              childCount: _items.length,
            ),
          ),
        ),
        if (_paging['has_more'] == true)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Center(
                child: TextButton(
                  key: const Key('memories_more'),
                  onPressed: _busy ? null : () => _load(),
                  child: Text(_busy
                      ? tr('Loading')
                      : _word('see_more', tr('See more'))),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// One square of the archive: the picture, and a play mark when it is a video or a reel.
class _MemoryTile extends StatelessWidget {
  final Map item;
  final VoidCallback onTap;
  final Widget Function(String url)? imageBuilder;
  const _MemoryTile({required this.item, required this.onTap, this.imageBuilder});

  @override
  Widget build(BuildContext context) {
    final type = _s(item['type']);
    final media = _s(item['media']);
    final thumb = _s(item['thumbnail']);
    /* a photo has no thumbnail on the site, so its own file is the picture; a video and a reel
       draw the still the site gives them, and the play mark says what happens on tap */
    final image = thumb.isNotEmpty ? thumb : (type == 'photo' ? media : '');
    final id = _s(item['id']);
    final caption = _s(item['caption']).trim();
    final date = DateTime.tryParse(_s(item['time']));
    final label = caption.isNotEmpty
        ? caption
        : date == null ? '' : DateFormat.yMMMd(context.locale.languageCode).format(date);
    final placeholder = ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Icon(type == 'photo' ? Icons.image_outlined : Icons.movie_outlined));
    return InkWell(
      key: Key('memory_${type}_$id'),
      onTap: _s(item['post_id']).isEmpty ? null : onTap,
      child: Stack(fit: StackFit.expand, children: [
        if (image.isNotEmpty)
          (imageBuilder != null
              ? imageBuilder!(image)
              : Image.network(image, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => placeholder))
        else
          placeholder,
        if (type == 'video' || type == 'reel')
          const Center(
            child: Icon(Icons.play_circle_fill, size: 34, color: Colors.white70),
          ),
        if (label.isNotEmpty)
          Positioned(left: 0, right: 0, bottom: 0, child: ColoredBox(
            color: const Color(0xB3000000),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(label, key: Key('memory_label_$id'), maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 12)),
            ),
          )),
      ]),
    );
  }
}
