import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../utilities/live_gifts.dart';

/// Plays one gift's sound. Replaceable in tests, and it never throws: a sound that will not load
/// must not stop the gift being drawn.
Future<void> Function(String url) giftSoundPlayer = (url) async {
  final player = AudioPlayer();
  try {
    await player.play(UrlSource(url));
    /* a gift sound is short: the player goes once it has finished, so a room does not keep one
       alive per gift */
    await player.onPlayerComplete.first.timeout(const Duration(seconds: 15), onTimeout: () {});
  } catch (_) {
    /* nothing to say: the gift is already on screen */
  } finally {
    try {
      await player.dispose();
    } catch (_) {}
  }
};

/// How a gift's still artwork is drawn. The default fetches it from the site; a test or a golden
/// can replace it, because neither can fetch a picture.
Widget Function(String url)? giftArtBuilder;

/// The queue behind the gift display: one gift at a time, in the order they were sent.
///
/// The site keeps the same queue and drops the oldest when more than six are waiting, so a busy
/// room cannot leave a gift on screen for a minute after it was sent.
class GiftOverlayController extends ChangeNotifier {
  final List<LiveGiftEvent> _queue = [];

  LiveGiftEvent? _current;
  LiveGiftEvent? get current => _current;

  /// Bumped for every gift that starts, so the display rebuilds even when two identical gifts
  /// arrive one after the other.
  int _serial = 0;
  int get serial => _serial;

  int get waiting => _queue.length;

  void push(LiveGiftEvent event) {
    if (_queue.length > 6) _queue.removeAt(0);
    _queue.add(event);
    if (_current == null) _advance();
  }

  /// The gift on screen finished its exit: the next one, or nothing.
  void finished() => _advance();

  void clear() {
    _queue.clear();
    _current = null;
    _serial++;
    notifyListeners();
  }

  void _advance() {
    _current = _queue.isEmpty ? null : _queue.removeAt(0);
    _serial++;
    notifyListeners();
  }
}

/// The big gift over the live picture, drawn the way the site draws it.
///
/// Size, entry and exit come from the gift's own admin row ([GiftLook]); nothing here picks a
/// direction of its own. The timings are the stylesheet's: the room's own entry is 620ms with the
/// bounce the site uses, a chosen direction is 600ms, the exit is 500ms (550ms for a chosen
/// direction), and the gift stays up for the row's seconds before it leaves.
class GiftOverlay extends StatefulWidget {
  final GiftOverlayController controller;

  /// Where a bare sound name resolves. The site's own host by default.
  final String soundBase;
  final bool muted;
  final bool captionAtBandEdge;
  final double captionBottom;

  const GiftOverlay({
    super.key,
    required this.controller,
    this.soundBase = 'https://alsrori.com',
    this.muted = false,
    this.captionAtBandEdge = false,
    this.captionBottom = 8,
  });

  @override
  State<GiftOverlay> createState() => _GiftOverlayState();
}

class _GiftOverlayState extends State<GiftOverlay> {
  int _shown = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChange);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    if (widget.controller.serial != _shown) {
      setState(() => _shown = widget.controller.serial);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gift = widget.controller.current;
    if (gift == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: _GiftRun(
        key: ValueKey(_shown),
        event: gift,
        soundBase: widget.soundBase,
        muted: widget.muted,
        captionAtBandEdge: widget.captionAtBandEdge,
        captionBottom: widget.captionBottom,
        onDone: widget.controller.finished,
      ),
    );
  }
}

class _GiftRun extends StatefulWidget {
  final LiveGiftEvent event;
  final String soundBase;
  final bool muted;
  final bool captionAtBandEdge;
  final double captionBottom;
  final VoidCallback onDone;

  const _GiftRun({
    super.key,
    required this.event,
    required this.soundBase,
    required this.muted,
    required this.captionAtBandEdge,
    required this.captionBottom,
    required this.onDone,
  });

  @override
  State<_GiftRun> createState() => _GiftRunState();
}

class _GiftRunState extends State<_GiftRun> with TickerProviderStateMixin {
  late final AnimationController _in = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.event.look.plainEntry ? 620 : 600),
  );
  late final AnimationController _out = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.event.look.plainExit ? 500 : 550),
  );
  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  Timer? _hold;
  Timer? _soundAt;
  bool _soundPlayed = false;

  @override
  void initState() {
    super.initState();
    _in.forward();
    _float.repeat(reverse: true);
    _playSound();
    final hold = widget.event.look.seconds.clamp(1, 60);
    _hold = Timer(Duration(seconds: hold), () {
      if (!mounted) return;
      _out.forward();
    });
    _out.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _hold?.cancel();
    _soundAt?.cancel();
    _in.dispose();
    _out.dispose();
    _float.dispose();
    super.dispose();
  }

  void _playSound() {
    final raw = widget.event.sound;
    if (raw.isEmpty) return;
    final at = widget.event.soundAt;
    void play() {
      if (!mounted || _soundPlayed) return;
      _soundPlayed = true;
      if (widget.muted) return;
      final url = resolveGiftSound(raw, base: widget.soundBase);
      giftSoundPlayer(url);
    }

    if (at > 0) {
      /* a gift can carry the second its sound belongs to, so the roar lands on the cut */
      _soundAt = Timer(Duration(milliseconds: (at * 1000).round()), play);
    } else {
      play();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final box = Size(constraints.maxWidth, constraints.maxHeight);
      /* the site's gift layer clips: its artwork slides in from the edge of the picture and is cut
         there rather than drawn over the controls or off the screen. The same clip here means no
         size, entry or exit can paint outside the picture. */
      return ClipRect(
        child: AnimatedBuilder(
          animation: Listenable.merge([_in, _out, _float]),
          builder: (context, _) {
            final frame = _frame(box);
            final artwork = Opacity(
              opacity: frame.opacity,
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: frame.blur, sigmaY: frame.blur),
                child: Transform.translate(
                  key: const ValueKey('gift_place'),
                  offset: frame.offset,
                  child: Transform.scale(
                    key: const ValueKey('gift_scale'),
                    scale: frame.scale,
                    child: _gift(box),
                  ),
                ),
              ),
            );
            if (!widget.captionAtBandEdge || widget.event.line.isEmpty) return artwork;
            return Stack(children: [
              Positioned.fill(child: artwork),
              Positioned(left: 8, right: 8, bottom: widget.captionBottom, child: Center(
                child: Opacity(opacity: frame.opacity, child: _caption(widget.event.line)),
              )),
            ]);
          },
        ),
      );
    });
  }

  /// Where the gift is at this moment: the entry, the float while it is held, then the exit.
  _Frame _frame(Size box) {
    final look = widget.event.look;
    /* the exit wins once it starts, exactly as the site's animation-delay does */
    if (_out.isAnimating || _out.isCompleted) {
      final t = Curves.ease.transform(_out.value);
      if (look.plainExit) {
        return _Frame(
          opacity: 1 - t,
          scale: 1 - 0.04 * t,
          offset: Offset(0, -16 * t),
          blur: 0,
        );
      }
      return _named(t, look.exitTo, box, entering: false);
    }
    final t = _in.value;
    if (look.plainEntry) {
      /* the stylesheet's own entry: 0% scale .3 / y 48 / blur 7, 55% scale 1.1 / y -8,
         78% scale .97, 100% scale 1 */
      final double scale;
      final double dy;
      final double blur;
      final double opacity;
      if (t < 0.55) {
        final k = Curves.easeOut.transform(t / 0.55);
        scale = 0.3 + (1.1 - 0.3) * k;
        dy = 48 + (-8 - 48) * k;
        blur = 7 * (1 - k);
        opacity = k;
      } else if (t < 0.78) {
        final k = (t - 0.55) / 0.23;
        scale = 1.1 + (0.97 - 1.1) * k;
        dy = -8 + 8 * k;
        blur = 0;
        opacity = 1;
      } else {
        final k = (t - 0.78) / 0.22;
        scale = 0.97 + 0.03 * k;
        dy = 0;
        blur = 0;
        opacity = 1;
      }
      /* the card breathes while it is up, the way the site's float does */
      final bob = math.sin(_float.value * math.pi) * -12;
      return _Frame(opacity: opacity, scale: scale, offset: Offset(0, dy + bob), blur: blur);
    }
    final named = _named(Curves.easeOutCubic.transform(t), look.enterFrom, box, entering: true);
    return named;
  }

  _Frame _named(double t, String direction, Size box, {required bool entering}) {
    final opacity = entering ? t : 1 - t;
    switch (direction) {
      case 'top':
        return _Frame(
            opacity: opacity,
            scale: 1,
            offset: Offset(0, (entering ? -1 : 1) * box.height * 1.2 * (entering ? 1 - t : t)));
      case 'bottom':
        return _Frame(
            opacity: opacity,
            scale: 1,
            offset: Offset(0, (entering ? 1 : -1) * box.height * 1.2 * (entering ? 1 - t : t)));
      case 'left':
        return _Frame(
            opacity: opacity,
            scale: 1,
            offset: Offset((entering ? -1 : 1) * box.width * 1.2 * (entering ? 1 - t : t), 0));
      case 'right':
        return _Frame(
            opacity: opacity,
            scale: 1,
            offset: Offset((entering ? 1 : -1) * box.width * 1.2 * (entering ? 1 - t : t), 0));
      case 'centre':
        /* .35 -> 1 with a six pixel blur coming off, both ways */
        final s = entering ? 0.35 + 0.65 * t : 1 - 0.65 * t;
        return _Frame(opacity: opacity, scale: s, offset: Offset.zero, blur: 6 * (1 - t));
      case 'scale':
        final s = entering ? t : 1 - t;
        return _Frame(opacity: opacity, scale: s, offset: Offset.zero);
      default:
        return _Frame(opacity: opacity, scale: 1, offset: Offset.zero);
    }
  }

  Widget _gift(Size box) {
    final line = widget.event.line;
    /* the caption gets its own room inside the picture, so a gift at the largest size can never
       push the line under it onto the controls, which is the defect the site had to fix by moving
       its band above the tool row */
    final captionRoom = line.isEmpty ? 0.0 : 34.0;
    const edge = 12.0;
    /* at least half the picture: a gift the size of an avatar is what read as a cheap effect */
    /* the site's own numbers: min(74%, 320) wide, or min(92%, 340) for a gift the admin marked as a
       big one. Width is the constraint that sizes a gift; the height is only a ceiling so a tall
       artwork can never run under the caption and the controls. Capping the height at the width as
       well squeezed a 320x568 gift down to a card of 180 logical px, which is the small lion. */
    /* the admin page's biggest setting is xlarge, so a gift marked that way was falling into the
       normal class and drawing at 74% instead of 92% */
    final big = const {'large', 'xlarge'}.contains(widget.event.look.size);
    final maxW = math.min(box.width * (big ? 0.92 : 0.74), big ? 340.0 : 320.0);
    /* 70vh of the picture itself: the caption sits under the art in the same column, so it cannot
       be pushed off by the art reaching this ceiling */
    final maxH = box.height * 0.70;
    final art = widget.event.art;
    /* the gift sits in the middle of the picture, the way the site centres it in the layer, and
       its frame hugs the artwork: the limits are what the size allows, not what the frame is
       drawn at, so a wide gift is a wide card and a tall one is a tall card */
    return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
      Stack(alignment: Alignment.center, children: [
        ConstrainedBox(
          key: const ValueKey('gift_art_box'),
          constraints: BoxConstraints(maxWidth: maxW, maxHeight: maxH),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: art.isEmpty
                ? const Icon(Icons.card_giftcard, color: Colors.white70, size: 96)
                : widget.event.hasVideo
                    ? _GiftVideo(url: art)
                    : (giftArtBuilder?.call(art) ??
                        Image.network(
                          art,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Icon(Icons.card_giftcard,
                              color: Colors.white70, size: 96),
                        )),
          ),
        ),
        /* the sparks the site throws as a gift lands: eight, painted only while the entry runs, so
           nothing keeps painting once the gift is held */
        if (_in.value < 0.98 && _in.value > 0.05)
          Positioned.fill(
            child: IgnorePointer(child: CustomPaint(painter: _SparkPainter(t: _in.value))),
          ),
      ]),
      if (line.isNotEmpty && !widget.captionAtBandEdge) ...[
        const SizedBox(height: 4),
        _caption(line),
      ],
    ]));
  }

  /// Two lines, each in its own direction: the name above, the sentence below. One line carrying a
  /// Latin name inside Arabic flips around and reads backwards, which is what the stage showed.
  /// The site's card, stacked: the gift's own name big (24px, weight 800) with the sender under it
  /// in the small pill (13px, weight 600). The big word is the gift, never the person.
  Widget _caption(String line) {
    final gift = widget.event.name.trim();
    final who = widget.event.senderLine;
    final latin = who.isNotEmpty && RegExp(r'^[A-Za-z]').hasMatch(who);
    return Column(
      key: const ValueKey('gift_line'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(gift.isEmpty ? 'هدية' : gift,
            key: const ValueKey('gift_name'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 24,
                height: 1.15,
                fontWeight: FontWeight.w800,
                shadows: [Shadow(color: Color(0x99000000), blurRadius: 24, offset: Offset(0, 4))])),
        if (who.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            key: const ValueKey('gift_from'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
                color: const Color(0x73000000), borderRadius: BorderRadius.circular(999)),
            child: Text(who,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: latin ? TextDirection.ltr : TextDirection.rtl,
                style:
                    const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
          ),
        ],
      ],
    );
  }
}

/// The sparks around a landing gift: eight dots thrown outward and fading while the entry runs. The
/// count is fixed on purpose, and the painter stops with the entry, so the effect costs the same on
/// every phone and nothing is drawn while the gift is held.
class _SparkPainter extends CustomPainter {
  const _SparkPainter({required this.t});
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final base = math.min(size.width, size.height) / 2;
    const colors = [Color(0xFFFFD666), Color(0xFFFF2D55), Colors.white];
    for (var i = 0; i < 8; i++) {
      final a = (math.pi * 2 / 8) * i + 0.35;
      final r = base * (0.55 + 0.75 * t);
      final o = (1 - t).clamp(0.0, 1.0);
      final p = Paint()..color = colors[i % colors.length].withValues(alpha: 0.85 * o);
      canvas.drawCircle(c + Offset(math.cos(a) * r, math.sin(a) * r), 3.5 * (1 - 0.4 * t), p);
    }
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) => old.t != t;
}

class _Frame {
  final double opacity;
  final double scale;
  final Offset offset;
  final double blur;
  const _Frame({required this.opacity, required this.scale, required this.offset, this.blur = 0});
}

/// A gift whose artwork is a video: it plays once, without sound of its own, and the gift's own
/// sound is played by the overlay.
class _GiftVideo extends StatefulWidget {
  final String url;
  const _GiftVideo({required this.url});

  @override
  State<_GiftVideo> createState() => _GiftVideoState();
}

class _GiftVideoState extends State<_GiftVideo> {
  VideoPlayerController? _c;

  @override
  void initState() {
    super.initState();
    final c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _c = c;
    c.initialize().then((_) {
      if (!mounted) return;
      c.setVolume(0);
      c.play();
      setState(() {});
    }).catchError((_) {
      if (mounted) setState(() => _c = null);
    });
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null || !c.value.isInitialized) {
      return const Icon(Icons.card_giftcard, color: Colors.white70, size: 96);
    }
    return AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c));
  }
}
