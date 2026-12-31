import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart' show sendAPIRequest;
import '../../widgets/purchases_soon.dart';
import '../../utilities/purchases_api.dart' show purchasesLive;
import '../../widgets/profile_plans_sheet.dart' show ProfilePlans, loadProfilePlans, showProfilePlansSheet;
import 'post_detail_screen.dart';

String _s(dynamic v) => v == null ? '' : v.toString();

/// Test seam: the memories read, so the grid can be rendered without a site.
Future<Map<String, dynamic>> Function(Map<String, String> query) memoriesRequest =
    (query) async => Map<String, dynamic>.from(
        await sendAPIRequest('profile/memories', queryParameters: query));

/// The member's media archive: their photos, videos and reels in one grid, newest first.
///
/// The route is the one the site built for its `/username/memories` page:
/// `GET profile/memories?user_id=|username=&offset=` answers
/// `{items: [{type, post_id, media_id, source, thumbnail, time, url}], has_more, next_offset}`.
/// `type` is `photo`, `video` or `reel` and decides the badge; a photo carries no thumbnail, so its
/// `source` is drawn instead; `next_offset` is what the next read asks for.
///
/// Nothing here decides who may see what: the route applies the site's own sources and visibility
/// rules, so the grid draws exactly what the profile page would.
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
  bool _loading = true;
  bool _failed = false;
  bool _busy = false;
  bool _gated = false;

  /// The plans the profile's owner sells, read only when the archive comes back gated.
  ProfilePlans? _plans;
  int _nextOffset = 0;
  bool _hasMore = false;

  String _word(String key, String fallback) {
    final v = _s(_words[key]).trim();
    return v.isEmpty ? fallback : v;
  }

  @override
  void initState() {
    super.initState();
    _load(first: true);
  }

  /// The plans, then the wallet PIN; a completed subscription re-reads the archive, which the site
  /// then answers with content instead of the gate.
  Future<void> _subscribe() async {
    final plans = _plans;
    if (!purchasesLive || plans == null || !plans.eligible) return;
    final ok = await showProfilePlansSheet(context, userId: widget.userId, plans: plans);
    if (!ok || !mounted) return;
    setState(() {
      _items.clear();
      _gated = false;
      _plans = null;
    });
    await _load(first: true);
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
        'offset': '${first ? 0 : _nextOffset}',
      };
      final res = await memoriesRequest(query);
      final body = res['body'] is Map ? res['body'] as Map : const {};
      final data = body['data'] is Map ? body['data'] as Map : const {};
      /* the route answers at data; a route that answers at the root is read the same way rather
         than shown as an empty archive */
      final payload = data.isNotEmpty ? data : body;
      if (!mounted) return;
      setState(() {
        if (first) {
          _items.clear();
          _nextOffset = 0;
        }
        _words = payload['words'] is Map ? Map<String, dynamic>.from(payload['words'] as Map) : const {};
        _gated = payload['needs_subscription'] == true;
        final rows = ((payload['items'] as List?) ?? const []).whereType<Map>().toList();
        _items.addAll(rows);
        _hasMore = payload['has_more'] == true;
        final next = payload['next_offset'];
        _nextOffset = next is num
            ? next.toInt()
            : int.tryParse('${next ?? ''}') ?? (_items.length + rows.length);
        if (!_hasMore) _nextOffset = _items.length;
        _loading = false;
      });
      if (purchasesLive && _gated && widget.userId.isNotEmpty) {
        final plans = await loadProfilePlans(widget.userId);
        if (mounted) setState(() => _plans = plans);
      }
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
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr('This section needs a subscription.'),
                key: const Key('memories_gated'), textAlign: TextAlign.center),
            if (purchasesLive && _plans?.eligible == true) ...[
              const SizedBox(height: 12),
              FilledButton(
                  key: const Key('memories_subscribe'),
                  onPressed: _subscribe,
                  child: Text(tr('Subscribe'))),
            ] else if (!purchasesLive) ...[
              const SizedBox(height: 12),
              PurchasesSoon(label: tr('Subscribe'), name: 'memories_subscribe'),
            ],
          ]),
        ),
      );
    }
    if (_items.isEmpty) {
      /* the site's own words for a member with no media, not an empty grid and not an error */
      return Center(
        child: Text(
          _word('no_data',
              context.locale.languageCode == 'ar' ? 'لا توجد ذكريات بعد' : 'No memories yet'),
          key: const Key('memories_empty'),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _load(first: true),
      child: NotificationListener<ScrollNotification>(
        /* the archive pages the way every other tab does: the next read starts before the end is
           reached, so the grid never shows a button where a phone expects a scroll to continue */
        onNotification: (n) {
          if (_hasMore && !_busy && n.metrics.extentAfter < 400) _load();
          return false;
        },
        child: CustomScrollView(slivers: [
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
        if (_busy)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: CircularProgressIndicator(key: Key('memories_more_loading'))),
            ),
          ),
      ]),
      ),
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
    final source = _s(item['source']);
    final thumb = _s(item['thumbnail']);
    /* a photo carries no thumbnail, so its own file is the picture; a video and a reel draw the
       still the route gives them and fall back to the source when it sends none */
    final image = thumb.isNotEmpty ? thumb : source;
    final id = _s(item['media_id']);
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
        if (type == 'video' || type == 'reel') ...[
          const Center(
            child: Icon(Icons.play_circle_fill, size: 30, color: Colors.white70),
          ),
          /* the badge says what the square is: a reel is a reel, a video is a video, a photo
             needs no word */
          Positioned(
            top: 4,
            left: 4,
            child: Container(
              key: Key('memory_badge_$id'),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: const Color(0xB3000000),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                type == 'reel' ? tr('Reel') : tr('Video'),
                style: const TextStyle(color: Colors.white, fontSize: 10),
              ),
            ),
          ),
        ],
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
