import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/functions.dart';
import '../../widgets/empty_state.dart';

/// The site's own movies page, from its own route: `movies/list?view=index|genre|search` with the
/// genre chips the answer carries (Arabised in the site's own table now), and `movies/movie` for one.
///
/// Test seam: replaces the listing call.
Future<Map<String, dynamic>> Function(Map<String, String> query) moviesRequest =
    (query) async => Map<String, dynamic>.from(
        await sendAPIRequest('movies/list', queryParameters: query));

String _s(dynamic v) => v == null ? '' : decodeHtmlEntities(v.toString());

class MovieRow {
  final String id;
  final String title;
  final String cover;
  final List<String> genres;
  final String year;

  const MovieRow({required this.id, this.title = '', this.cover = '', this.genres = const [], this.year = ''});

  static MovieRow? from(dynamic row) {
    if (row is! Map) return null;
    final id = _s(row['movie_id']).trim();
    if (id.isEmpty) return null;
    final genres = <String>[];
    final g = row['genres'];
    if (g is List) {
      for (final x in g) {
        if (x is Map) {
          final n = _s(x['name']).trim();
          if (n.isNotEmpty) genres.add(n);
        }
      }
    }
    return MovieRow(
      id: id,
      title: _s(row['title']).trim(),
      cover: _s(row['cover'] ?? row['poster']).trim(),
      genres: genres,
      year: _s(row['year'] ?? row['release_year']).trim(),
    );
  }
}

class MoviesScreen extends StatefulWidget {
  const MoviesScreen({super.key, this.openMovie, this.imageBuilder});

  final void Function(BuildContext, MovieRow)? openMovie;
  final Widget Function(String url)? imageBuilder;

  @override
  State<MoviesScreen> createState() => _MoviesScreenState();
}

class _MoviesScreenState extends State<MoviesScreen> {
  String _genre = '';
  List<(String, String)> _genres = const [];
  List<MovieRow> _items = const [];
  bool _loading = true;
  bool _error = false;
  bool _hasMore = false;
  int _page = 1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool append = false}) async {
    setState(() {
      if (!append) {
        _loading = true;
        _error = false;
        _page = 1;
      }
    });
    try {
      final r = await moviesRequest({
        'view': _genre.isEmpty ? 'index' : 'genre',
        if (_genre.isNotEmpty) 'genre_id': _genre,
        'page': append ? '${_page + 1}' : '1',
      });
      final body = r['body'] is Map ? r['body'] as Map : const {};
      final d = body['data'] is Map ? body['data'] as Map : const {};
      final rows = (d['movies'] as List?) ?? const [];
      final parsed = [for (final row in rows) MovieRow.from(row)].whereType<MovieRow>().toList();
      final genres = <(String, String)>[];
      final gl = d['genres'];
      if (gl is List) {
        for (final g in gl) {
          if (g is Map) {
            final id = _s(g['genre_id']).trim();
            final n = _s(g['name']).trim();
            if (id.isNotEmpty && n.isNotEmpty) genres.add((id, n));
          }
        }
      }
      final paging = d['paging'] is Map ? d['paging'] as Map : const {};
      if (!mounted) return;
      setState(() {
        _items = append ? [..._items, ...parsed] : parsed;
        if (genres.isNotEmpty) _genres = genres;
        _hasMore = paging['has_more'] == true;
        if (append) _page = _page + 1;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = true;
        });
      }
    }
  }

  void _open(MovieRow m) {
    final opener = widget.openMovie;
    if (opener != null) return opener(context, m);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => MovieScreen(movieId: m.id)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Movies'))),
      body: Column(children: [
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

  Widget _chip(String id, String label) => Padding(
        padding: const EdgeInsets.only(left: 6),
        child: ChoiceChip(
          key: Key('movies_genre_${id.isEmpty ? 'all' : id}'),
          label: Text(label),
          selected: _genre == id,
          onSelected: (_) {
            setState(() => _genre = id);
            _load();
          },
        ),
      );

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error) {
      return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('Could not load. Try again later.'), key: const Key('movies_error')),
        const SizedBox(height: 8),
        OutlinedButton(key: const Key('movies_retry'), onPressed: () => _load(), child: Text(tr('Retry'))),
      ]));
    }
    if (_items.isEmpty) {
      return EmptyState(
          key: const Key('movies_empty'),
          icon: Icons.movie_outlined,
          title: tr('There is nothing to show'));
    }
    return GridView.builder(
      key: const Key('movies_grid'),
      padding: const EdgeInsets.all(10),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 200, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.66),
      itemCount: _items.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == _items.length) {
          return Center(
              child: TextButton(
                  key: const Key('movies_more'),
                  onPressed: () => _load(append: true),
                  child: Text(tr('Show more'))));
        }
        final m = _items[i];
        return InkWell(
          key: Key('movie_${m.id}'),
          onTap: () => _open(m),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: m.cover.isEmpty
                    ? Container(color: Colors.black12, child: const Icon(Icons.movie_outlined))
                    : (widget.imageBuilder?.call(m.cover) ??
                        Image.network(m.cover, fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                                color: Colors.black12, child: const Icon(Icons.movie_outlined)))),
              ),
            ),
            const SizedBox(height: 6),
            Text(m.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            if (m.genres.isNotEmpty)
              Text(m.genres.join('، '), maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ]),
        );
      },
    );
  }
}

/// One movie, from `movies/movie?movie_id=`.
class MovieScreen extends StatefulWidget {
  const MovieScreen({super.key, required this.movieId});

  final String movieId;

  @override
  State<MovieScreen> createState() => _MovieScreenState();
}

class _MovieScreenState extends State<MovieScreen> {
  Map _movie = const {};
  bool _loading = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final r = await sendAPIRequest('movies/movie', queryParameters: {'movie_id': widget.movieId});
      final body = r['body'] is Map ? r['body'] as Map : const {};
      final d = body['data'] is Map ? body['data'] as Map : const {};
      final m = d['movie'] is Map ? d['movie'] as Map : const {};
      if (!mounted) return;
      setState(() {
        _movie = m;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_s(_movie['title']).isEmpty ? tr('Movies') : _s(_movie['title']))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error
              ? Center(child: Text(tr('Could not load. Try again later.')))
              : ListView(padding: const EdgeInsets.all(14), children: [
                  Text(_s(_movie['title']), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text(_s(_movie['description'] ?? _movie['text']), style: const TextStyle(height: 1.5)),
                ]),
    );
  }
}
