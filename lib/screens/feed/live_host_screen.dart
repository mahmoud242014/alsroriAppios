import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/live_api.dart';
import '../../widgets/live_room_ui.dart';

/// The host side of a live: the form that starts it, then the controls that run it.
///
/// The camera preview is injected through [previewBuilder], exactly like the room's video surface,
/// so the SDK plugs in later without the layout changing. The cover frame is captured from that
/// preview through [coverCapture], which returns base64 JPEG with no data: prefix.
class LiveHostScreen extends StatefulWidget {
  final Widget Function(bool live)? previewBuilder;

  /// Captures the current preview frame as base64 JPEG. Null when the SDK is not in yet, in which
  /// case the site starts the live without a cover rather than with a wrong one.
  final Future<String?> Function()? coverCapture;

  /// Where the room screen opens once the host is live. Given the post id.
  final void Function(String postId)? onLive;

  /// The channel, token and uid the site answered with, so the media engine can join the room it
  /// just created. Answers true only when the channel is publishing: the screen says "you are live"
  /// on that answer and not before, because a room that exists on the site with a dead camera is
  /// not a broadcast.
  final Future<bool> Function(LiveCredentials credentials)? onStarted;

  /// The camera's own width divided by its height, as the media surface reports it. The preview is
  /// shaped to it and letterboxed inside its box, never stretched or cropped to a fixed frame.
  final double? streamAspect;

  const LiveHostScreen({
    super.key,
    this.previewBuilder,
    this.coverCapture,
    this.onLive,
    this.onStarted,
    this.streamAspect,
  });

  @override
  State<LiveHostScreen> createState() => _LiveHostScreenState();
}

/// The three seconds the site counts between «ابدأ البث» and the picture.
class _StartCountdown extends StatefulWidget {
  const _StartCountdown();

  @override
  State<_StartCountdown> createState() => _StartCountdownState();
}

class _StartCountdownState extends State<_StartCountdown> {
  int _n = 3;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() {
        if (_n > 0) _n -= 1;
      });
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LiveCountdown(seconds: _n);
}

class _LiveHostScreenState extends State<LiveHostScreen> {
  final _title = TextEditingController();
  List<LiveCategory> _categories = const [];
  String _categoryId = '';
  bool _tips = false;
  /* a closed room: each person is let in by the host, or invited */
  bool _closed = false;
  bool _starting = false;
  String? _error;

  bool _live = false;
  String _postId = '';
  LiveCredentials? _credentials;
  int _viewers = 0;
  bool _micOn = true;
  bool _cameraOn = true;
  bool _front = true;
  Timer? _ticker;
  Timer? _viewersTimer;
  Duration _elapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    _loadCategories();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _viewersTimer?.cancel();
    _title.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    try {
      final s = await LiveApi.sections();
      if (!mounted) return;
      setState(() {
        _categories = s.categories;
        if (_categoryId.isEmpty && s.categories.isNotEmpty) _categoryId = s.categories.first.id;
      });
    } catch (_) {
      /* the picker simply stays empty; the site refuses a start without a category and says so */
    }
  }

  Future<void> _goLive() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = tr('Give the live a title first.'));
      return;
    }
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      var cover = '';
      final capture = widget.coverCapture;
      if (capture != null) {
        cover = await capture() ?? '';
      }
      final c = await LiveApi.start(
          title: title, categoryId: _categoryId, tips: _tips, closed: _closed, coverBase64: cover);
      if (!mounted) return;
      _credentials = c;
      _postId = c.postId;
      /* The form stays on screen while the camera changes hands. Flipping to the live body here is
         what unmounted the phone's camera preview, and an unmounted preview closes the camera
         without waiting: Agora then opened a camera that was still closing, the publish failed, and
         the screen said "you are live" over a black frame. One state, in order. */
      final publishing = await (widget.onStarted?.call(c) ?? Future<bool>.value(true));
      if (!mounted) return;
      if (!publishing) {
        setState(() {
          _starting = false;
          _error = tr('The room opened on the site but the camera did not start.');
        });
        return;
      }
      _becomeLive();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = tr('The live did not start. Try again.');
      });
    }
  }

  /// Tries the channel again on the room that already exists, which is what a failed publish needs:
  /// the site's room is live, the camera is not, and starting a second room would leave the first
  /// one running with nobody in it.
  Future<void> _retryPublish() async {
    final c = _credentials;
    if (c == null || _starting) return;
    setState(() {
      _starting = true;
      _error = null;
    });
    final publishing = await (widget.onStarted?.call(c) ?? Future<bool>.value(true));
    if (!mounted) return;
    if (!publishing) {
      setState(() {
        _starting = false;
        _error = tr('The room opened on the site but the camera did not start.');
      });
      return;
    }
    _becomeLive();
  }

  void _becomeLive() {
    setState(() {
      _live = true;
      _starting = false;
      _error = null;
    });
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsed += const Duration(seconds: 1));
    });
    /* the site's count, read from the room the way the viewer side reads it: a host who cannot see
       who is in the room is hosting blind */
    _viewersTimer?.cancel();
    _viewersTimer = Timer.periodic(const Duration(seconds: 10), (_) => _pollViewers());
    _pollViewers();
  }

  Future<void> _pollViewers() async {
    final id = _postId;
    if (id.isEmpty) return;
    try {
      final s = await LiveApi.room(id);
      if (mounted) setViewers(s.viewers);
    } catch (_) {/* a failed count is not a reason to disturb the host's screen */}
  }

  /// Who is in the room, from the site's own list: name, picture and the verified mark it carries.
  Future<void> _openViewers() async {
    final id = _postId;
    if (id.isEmpty) return;
    List<Map> people;
    try {
      people = await LiveApi.viewers(id);
    } catch (_) {
      people = const <Map>[];
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Text('${tr('Viewers')} · ${people.length}',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
          if (people.isEmpty)
            Padding(
              padding: const EdgeInsets.all(18),
              child: Text(tr('Nobody is watching yet.'), key: const ValueKey('live_host_no_viewers')),
            )
          else
            Flexible(
              child: ListView.builder(
                key: const ValueKey('live_host_viewers_list'),
                shrinkWrap: true,
                itemCount: people.length,
                itemBuilder: (context, i) {
                  final v = people[i];
                  final pic = '${v['picture'] ?? ''}';
                  final verified = v['verified'] == true || v['verified'] == 1 || v['verified'] == '1';
                  return ListTile(
                    key: ValueKey('live_host_viewer_${v['user_id']}'),
                    leading: CircleAvatar(
                      backgroundImage: pic.isEmpty ? null : NetworkImage(pic),
                      child: pic.isEmpty ? const Icon(Icons.person) : null,
                    ),
                    title: Text('${v['name'] ?? v['user_name'] ?? ''}'),
                    trailing: verified ? const Icon(Icons.verified, size: 16) : null,
                  );
                },
              ),
            ),
        ]),
      ),
    );
  }

  Future<void> _end() async {
    _ticker?.cancel();
    _viewersTimer?.cancel();
    final id = _postId;
    setState(() {
      _live = false;
      _elapsed = Duration.zero;
      _postId = '';
    });
    if (id.isEmpty) return;
    try {
      await LiveApi.end(id);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('The live was not closed on the site.'))));
    }
  }

  /// The channel, token and uid the media SDK will join with, so the SDK step reads them from the
  /// screen that started the live instead of asking the site again.
  LiveCredentials? get credentials => _credentials;

  String get _timerText {
    final m = _elapsed.inMinutes.toString().padLeft(2, '0');
    final s = (_elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(_live ? tr('You are live') : tr('Go live')),
      ),
      body: SafeArea(
        child: Stack(children: [
          Positioned.fill(child: _live ? _liveBody() : _formBody()),
          /* between the press and the picture: the site's own three seconds, so the host is not
             left looking at a still form wondering whether the button took */
          if (_starting && !_live) const Positioned.fill(child: _StartCountdown()),
        ]),
      ),
    );
  }

  Widget _formBody() => ListView(padding: const EdgeInsets.all(16), children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(
            color: Colors.black,
            height: MediaQuery.sizeOf(context).height * 0.42,
            width: double.infinity,
            child: Center(
              child: AspectRatio(
                key: const ValueKey('live_host_frame'),
                aspectRatio: _studioRatio(context),
                child: widget.previewBuilder?.call(false) ??
                    Container(
                      color: const Color(0xFF15171A),
                      alignment: Alignment.center,
                      child: const Icon(Icons.videocam_outlined, color: Colors.white24, size: 56),
                    ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('live_title'),
          controller: _title,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            labelText: tr('Title'),
            labelStyle: const TextStyle(color: Colors.white54),
            filled: true,
            fillColor: const Color(0xFF1E1F22),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          ),
        ),
        const SizedBox(height: 12),
        if (_categories.isNotEmpty)
          DropdownButtonFormField<String>(
            key: const ValueKey('live_category'),
            initialValue: _categoryId.isEmpty ? null : _categoryId,
            dropdownColor: const Color(0xFF1E1F22),
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              labelText: tr('Category'),
              labelStyle: const TextStyle(color: Colors.white54),
              filled: true,
              fillColor: const Color(0xFF1E1F22),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
            items: [
              for (final c in _categories) DropdownMenuItem(value: c.id, child: Text(c.name)),
            ],
            onChanged: (v) => setState(() => _categoryId = v ?? ''),
          ),
        SwitchListTile(
          key: const ValueKey('live_tips'),
          value: _tips,
          onChanged: (v) => setState(() => _tips = v),
          title: Text(tr('Allow tips'), style: const TextStyle(color: Colors.white)),
        ),
        SwitchListTile(
          key: const ValueKey('live_closed'),
          value: _closed,
          onChanged: (v) => setState(() => _closed = v),
          title: Text(tr('Closed room'), style: const TextStyle(color: Colors.white)),
          subtitle: Text(tr('Only people the host lets in'),
              style: const TextStyle(color: Colors.white54, fontSize: 12)),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(_error!, key: const ValueKey('live_host_error'),
                style: const TextStyle(color: Colors.redAccent)),
          ),
        /* the room is open on the site and the camera is not: the two ways out, and no third
           sentence contradicting them */
        if (_error != null && _postId.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Expanded(
                child: FilledButton(
                  key: const ValueKey('live_publish_retry'),
                  onPressed: _starting ? null : _retryPublish,
                  child: Text(tr('Try the camera again')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('live_publish_end'),
                  onPressed: _starting ? null : _end,
                  child: Text(tr('End it')),
                ),
              ),
            ]),
          ),
        FilledButton(
          key: const ValueKey('live_go'),
          onPressed: _starting ? null : _goLive,
          child: Text(_starting ? tr('Starting…') : tr('Go live')),
        ),
      ]);

  Widget _liveBody() => Column(children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            Container(
              color: Colors.black,
              alignment: Alignment.center,
              child: AspectRatio(
                key: const ValueKey('live_host_live_frame'),
                aspectRatio: _ratio(9 / 16),
                child: widget.previewBuilder?.call(true) ??
                    Container(
                      color: const Color(0xFF15171A),
                      alignment: Alignment.center,
                      child: const Icon(Icons.videocam, color: Colors.white24, size: 56),
                    ),
              ),
            ),
            Positioned(
              top: 10,
              left: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(6)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.circle, size: 8, color: Colors.white),
                  const SizedBox(width: 6),
                  Text(_timerText, key: const ValueKey('live_host_timer'),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
            Positioned(
              top: 10,
              right: 10,
              child: GestureDetector(
                key: const ValueKey('live_host_viewers_pill'),
                onTap: _openViewers,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.visibility, size: 13, color: Colors.white),
                    const SizedBox(width: 4),
                    Text('$_viewers', key: const ValueKey('live_host_viewers'),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _control('live_mic', _micOn ? Icons.mic : Icons.mic_off, () => setState(() => _micOn = !_micOn)),
            _control('live_cam', _cameraOn ? Icons.videocam : Icons.videocam_off, () => setState(() => _cameraOn = !_cameraOn)),
            _control('live_flip', Icons.cameraswitch, () => setState(() => _front = !_front)),
            _control('live_open_own_room', Icons.open_in_new,
                () => widget.onLive?.call(_postId)),
            _control('live_end', Icons.call_end, _end, color: Colors.red),
          ]),
        ),
      ]);

  /// The camera's own ratio when the surface reports one, otherwise the given stand-in.
  double _ratio(double fallback) {
    final a = widget.streamAspect;
    return (a != null && a > 0) ? a : fallback;
  }

  /// The studio frame before the live starts: the phone's own way up, so the picture behind the
  /// form is the shape of the picture the camera is taking, not a portrait box with a letterboxed
  /// landscape inside it when the phone is turned.
  double _studioRatio(BuildContext context) =>
      _ratio(MediaQuery.orientationOf(context) == Orientation.landscape ? 4 / 3 : 3 / 4);

  Widget _control(String key, IconData icon, VoidCallback onTap, {Color? color}) => Column(mainAxisSize: MainAxisSize.min, children: [
        IconButton.filledTonal(
          key: ValueKey(key),
          onPressed: onTap,
          style: IconButton.styleFrom(backgroundColor: color ?? const Color(0xFF26282C), foregroundColor: Colors.white),
          icon: Icon(icon),
        ),
      ]);

  /// Kept for the SDK step: the host's own counters come from the room read, which the room screen
  /// already polls. Exposed so the timer and the viewer count can be fed from it.
  void setViewers(int n) {
    if (mounted) setState(() => _viewers = n);
  }
}
