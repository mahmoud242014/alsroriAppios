import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../utilities/functions.dart';
import '../../widgets/empty_state.dart';

/// The site's games section, carried over: GET feed/games is the site's own listing, and the two
/// tabs are its own switch — «اكتشف» (the catalogue) and «العابك» (played=1, the games this account
/// has opened). The genre row is the server's list, never a client-side copy, and a game opens the
/// site's own page for it in the app, because that page is what carries the game itself (the site
/// runs it in an iframe from its provider).
///
/// Test seam: replaces the GET feed/games call.
Future<Map<String, dynamic>> Function(Map<String, String> query) gamesRequest =
    (query) async => Map<String, dynamic>.from(
        await sendAPIRequest('feed/games', queryParameters: query));

String _s(dynamic v) => v == null ? '' : decodeHtmlEntities(v.toString());

class GameItem {
  final String id;
  final String title;
  final String image;
  final String slug;
  final List<String> genres;

  const GameItem({
    required this.id,
    required this.title,
    required this.image,
    required this.slug,
    required this.genres,
  });

  static GameItem? from(dynamic row) {
    if (row is! Map) return null;
    final id = _s(row['game_id']).trim();
    if (id.isEmpty) return null;
    final genres = <String>[];
    final list = row['genres_list'];
    if (list is List) {
      for (final g in list) {
        if (g is Map) {
          final n = _s(g['genre_name']).trim();
          if (n.isNotEmpty) genres.add(n);
        }
      }
    }
    return GameItem(
      id: id,
      title: _s(row['title']).trim(),
      image: _s(row['thumbnail_thumb']).trim().isEmpty
          ? _s(row['thumbnail']).trim()
          : _s(row['thumbnail_thumb']).trim(),
      slug: _s(row['title']).trim().replaceAll(RegExp(r'\s+'), '_'),
      genres: genres,
    );
  }
}

class GamesScreen extends StatefulWidget {
  const GamesScreen({super.key, this.openGame, this.imageBuilder});

  /// Test seam: opens a game. The default pushes the in-app view of the site's own game page.
  final void Function(BuildContext, GameItem)? openGame;

  /// Test seam: draws a game's picture, the way the post card takes a photo builder so a frame
  /// test renders the real artwork offline instead of an empty placeholder.
  final Widget Function(String url)? imageBuilder;

  @override
  State<GamesScreen> createState() => _GamesScreenState();
}

class _GamesScreenState extends State<GamesScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this)..addListener(_onTab);

  String _genre = '';
  List<GameItem> _items = const [];
  List<(String, String)> _genres = const [];
  bool _loading = true;
  bool _failed = false;
  bool _hasMore = false;
  bool _more = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _onTab() {
    if (_tabs.indexIsChanging) return;
    _load();
  }

  Future<void> _load({bool append = false}) async {
    setState(() {
      if (append) {
        _more = true;
      } else {
        _loading = true;
        _failed = false;
      }
    });
    try {
      final query = <String, String>{
        if (_genre.isNotEmpty) 'genre_id': _genre,
        if (_tabs.index == 1) 'played': '1',
        'offset': append ? '${_items.length}' : '0',
      };
      final r = await gamesRequest(query);
      final data = r['body'] is Map ? (r['body'] as Map)['data'] : null;
      final d = data is Map ? data : const {};
      final rows = (d['games'] as List?) ?? const [];
      final parsed = [for (final row in rows) GameItem.from(row)].whereType<GameItem>().toList();
      final genres = <(String, String)>[];
      final gl = d['genres'];
      if (gl is List) {
        for (final g in gl) {
          if (g is Map) {
            final id = _s(g['genre_id']).trim();
            final name = _s(g['genre_name']).trim();
            if (id.isNotEmpty && name.isNotEmpty) genres.add((id, name));
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _items = append ? [..._items, ...parsed] : parsed;
        if (genres.isNotEmpty) _genres = genres;
        _hasMore = d['has_more'] == true || d['has_more'] == 1 || d['has_more'] == '1';
        _loading = false;
        _more = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _more = false;
        if (!append) _failed = true;
      });
    }
  }

  void _open(GameItem g) {
    final opener = widget.openGame;
    if (opener != null) return opener(context, g);
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => GamePlayScreen(game: g)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Games')),
        bottom: TabBar(controller: _tabs, tabs: [
          Tab(key: const Key('games_tab_discover'), text: tr('Discover')),
          Tab(key: const Key('games_tab_mine'), text: tr('Your games')),
        ]),
      ),
      body: Column(children: [
        /* the site prints its own line here; it is English on the site today and Arabic here, and
           the site side is reported rather than copied */
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(tr('Discover new games'),
                key: const Key('games_subtitle'),
                style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
        ),
        if (_genres.isNotEmpty)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                _chip('', tr('All')),
                for (final g in _genres) _chip(g.$1, g.$2),
              ],
            ),
          ),
        Expanded(child: _body()),
      ]),
    );
  }

  Widget _chip(String id, String label) {
    final on = _genre == id;
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: ChoiceChip(
        key: Key('games_genre_${id.isEmpty ? 'all' : id}'),
        label: Text(label),
        selected: on,
        onSelected: (_) {
          setState(() => _genre = id);
          _load();
        },
      ),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_failed) {
      return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('Could not load. Try again later.'), key: const Key('games_error'), textAlign: TextAlign.center),
        const SizedBox(height: 8),
        OutlinedButton(key: const Key('games_retry'), onPressed: () => _load(), child: Text(tr('Retry'))),
      ]));
    }
    if (_items.isEmpty) {
      return EmptyState(
          key: const Key('games_empty'),
          icon: Icons.videogame_asset_outlined,
          title: tr('There is nothing to show'));
    }
    return GridView.builder(
      key: const Key('games_grid'),
      padding: const EdgeInsets.all(10),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 220, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.86),
      itemCount: _items.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == _items.length) {
          if (_more) return const Center(child: CircularProgressIndicator());
          return Center(
              child: TextButton(
                  key: const Key('games_more'),
                  onPressed: () => _load(append: true),
                  child: Text(tr('Show more'))));
        }
        final g = _items[i];
        return InkWell(
          key: Key('game_${g.id}'),
          onTap: () => _open(g),
          borderRadius: BorderRadius.circular(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: g.image.isEmpty
                    ? Container(color: Colors.black12, child: const Icon(Icons.videogame_asset_outlined))
                    : (widget.imageBuilder?.call(g.image) ??
                        Image.network(g.image, fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                                color: Colors.black12,
                                child: const Icon(Icons.videogame_asset_outlined)))),
              ),
            ),
            const SizedBox(height: 6),
            Text(g.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            /* the site's own word on the card: تشغيل */
            Text(tr('Play'), style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ]),
        );
      },
    );
  }
}

/// The game itself, as the site runs it: the site's own page for this game inside the app.
class GamePlayScreen extends StatefulWidget {
  const GamePlayScreen({super.key, required this.game});

  final GameItem game;

  /// The site's page for a game: /games/<id>/<name>. It is the page that carries the game's frame.
  static String urlFor(GameItem g) =>
      'https://alsrori.com/games/${g.id}/${Uri.encodeComponent(g.title.replaceAll(' ', '-'))}';

  @override
  State<GamePlayScreen> createState() => _GamePlayScreenState();
}

class _GamePlayScreenState extends State<GamePlayScreen> {
  late final WebViewController _web = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..loadRequest(Uri.parse(GamePlayScreen.urlFor(widget.game)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.game.title.isEmpty ? tr('Games') : widget.game.title)),
      body: WebViewWidget(controller: _web),
    );
  }
}
