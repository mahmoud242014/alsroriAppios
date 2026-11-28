import 'package:cached_network_image/cached_network_image.dart';
import 'package:chewie/chewie.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../../utilities/functions.dart';
import '../../widgets/post_engagement.dart' show decodeHtml;

String _s(dynamic v) => v == null ? '' : decodeHtml(v.toString());

/// Read-only Movies and Games, from feed/movies and feed/games.
/// Paying for a paid movie is NOT in the app: a locked movie is shown as locked.
/// YouTube/Vimeo movies and games open outside the app (no embedded player yet).
class _Library extends StatefulWidget {
  final String route; /* feed/movies | feed/games */
  final String listKey; /* movies | games */
  final String idKey;
  final bool searchable;
  const _Library({required this.route, required this.listKey, required this.idKey, required this.searchable});
  @override
  State<_Library> createState() => _LibraryState();
}

class _LibraryState extends State<_Library> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  final _items = <Map>[];
  List<Map> _genres = [];
  String? _genre;
  String _q = '';
  bool _more = true, _busy = false, _err = false;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _next();
  }

  void _reset() {
    _items.clear();
    _page = 0;
    _more = true;
    _err = false;
    _next();
  }

  Future<void> _next() async {
    if (_busy || !_more) return;
    setState(() {
      _busy = true;
      _err = false;
    });
    try {
      final r = await sendAPIRequest('${widget.route}?offset=$_page${_genre != null ? '&genre_id=$_genre' : ''}${_q.isNotEmpty ? '&q=${Uri.encodeQueryComponent(_q)}' : ''}');
      if (r['statusCode'] != 200) throw 'x';
      final d = r['body']['data'];
      final seen = _items.map((e) => e[widget.idKey].toString()).toSet();
      for (final m in (d[widget.listKey] as List? ?? [])) {
        if (seen.add((m as Map)[widget.idKey].toString())) _items.add(m);
      }
      if (_page == 0 && _genre == null && _q.isEmpty) _genres = [for (final g in (d['genres'] as List? ?? [])) Map.from(g as Map)];
      _more = d['has_more'] == true;
      _page++;
    } catch (_) {
      _err = true;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isMovies = widget.listKey == 'movies';
    return Column(children: [
      if (widget.searchable)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: TextField(
            key: const ValueKey('lib-search'),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: tr('Search'), isDense: true, border: const OutlineInputBorder()),
            onSubmitted: (v) {
              _q = v.trim();
              _reset();
            },
          ),
        ),
      if (_genres.isNotEmpty)
        SizedBox(
          height: 48,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8), children: [
            for (final g in [
              {'genre_id': null, 'genre_name': tr('All')},
              ..._genres
            ])
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                child: ChoiceChip(
                  label: Text(_s(g['genre_name'])),
                  selected: _genre == g['genre_id']?.toString(),
                  onSelected: (_) {
                    _genre = g['genre_id']?.toString();
                    _reset();
                  },
                ),
              ),
          ]),
        ),
      Expanded(
        child: _items.isEmpty
            ? Center(
                child: _busy
                    ? const CircularProgressIndicator()
                    : _err
                        ? TextButton(onPressed: _next, child: Text(tr('Retry')))
                        : Text(tr('Nothing here yet')))
            : GridView.builder(
                padding: const EdgeInsets.all(12),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, childAspectRatio: isMovies ? 0.62 : 0.85, crossAxisSpacing: 10, mainAxisSpacing: 10),
                itemCount: _items.length + (_more || _err ? 1 : 0),
                itemBuilder: (c, i) {
                  if (i == _items.length) {
                    return Center(child: _busy ? const CircularProgressIndicator() : TextButton(onPressed: _next, child: Text(_err ? tr('Retry') : tr('Load more'))));
                  }
                  final m = _items[i];
                  final pic = _s(m[isMovies ? 'poster' : 'thumbnail']);
                  return InkWell(
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => isMovies ? MovieScreen(id: m['movie_id'].toString()) : GameScreen(id: m['game_id'].toString()))),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Stack(fit: StackFit.expand, children: [
                          ClipRRect(borderRadius: BorderRadius.circular(10), child: pic.isEmpty ? Container(color: Colors.black12) : CachedNetworkImage(imageUrl: pic, fit: BoxFit.cover)),
                          if (m['is_paid'] == true)
                            PositionedDirectional(
                                top: 6,
                                end: 6,
                                child: Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(10)), child: Text(tr('Paid'), style: const TextStyle(color: Colors.white, fontSize: 11)))),
                        ]),
                      ),
                      const SizedBox(height: 4),
                      Text(_s(m['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text([_s(m['release_year']), for (final g in (m['genres_list'] as List? ?? []).take(2)) _s((g as Map)['genre_name'])].where((e) => e.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                    ]),
                  );
                },
              ),
      ),
    ]);
  }
}

class MoviesTab extends StatelessWidget {
  const MoviesTab({super.key});
  @override
  Widget build(BuildContext context) => const _Library(route: 'feed/movies', listKey: 'movies', idKey: 'movie_id', searchable: true);
}

class GamesTab extends StatelessWidget {
  const GamesTab({super.key});
  @override
  Widget build(BuildContext context) => const _Library(route: 'feed/games', listKey: 'games', idKey: 'game_id', searchable: false);
}

Future<Map?> _detail(String route, String key, String id) async {
  final r = await sendAPIRequest('$route?$key=$id');
  return r['statusCode'] == 200 ? Map.from(r['body']['data']) : null;
}

class MovieScreen extends StatelessWidget {
  final String id;
  const MovieScreen({super.key, required this.id});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: FutureBuilder<Map?>(
        future: _detail('feed/movies', 'movie_id', id),
        builder: (c, s) {
          if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final m = s.data;
          if (m == null) return Center(child: Text(tr('Something went wrong!')));
          final type = _s(m['source_type']);
          final src = _s(m['source']);
          Widget player;
          if (m['can_watch'] != true) {
            player = _Box(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.lock_outline, size: 36, color: Colors.white),
              const SizedBox(height: 8),
              Text(tr('This movie is paid. Buying it is not available in the app yet.'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
            ]));
          } else if (type == 'uploaded' || type == 'link') {
            player = _NetworkPlayer(url: src);
          } else {
            player = _Box(child: FilledButton.icon(onPressed: () => launchUrl(Uri.parse(src), mode: LaunchMode.externalApplication), icon: const Icon(Icons.play_arrow), label: Text(tr('Watch'))));
          }
          return ListView(children: [
            player,
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_s(m['title']), style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text([
                  _s(m['release_year']),
                  for (final g in (m['genres_list'] as List? ?? [])) _s((g as Map)['genre_name']),
                  if (_s(m['duration']).isNotEmpty) '${_s(m['duration'])} ${tr('minutes')}',
                ].where((e) => e.isNotEmpty).join(' · '), style: const TextStyle(color: Colors.grey)),
                const SizedBox(height: 12),
                Text(_s(m['description_plain'])),
                if (_s(m['stars']).isNotEmpty) ...[const SizedBox(height: 12), Text('${tr('Stars')}: ${_s(m['stars'])}')],
                const SizedBox(height: 8),
                Text('${tr('Views')}: ${_s(m['views'])}', style: const TextStyle(color: Colors.grey)),
              ]),
            ),
          ]);
        },
      ),
    );
  }
}

class _Box extends StatelessWidget {
  final Widget child;
  const _Box({required this.child});
  @override
  Widget build(BuildContext context) => AspectRatio(aspectRatio: 16 / 9, child: Container(color: Colors.black, alignment: Alignment.center, padding: const EdgeInsets.all(16), child: child));
}

class _NetworkPlayer extends StatefulWidget {
  final String url;
  const _NetworkPlayer({required this.url});
  @override
  State<_NetworkPlayer> createState() => _NetworkPlayerState();
}

class _NetworkPlayerState extends State<_NetworkPlayer> {
  VideoPlayerController? _vc;
  ChewieController? _cc;
  bool _err = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final vc = VideoPlayerController.networkUrl(Uri.parse(widget.url));
      await vc.initialize();
      _vc = vc;
      _cc = ChewieController(videoPlayerController: vc, autoPlay: false, aspectRatio: vc.value.aspectRatio);
    } catch (_) {
      _err = true;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _cc?.dispose();
    _vc?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_err) {
      return _Box(child: FilledButton.icon(onPressed: () => launchUrl(Uri.parse(widget.url), mode: LaunchMode.externalApplication), icon: const Icon(Icons.open_in_new), label: Text(tr('Watch'))));
    }
    if (_cc == null) return const _Box(child: CircularProgressIndicator());
    return AspectRatio(aspectRatio: _vc!.value.aspectRatio, child: Chewie(controller: _cc!));
  }
}

class GameScreen extends StatelessWidget {
  final String id;
  const GameScreen({super.key, required this.id});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: FutureBuilder<Map?>(
        future: _detail('feed/games', 'game_id', id),
        builder: (c, s) {
          if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final g = s.data;
          if (g == null) return Center(child: Text(tr('Something went wrong!')));
          final pic = _s(g['thumbnail']);
          return ListView(padding: const EdgeInsets.all(16), children: [
            if (pic.isNotEmpty) ClipRRect(borderRadius: BorderRadius.circular(12), child: CachedNetworkImage(imageUrl: pic, height: 200, fit: BoxFit.cover)),
            const SizedBox(height: 12),
            Text(_s(g['title']), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text([for (final x in (g['genres_list'] as List? ?? [])) _s((x as Map)['genre_name'])].join(' · '), style: const TextStyle(color: Colors.grey)),
            const SizedBox(height: 12),
            Text(_s(g['description_plain'])),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const ValueKey('play-game'),
              onPressed: () => launchUrl(Uri.parse(_s(g['source'])), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.sports_esports),
              label: Text(tr('Play')),
            ),
          ]);
        },
      ),
    );
  }
}
