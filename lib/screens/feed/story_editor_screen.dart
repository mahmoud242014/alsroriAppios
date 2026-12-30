import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:path_provider/path_provider.dart';

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';

// Import App Files
import '../../utilities/direct_upload.dart';
import '../../utilities/functions.dart';

/// One draggable overlay (text or emoji sticker) on the story canvas.
class _Overlay {
  String text;
  Offset position;
  double fontSize;
  Color color;
  bool isEmoji;

  _Overlay({
    required this.text,
    required this.position,
    this.fontSize = 28,
    this.isEmoji = false,
  }) : color = Colors.white;
}

/// Full-screen story editor. The photo (or gradient, for text stories) is
/// the canvas; text and emoji stickers are real, working tools. The Share flow captures exactly this canvas, uploads it through
/// the site's own upload pipeline and publishes via /feed/story/publish,
/// so the preview is the published frame, pixel for pixel.
///
/// Audience is labeled accurately: the platform currently shows stories to
/// all logged-in members; there is no per-story privacy selector.
@RoutePage()
/// Test seam: the write a story makes once its frame is ready, the publish itself.
/// Replaceable so a test can watch it without a platform.
Future<Map<String, dynamic>> Function(String endpoint, Map<String, dynamic>? body) storyEditorPost =
    (endpoint, body) => sendAPIRequest(endpoint, method: 'POST', body: body);

/// What a story's share came to.
class StoryShareOutcome {
  /// 'ok' published, 'failed' the site refused the publish itself.
  final String status;
  final String message;
  const StoryShareOutcome(this.status, [this.message = '']);

  bool get ok => status == 'ok';
}

/// Publishes the frame the editor captured.
Future<StoryShareOutcome> publishStory({required Map<String, dynamic> body}) async {
  final response = await storyEditorPost('feed/story/publish', body);
  if (response['statusCode'] == 200) return const StoryShareOutcome('ok');
  return StoryShareOutcome('failed', response['body']?['message']?.toString() ?? '');
}

class StoryEditorScreen extends StatefulWidget {
  static const routeName = '/story-editor';

  final List<File> photos;

  /// A video story, when one was picked. It goes up by the site's direct route and is published
  /// under `videos`; a picture goes up by data/upload and is published under `photos`.
  final File? video;

  final bool textMode;

  const StoryEditorScreen({super.key, this.photos = const [], this.video, this.textMode = false});

  @override
  State<StoryEditorScreen> createState() => _StoryEditorScreenState();
}

class _StoryEditorScreenState extends State<StoryEditorScreen> {
  static const _gradients = <List<Color>>[
    [Color(0xFF1877F2), Color(0xFF0A3D91)],
    [Color(0xFF7B4DFF), Color(0xFF3F2B96)],
    [Color(0xFFE1306C), Color(0xFF833AB4)],
    [Color(0xFF00C853), Color(0xFF004D20)],
    [Color(0xFFFF6D00), Color(0xFFB71C1C)],
    [Color(0xFF212121), Color(0xFF000000)],
  ];

  static const _emojis = ['😀', '😂', '😍', '🔥', '👍', '❤️', '🎉', '🎵', '⚽', '🌙', '✨', '💯'];

  final GlobalKey _canvasKey = GlobalKey();
  final PageController _pageController = PageController();
  final TextEditingController _captionController = TextEditingController();
  final TextEditingController _textStoryController = TextEditingController();

  /// overlays per photo page (page 0 doubles as the text-story canvas)
  final Map<int, List<_Overlay>> _overlays = {};
  int _currentPage = 0;
  int _gradientIndex = 0;
  bool _busy = false;

  int get _pageCount =>
      widget.textMode ? 1 : (widget.video != null ? 1 : widget.photos.length);

  /// True when this story is a video: the frame is not captured, the file itself is the story.
  bool get _isVideo => widget.video != null;

  List<_Overlay> _pageOverlays(int page) => _overlays.putIfAbsent(page, () => []);

  /* ---------- working tools ---------- */

  Future<void> _addText() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF242526),
        title: Text(tr('Add text'), style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Type something…',
            hintStyle: TextStyle(color: Colors.white38),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: Text(tr('Add'))),
        ],
      ),
    );
    if (text == null || text.isEmpty) return;
    setState(() {
      _pageOverlays(_currentPage).add(_Overlay(text: text, position: const Offset(0.5, 0.4)));
    });
  }

  void _addSticker() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF242526),
      builder: (context) => GridView.count(
        crossAxisCount: 6,
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          for (final emoji in _emojis)
            GestureDetector(
              onTap: () {
                Navigator.pop(context);
                setState(() {
                  _pageOverlays(_currentPage).add(
                    _Overlay(text: emoji, position: const Offset(0.5, 0.5), fontSize: 56, isEmoji: true),
                  );
                });
              },
              child: Center(child: Text(emoji, style: const TextStyle(fontSize: 30))),
            ),
        ],
      ),
    );
  }

  /* ---------- capture + publish ---------- */

  Future<File> _capturePage(int page) async {
    /* dismiss the keyboard/cursor so editing chrome never enters the frame */
    FocusManager.instance.primaryFocus?.unfocus();
    /* switch to the page so its boundary is live, then wait for the frame
       to actually be painted - a fixed delay can capture mid-layout */
    if (page != _currentPage) {
      _pageController.jumpToPage(page);
      setState(() => _currentPage = page);
      await SchedulerBinding.instance.endOfFrame;
      await SchedulerBinding.instance.endOfFrame;
    } else {
      await SchedulerBinding.instance.endOfFrame;
    }
    final boundary = _canvasKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    final bytes = byteData!.buffer.asUint8List();
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/story_${DateTime.now().millisecondsSinceEpoch}_$page.png');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// The story's picture goes up the same way every other picture in the app does: the site's own
  /// direct upload (mint → PUT → confirm). It used to post to the old `data/upload` route with no
  /// timeout, so a request that never answered left the share sheet spinning for ever — which is
  /// exactly what he saw.
  Future<String?> _uploadPhoto(File file) async {
    final name = 'story_${DateTime.now().millisecondsSinceEpoch}.png';
    /* A story picture is a picture: the site's own upload route is the one that takes it, and the
       direct route (mint -> PUT -> confirm) refuses anything but video and reel. This used to go
       through the direct route, so the share never left the phone and the sheet spun for ever. */
    final notes = <String>[];
    try {
      /* a request that never answers is the spinner he saw: it is given two minutes and then the
         share says it failed instead of waiting for ever */
      final source = await uploadPhotoSource(
        file: file,
        handle: 'story',
        name: name,
        onNote: notes.add,
      ).timeout(const Duration(minutes: 2), onTimeout: () {
        notes.add('data/upload timed out');
        return null;
      });
      if (source != null && source.isNotEmpty) return source;
    } catch (e) {
      notes.add('data/upload threw: $e');
    }
    /* kept as a second chance for a site that answers the direct route for pictures after all */
    try {
      final source = await uploadDirect(
        file: file,
        kind: 'photos',
        name: name,
        onNote: notes.add,
      ).timeout(const Duration(minutes: 3), onTimeout: () => null);
      if (source != null && source.isNotEmpty) return source;
    } catch (e) {
      notes.add('direct upload threw: $e');
    }
    debugPrint('story upload failed · ${notes.join(' · ')}');
    _toast(tr('Photo upload failed'));
    return null;
  }

  /// The story's video goes up the site's direct route, which is the only one that takes a video:
  /// mint answers a presigned URL, the file is PUT there, and confirm answers the stored path.
  Future<String?> _uploadVideo(File file) async {
    final name = 'story_${DateTime.now().millisecondsSinceEpoch}.mp4';
    final notes = <String>[];
    try {
      final source = await uploadDirect(
        file: file,
        kind: 'video',
        name: name,
        onNote: notes.add,
      ).timeout(const Duration(minutes: 3), onTimeout: () {
        notes.add('direct upload timed out');
        return null;
      });
      if (source != null && source.isNotEmpty) return source;
    } catch (e) {
      notes.add('direct upload threw: $e');
    }
    debugPrint('story video upload failed · ${notes.join(' · ')}');
    _toast(tr('Video upload failed'));
    return null;
  }

  Future<void> _share() async {
    if (_busy) return;
    if (widget.textMode && _textStoryController.text.trim().isEmpty) {
      _toast(tr('Write something first'));
      return;
    }
    setState(() => _busy = true);
    try {
      final caption = _captionController.text.trim();

      Map<String, dynamic> body;
      if (_isVideo) {
        /* the video goes up the site's direct route: mint, PUT, confirm - the general upload route
           refuses a video with a 403. Then the story is published under `videos`. */
        final source = await _uploadVideo(widget.video!);
        if (source == null) {
          setState(() => _busy = false);
          return;
        }
        body = {
          'message': caption,
          'videos': jsonEncode([
            {'source': source}
          ]),
        };
      } else if (widget.textMode) {
        final file = await _capturePage(0);
        final bytes = await file.readAsBytes();
        body = {
          'message': caption.isNotEmpty ? caption : _textStoryController.text.trim(),
          'text_story': jsonEncode({'image_base64': 'data:image/png;base64,${base64Encode(bytes)}'}),
        };
      } else {
        final sources = <Map<String, String>>[];
        for (var page = 0; page < _pageCount; page++) {
          final file = await _capturePage(page);
          final source = await _uploadPhoto(file);
          if (source == null) {
            setState(() => _busy = false);
            return;
          }
          sources.add({'source': source});
        }
        body = {
          'message': caption,
          'photos': jsonEncode(sources),
        };
      }

      final outcome = await publishStory(body: body)
          .timeout(const Duration(seconds: 60), onTimeout: () => StoryShareOutcome('failed', tr('The story did not publish. Try again.')));
      if (outcome.ok) {
        _toast(tr('Story shared'));
        if (mounted) {
          Navigator.of(context).pop(true);
        }
      } else {
        _toast(outcome.message.isNotEmpty ? outcome.message : tr('Could not share the story'));
      }
    } catch (e) {
      _toast(tr('Something went wrong'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /* ---------- ui ---------- */

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            /* top bar: back, menu */
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                const Spacer(),
                const Spacer(),
                const SizedBox(width: 40),
              ],
            ),

            /* canvas: exactly the frame that gets published */
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                itemCount: _pageCount,
                onPageChanged: (i) => setState(() => _currentPage = i),
                itemBuilder: (context, page) => _buildCanvas(page),
              ),
            ),

            /* caption */
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: TextField(
                controller: _captionController,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: InputDecoration(
                  hintText: tr('Add a caption…'),
                  hintStyle: const TextStyle(color: Colors.white38),
                  filled: true,
                  fillColor: Colors.white10,
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                ),
              ),
            ),

            /* toolbar: only real, working tools */
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _ToolButton(icon: Icons.text_fields, label: tr('Text'), onTap: _addText),
                _ToolButton(icon: Icons.emoji_emotions_outlined, label: tr('Stickers'), onTap: _addSticker),
              ],
            ),
            const SizedBox(height: 6),

            /* audience (accurate label) + share */
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white12,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.public, color: Colors.white70, size: 15),
                        SizedBox(width: 6),
                        Text(tr('All members'), style: TextStyle(color: Colors.white, fontSize: 13)),
                      ],
                    ),
                  ),
                  const Spacer(),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1877F2)),
                    onPressed: _busy ? null : _share,
                    icon: _busy
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.send, size: 16),
                    label: Text(tr('Share')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCanvas(int page) {
    final overlays = _pageOverlays(page);
    /* The RepaintBoundary wraps ONLY the publishable frame: base photo or
       gradient + burned-in overlays. Page dots, toolbars, captions and
       selection chrome live outside it, so none of them leak into the
       published image. */
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          key: page == _currentPage ? _canvasKey : null,
          child: LayoutBuilder(
            builder: (context, constraints) {
              return Stack(
                fit: StackFit.expand,
                children: [
              /* base: photo or gradient */
              if (widget.textMode)
                GestureDetector(
                  onTap: () => setState(() => _gradientIndex = (_gradientIndex + 1) % _gradients.length),
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: _gradients[_gradientIndex],
                      ),
                    ),
                    padding: const EdgeInsets.all(32),
                    alignment: Alignment.center,
                    child: TextField(
                      controller: _textStoryController,
                      maxLines: null,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700),
                      decoration: const InputDecoration.collapsed(
                        hintText: 'Start typing…',
                        hintStyle: TextStyle(color: Colors.white54),
                      ),
                    ),
                  ),
                )
              else if (_isVideo)
                Container(
                  color: Colors.black,
                  alignment: Alignment.center,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.movie_outlined, color: Colors.white70, size: 64),
                    const SizedBox(height: 12),
                    Text(tr('Video story'),
                        style: const TextStyle(color: Colors.white, fontSize: 16)),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                          widget.video!.uri.pathSegments.isEmpty
                              ? ''
                              : widget.video!.uri.pathSegments.last,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white54, fontSize: 12)),
                    ),
                  ]),
                )
              else
                Image.file(widget.photos[page], fit: BoxFit.cover),

              /* overlays: draggable text and emoji stickers */
              for (final overlay in overlays)
                Positioned(
                  /* clamped so a sticker or a caption can never be drawn half off the story:
                     the old arithmetic put anything near the left edge at a negative x */
                  left: (overlay.position.dx * constraints.maxWidth - 80)
                      .clamp(0.0, (constraints.maxWidth - 160).clamp(0.0, double.infinity)),
                  top: (overlay.position.dy * constraints.maxHeight - 24)
                      .clamp(0.0, (constraints.maxHeight - 48).clamp(0.0, double.infinity)),
                  child: GestureDetector(
                    onPanUpdate: (details) {
                      setState(() {
                        overlay.position = Offset(
                          ((overlay.position.dx * constraints.maxWidth + details.delta.dx) / constraints.maxWidth).clamp(0.05, 0.95),
                          ((overlay.position.dy * constraints.maxHeight + details.delta.dy) / constraints.maxHeight).clamp(0.05, 0.95),
                        );
                      });
                    },
                    child: SizedBox(
                      width: 160,
                      child: Text(
                        overlay.text,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: overlay.isEmoji ? null : overlay.color,
                          fontSize: overlay.fontSize,
                          fontWeight: overlay.isEmoji ? FontWeight.normal : FontWeight.w700,
                          shadows: overlay.isEmoji
                              ? null
                              : const [Shadow(color: Colors.black54, blurRadius: 6)],
                        ),
                      ),
                    ),
                  ),
                ),

            ],
              );
            },
          ),
        ),

        /* page dots for multi-photo stories - UI chrome, NOT captured */
        if (_pageCount > 1)
          Positioned(
            bottom: 8,
            left: 0,
            right: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _pageCount; i++)
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i == page ? Colors.white : Colors.white38,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ToolButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ToolButton({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 24),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ],
        ),
      ),
    );
  }
}
