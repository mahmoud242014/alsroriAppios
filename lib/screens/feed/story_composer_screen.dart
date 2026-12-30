import 'dart:io';

import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';
import 'package:image_picker/image_picker.dart';

// Import App Files
import 'story_editor_screen.dart';

/// Story composer entry: dark fullscreen picker, mirroring the Facebook
/// mobile create-story surface. Mode cards on top (text / photo), camera
/// capture and gallery multi-select below. Every control is functional;
/// selection hands off to the full-screen editor where the preview is
/// exactly the frame that gets published.
@RoutePage()
class StoryComposerScreen extends StatefulWidget {
  static const routeName = '/story-composer';

  const StoryComposerScreen({super.key});

  @override
  State<StoryComposerScreen> createState() => _StoryComposerScreenState();
}

class _StoryComposerScreenState extends State<StoryComposerScreen> {
  final ImagePicker _picker = ImagePicker();
  bool _opening = false;

  Future<void> _openEditor({List<File> photos = const [], File? video, bool textMode = false}) async {
    if (_opening) return;
    setState(() => _opening = true);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StoryEditorScreen(photos: photos, video: video, textMode: textMode),
        fullscreenDialog: true,
      ),
    );
    if (mounted) setState(() => _opening = false);
  }

  /// A video story: the site takes it by its own direct route (mint, PUT, confirm) and publishes it
  /// under `videos`, which is a different path from a picture's.
  Future<void> _pickVideo() async {
    final f = await _picker.pickVideo(source: ImageSource.gallery, maxDuration: const Duration(seconds: 60));
    if (f == null) return;
    await _openEditor(video: File(f.path));
  }

  Future<void> _pickFromGallery() async {
    final files = await _picker.pickMultiImage();
    if (files.isEmpty) return;
    await _openEditor(photos: files.map((f) => File(f.path)).toList());
  }

  Future<void> _captureCamera() async {
    final file = await _picker.pickImage(source: ImageSource.camera);
    if (file == null) return;
    await _openEditor(photos: [File(file.path)]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF18191A),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                const Spacer(),
                Text(
                  tr('Create story'),
                  style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                const SizedBox(width: 48),
              ],
            ),
            const SizedBox(height: 16),
            /* mode cards */
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  _ModeCard(
                    icon: Icons.text_fields,
                    label: tr('Text'),
                    colors: const [Color(0xFF7B4DFF), Color(0xFF3F2B96)],
                    onTap: () => _openEditor(textMode: true),
                  ),
                  const SizedBox(width: 12),
                  _ModeCard(
                    icon: Icons.photo_library,
                    label: tr('Photo'),
                    colors: const [Color(0xFF00C853), Color(0xFF005921)],
                    onTap: _pickFromGallery,
                  ),
                  const SizedBox(width: 12),
                  _ModeCard(
                    icon: Icons.videocam,
                    label: tr('Video'),
                    colors: const [Color(0xFFE1306C), Color(0xFF833AB4)],
                    onTap: _pickVideo,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            /* camera + gallery */
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: _ActionTile(
                      icon: Icons.photo_camera,
                      label: tr('Camera'),
                      onTap: _captureCamera,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _ActionTile(
                      icon: Icons.photo,
                      label: tr('Gallery'),
                      onTap: _pickFromGallery,
                    ),
                  ),
                ],
              ),
            ),
            if (_opening)
              const Expanded(child: Center(child: CircularProgressIndicator())),
          ],
        ),
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final List<Color> colors;
  final VoidCallback onTap;

  const _ModeCard({required this.icon, required this.label, required this.colors, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 150,
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white, size: 34),
              const SizedBox(height: 8),
              Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ActionTile({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF242526),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Column(
            children: [
              Icon(icon, color: Colors.white, size: 28),
              const SizedBox(height: 6),
              Text(label, style: const TextStyle(color: Colors.white70)),
            ],
          ),
        ),
      ),
    );
  }
}
