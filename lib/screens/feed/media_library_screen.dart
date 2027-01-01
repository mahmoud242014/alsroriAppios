import 'package:cached_network_image/cached_network_image.dart';
import 'package:chewie/chewie.dart';
import 'package:easy_localization/easy_localization.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:video_player/video_player.dart';

import '../../utilities/functions.dart';
import '../../widgets/purchases_soon.dart';
import '../../utilities/purchases_api.dart'
    show moviePurchaseBody, moviePurchaseRequest, purchasesLive;
import '../../widgets/purchase_sheet.dart'
    show PurchaseAsk, purchaseRefusalText, runWalletPurchase;
import '../../utilities/post_pattern.dart' show postPatternImageUrl;
import '../../widgets/post_engagement.dart' show decodeHtml;
import '../../widgets/empty_state.dart';

String _s(dynamic v) => v == null ? '' : decodeHtml(v.toString());

/// Read-only Movies, from feed/movies.
/// Paying for a paid movie is NOT in the app: a locked movie is shown as locked.
/// YouTube/Vimeo movies open outside the app (no embedded player yet).
class _Library extends StatefulWidget {
  final String route;
  final String listKey;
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
                        : EmptyState(
                            key: const Key('media_empty'),
                            icon: Icons.photo_library_outlined,
                            title: tr('Nothing here yet')))
            : GridView.builder(
                padding: const EdgeInsets.all(12),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, childAspectRatio: 0.62, crossAxisSpacing: 10, mainAxisSpacing: 10),
                itemCount: _items.length + (_more || _err ? 1 : 0),
                itemBuilder: (c, i) {
                  if (i == _items.length) {
                    return Center(child: _busy ? const CircularProgressIndicator() : TextButton(onPressed: _next, child: Text(_err ? tr('Retry') : tr('Load more'))));
                  }
                  final m = _items[i];
                  final pic = _s(m['poster']);
                  return InkWell(
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => MovieScreen(id: m['movie_id'].toString()))),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Stack(fit: StackFit.expand, children: [
                          ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: pic.isEmpty
                                  ? Container(color: Colors.black12)
                                  : CachedNetworkImage(
                                      imageUrl: pic,
                                      fit: BoxFit.cover,
                                      errorWidget: (_, __, ___) => siteImageFallback())),
                          if (m['is_paid'] == true)
                            PositionedDirectional(
                                top: 6,
                                end: 6,
                                child: Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(10)), child: Text(tr('Paid'), style: const TextStyle(color: Colors.white, fontSize: 11)))),
                        ]),
                      ),
                      const SizedBox(height: 4),
                      Text(_s(m['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text([_s(m['release_year']), for (final g in (m['genres_list'] as List? ?? []).take(2)) _s((g as Map)['genre_name'])].where((e) => e.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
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

Future<Map?> _detail(String route, String key, String id) async {
  final r = await sendAPIRequest('$route?$key=$id');
  return r['statusCode'] == 200 ? Map.from(r['body']['data']) : null;
}

class MovieScreen extends StatelessWidget {
  final String id;
  const MovieScreen({super.key, required this.id});
  /// POST movies/purchase {movie_id, wallet_pin, event_id}. The site charges the wallet and
  /// unlocks the movie; the screen is opened again so the detail says can_watch.
  Future<void> _buy(BuildContext context, Map m) async {
    final id = _s(m['movie_id'] ?? this.id);
    if (id.isEmpty) return;
    final result = await runWalletPurchase(
      context,
      ask: PurchaseAsk(
        itemName: _s(m['title']),
        itemLabel: 'Movie',
        priceFormatted: _s(m['price_formatted'] ?? m['price']),
        balanceFormatted: _s(m['balance_formatted']),
      ),
      send: (pin, eventId) => moviePurchaseRequest(moviePurchaseBody(movieId: id, pin: pin, eventId: eventId)),
    );
    if (!context.mounted) return;
    if (result.ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Bought. It is yours now.'))));
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => MovieScreen(id: id)));
      return;
    }
    if (!result.cancelled) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(purchaseRefusalText(result.outcome))));
    }
  }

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
              /* the buy button exists only when the site's purchase route is live: a locked movie
                 never offers a payment the app cannot take */
              Text(tr('This movie is paid.'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
              const SizedBox(height: 10),
              if (!purchasesLive)
                PurchasesSoon(label: tr('Buy with the wallet'), name: 'movie_buy')
              else ...[
                Text(tr('This movie is paid.'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                const SizedBox(height: 10),
                FilledButton(
                    key: const ValueKey('movie_buy'),
                    onPressed: () => _buy(context, m),
                    child: Text(tr('Buy with the wallet'))),
              ],
            ]));
          } else if (type == 'uploaded' || type == 'link') {
            /* uploaded carries a path on the site, link carries a whole URL: both are one video
               file, and both play in the app's own player. */
            player = _NetworkPlayer(url: type == 'uploaded' ? _uploadUrl(src) : src);
          } else if (type == 'youtube' || type == 'vimeo') {
            /* the provider's own player, in its own frame, locked to the provider's hosts */
            player = ProviderVideoPlayer(provider: type, videoId: src);
          } else {
            /* the site stores an embed it could not identify; nothing here can play it */
            player = HostedVideoNotice(provider: '', videoId: src);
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
                ].where((e) => e.isNotEmpty).join(' · '), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(height: 12),
                Text(_s(m['description_plain'])),
                if (_s(m['stars']).isNotEmpty) ...[const SizedBox(height: 12), Text('${tr('Stars')}: ${_s(m['stars'])}')],
                const SizedBox(height: 8),
                Text('${tr('Views')}: ${_s(m['views'])}', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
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

/// A movie's uploaded source is a path in the site's uploads folder, the same shape a post's
/// image has, so it resolves with the same helper.
String _uploadUrl(String path) => postPatternImageUrl(path);

/// A movie the site stores as a provider id rather than a file. The app has no native player for
/// these yet, and it does not open a page of the site instead: it says what it is and stops.
class HostedVideoNotice extends StatelessWidget {
  final String provider; // youtube | vimeo | '' when the site could not tell
  final String videoId;
  const HostedVideoNotice({super.key, required this.provider, required this.videoId});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = switch (provider) {
      'youtube' => 'YouTube',
      'vimeo' => 'Vimeo',
      _ => tr('another video site'),
    };
    return _Box(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.ondemand_video_outlined, size: 36, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(height: 10),
        Text(
          provider.isEmpty
              ? tr('This video is hosted on another site and cannot be played in the app yet.')
              : '${tr('This video is hosted on')} $name ${tr('and cannot be played in the app yet.')}',
          key: const ValueKey('media-hosted-notice'),
          textAlign: TextAlign.center,
          style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
        ),
      ]),
    );
  }
}

/// Where the provider's own player lives for a stored id. YouTube and Vimeo both document this
/// as the way an app plays their videos: their player, in their frame.
String providerEmbedUrl(String provider, String videoId) {
  final id = videoId.trim();
  if (id.isEmpty) return '';
  switch (provider) {
    case 'youtube':
      return 'https://www.youtube.com/embed/$id?playsinline=1&rel=0';
    case 'vimeo':
      return 'https://player.vimeo.com/video/$id';
    default:
      return '';
  }
}

/// The hosts the provider player is allowed to be on. Anything else is refused, so this surface
/// can never become a browser and can never reach alsrori.com.
Set<String> providerHosts(String provider) => switch (provider) {
      'youtube' => const {
          'www.youtube.com',
          'youtube.com',
          'm.youtube.com',
          'www.youtube-nocookie.com',
          'youtube-nocookie.com',
          'consent.youtube.com',
        },
      'vimeo' => const {'player.vimeo.com', 'vimeo.com', 'www.vimeo.com'},
      _ => const {},
    };

/// A movie the site stores as a provider id: the provider's own player fills the frame, and a
/// failure inside it falls back to the app's own "could not be played" card, never to a page of
/// the site.
class ProviderVideoPlayer extends StatefulWidget {
  final String provider;
  final String videoId;
  const ProviderVideoPlayer({super.key, required this.provider, required this.videoId});

  @override
  State<ProviderVideoPlayer> createState() => _ProviderVideoPlayerState();
}

class _ProviderVideoPlayerState extends State<ProviderVideoPlayer> {
  WebViewController? _web;
  Timer? _watchdog;
  bool _failed = false;
  bool _reached = false;
  int _attempts = 0;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    super.dispose();
  }

  Future<void> _open() async {
    _attempts++;
    final url = providerEmbedUrl(widget.provider, widget.videoId);
    if (url.isEmpty) {
      setState(() => _failed = true);
      return;
    }
    final hosts = providerHosts(widget.provider);
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF000000))
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) {
          if (p >= 60 && !_reached) {
            _reached = true;
            _watchdog?.cancel();
          }
        },
        onWebResourceError: (e) {
          if (!mounted || e.isForMainFrame != true) return;
          _watchdog?.cancel();
          setState(() => _failed = true);
        },
        onNavigationRequest: (r) {
          final host = Uri.tryParse(r.url)?.host ?? '';
          return hosts.contains(host) ? NavigationDecision.navigate : NavigationDecision.prevent;
        },
      ));
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 20), () {
      if (!mounted || _reached) return;
      setState(() => _failed = true);
    });
    try {
      await controller.loadRequest(Uri.parse(url));
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
    if (!mounted) return;
    setState(() {
      _web = controller;
      _failed = false;
      _reached = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return MediaUnavailable(attempts: _attempts, onRetry: _open);
    final web = _web;
    if (web == null) return const _Box(child: CircularProgressIndicator());
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: WebViewWidget(key: const ValueKey('provider-player'), controller: web),
    );
  }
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
  bool _busy = false;
  int _attempts = 0;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    if (_busy) return;
    _busy = true;
    _attempts++;
    if (mounted) setState(() => _err = false);
    _cc?.dispose();
    _cc = null;
    await _vc?.dispose();
    _vc = null;
    try {
      final u = videoUri(widget.url);
      if (u == null) {
        _err = true;
      } else {
        final vc = VideoPlayerController.networkUrl(u);
        await vc.initialize();
        _vc = vc;
        _cc = ChewieController(videoPlayerController: vc, autoPlay: false, aspectRatio: vc.value.aspectRatio);
      }
    } catch (_) {
      _err = true;
    }
    _busy = false;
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
      /* A member is already trying to watch something: the answer is another go at the same
         stream, natively, not a page of the site. */
      return MediaUnavailable(attempts: _attempts, onRetry: _busy ? null : _init);
    }
    if (_cc == null) return const _Box(child: CircularProgressIndicator());
    return AspectRatio(aspectRatio: _vc!.value.aspectRatio, child: Chewie(controller: _cc!));
  }
}

/// The player could not open the stream. Says so, offers another attempt, and after a second
/// failure stops pretending a third will be different.
class MediaUnavailable extends StatelessWidget {
  final int attempts;
  final VoidCallback? onRetry;
  const MediaUnavailable({super.key, required this.attempts, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Box(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.videocam_off_outlined, size: 36, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(height: 10),
        Text(tr('This video could not be played.'),
            key: const ValueKey('media-unavailable'),
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const ValueKey('media-retry'),
          onPressed: onRetry,
          icon: const Icon(Icons.refresh),
          label: Text(tr('Try again')),
        ),
        if (attempts > 1) ...[
          const SizedBox(height: 10),
          Text(tr('It failed again. The file may have moved on the site.'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline)),
        ],
      ]),
    );
  }
}
