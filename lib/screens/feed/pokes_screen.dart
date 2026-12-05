import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../utilities/functions.dart';
import 'profile_screen.dart';

String _s(dynamic v) => v == null ? '' : v.toString();
bool _on(dynamic v) => v == true || v == 1 || v == '1';

/// GET feed/pokes. Replaceable in tests.
Future<Map<String, dynamic>> Function(String, Map<String, String>) pokesFetcher =
    (path, q) => sendAPIRequest(path, queryParameters: q);

/// POST feed/poke. Replaceable in tests.
Future<Map<String, dynamic>> Function(String, Map<String, dynamic>) poker =
    (path, body) => sendAPIRequest(path, method: 'POST', body: body);

/// The site's pokes switch (data.pokes_enabled from GET feed/pokes). Poke
/// buttons stay hidden unless it is 1.
final pokesEnabledProvider = FutureProvider<bool>((ref) async {
  try {
    final r = await pokesFetcher('feed/pokes', {'offset': '0'});
    final b = r['body'];
    if (r['statusCode'] != 200 || b is! Map) return false;
    final d = b['data'];
    return d is Map && _on(d['pokes_enabled']);
  } catch (_) {
    return false;
  }
});

/// Sends one poke. One event id per user action: reused only when the first
/// attempt's outcome stayed unknown (no definitive server answer), never after
/// a 200 or a 400. Returns null on success, or the site's message to show.
/// Throws when no definitive answer arrived; the caller keeps the event id for
/// an explicit user retry.
Future<String?> sendPoke(String userId, String eventId) async {
  final r = await poker('feed/poke', {'user_id': userId, 'event_id': eventId});
  final b = r['body'];
  if (r['statusCode'] == 200 && b is Map && b['status'] == 'success') return null;
  if (b is Map && b['message'] != null) return _s(b['message']);
  return tr('Something went wrong');
}

/// One poke action in flight: the id survives retries of the SAME action only.
class PokeAttempt {
  final String userId;
  String eventId;
  PokeAttempt(this.userId) : eventId = getGUID();
}

/// The viewer's pokes list (GET feed/pokes), paged by offset. The site has no
/// pokes page; this mirrors the notification flow plus poke back.
class PokesScreen extends StatefulWidget {
  const PokesScreen({super.key});
  @override
  State<PokesScreen> createState() => PokesScreenState();
}

class PokesScreenState extends State<PokesScreen> {
  final _items = <Map>[];
  final _attempts = <String, PokeAttempt>{};
  final _poked = <String>{};
  bool _loading = true, _failed = false, _hasMore = false, _more = false, _enabled = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    setState(() {
      if (more) {
        _more = true;
      } else {
        _loading = true;
      }
      _failed = false;
    });
    try {
      final r = await pokesFetcher('feed/pokes', {'offset': '${_items.length}'});
      if (!mounted) return;
      final b = r['body'];
      final d = r['statusCode'] == 200 && b is Map ? b['data'] : null;
      if (d is! Map) {
        setState(() {
          _loading = false;
          _more = false;
          _failed = true;
        });
        return;
      }
      setState(() {
        _enabled = _on(d['pokes_enabled']);
        _items.addAll((d['pokes'] as List? ?? const []).whereType<Map>());
        _hasMore = _on((b as Map)['has_more']);
        _loading = false;
        _more = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _more = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _pokeBack(Map p) async {
    final uid = _s(p['user_id']);
    if (uid.isEmpty || _poked.contains(uid)) return;
    final attempt = _attempts.putIfAbsent(uid, () => PokeAttempt(uid));
    try {
      final err = await sendPoke(attempt.userId, attempt.eventId);
      if (!mounted) return;
      if (err == null) {
        setState(() => _poked.add(uid));
        _attempts.remove(uid);
      } else {
        /* a definitive answer (200/400) consumed the action: a new tap is a new action */
        _attempts.remove(uid);
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      }
    } catch (_) {
      /* unknown outcome: keep the same event id, the user decides to retry */
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr('Check your connection and try again'))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Pokes'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(tr('Could not load')),
                  TextButton(
                      key: const Key('pokes_retry'),
                      onPressed: _load,
                      child: Text(tr('Retry'))),
                ]))
              : !_enabled
                  ? Center(child: Text(tr('Nothing to show here.'), key: const Key('pokes_off')))
                  : ListView(padding: const EdgeInsets.all(8), children: [
                      if (_items.isEmpty)
                        Padding(
                            padding: const EdgeInsets.only(top: 120),
                            child: Center(
                                child: Text(tr('Nothing to show here.'),
                                    key: const Key('pokes_empty')))),
                      for (final p in _items)
                        ListTile(
                          key: Key('poke_row_${_s(p['user_id'])}'),
                          onTap: () {
                            final un = _s(p['user_name']);
                            if (un.isNotEmpty) {
                              Navigator.of(context).push(MaterialPageRoute(
                                  builder: (_) => ProfileScreen(username: un)));
                            }
                          },
                          leading: CircleAvatar(
                            backgroundImage:
                                CachedNetworkImageProvider(_s(p['user_picture']),
                                    maxWidth: 192),
                          ),
                          title: Text(_s(p['user_fullname']).isEmpty
                              ? _s(p['user_name'])
                              : _s(p['user_fullname'])),
                          subtitle: _s(p['poked_at']).isEmpty
                              ? null
                              : Text(_s(p['poked_at'])),
                          trailing: _poked.contains(_s(p['user_id'])) ||
                                  _on(p['i_poked_back'])
                              ? Text(tr('Poked'),
                                  key: Key('poke_done_${_s(p['user_id'])}'))
                              : TextButton(
                                  key: Key('poke_back_${_s(p['user_id'])}'),
                                  onPressed: () => _pokeBack(p),
                                  child: Text(tr('Poke back')),
                                ),
                        ),
                      if (_hasMore)
                        Center(
                          child: TextButton(
                            key: const Key('pokes_more'),
                            onPressed: _more ? null : () => _load(more: true),
                            child: Text(tr('Load more')),
                          ),
                        ),
                    ]),
    );
  }
}
