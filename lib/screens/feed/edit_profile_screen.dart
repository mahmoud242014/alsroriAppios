import 'package:easy_localization/easy_localization.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../utilities/functions.dart';
import '../settings/account_details_screen.dart';
import 'crop_screen.dart';
import 'profile_basic_edit_screen.dart';

/// Edits the viewer's own work, location, education and social links through
/// POST feed/profile/edit (one section per save). Name, birthdate, biography,
/// email, phone and password are NOT editable here yet. Photo/cover go through data/upload (unverified on device).
class EditProfileScreen extends StatefulWidget {
  /// `editable` object from feed/profile (own profile only).
  final Map<String, dynamic> editable;
  const EditProfileScreen({super.key, required this.editable});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

const _labels = <String, List<List<String>>>{
  'bio': [
    ['biography', 'Bio'],
  ],
  'work': [
    ['work_title', 'Work title'],
    ['work_place', 'Work place'],
    ['work_url', 'Work website'],
  ],
  'location': [
    ['city', 'Current city'],
    ['hometown', 'Hometown'],
  ],
  'education': [
    ['edu_major', 'Major'],
    ['edu_school', 'School'],
    ['edu_class', 'Class'],
  ],
  'social': [
    ['facebook', 'Facebook URL'],
    ['twitter', 'Twitter URL'],
    ['youtube', 'YouTube URL'],
    ['instagram', 'Instagram URL'],
    ['twitch', 'Twitch URL'],
    ['linkedin', 'LinkedIn URL'],
    ['vkontakte', 'VK URL'],
  ],
};
const _titles = {'bio': 'About you', 'work': 'Work', 'location': 'Location', 'education': 'Education', 'social': 'Social links'};

class _EditProfileScreenState extends State<EditProfileScreen> {
  final Map<String, TextEditingController> _c = {};
  final Set<String> _saving = {};
  final Set<String> _saved = {};
  String? _photoBusy;
  final Set<String> _photoDone = {};

  /// Uploads through the site's own data/upload handler: the handler itself sets the
  /// profile picture / cover and records the profile-picture post, exactly like the website.
  Future<void> _changePhoto(String handle) async {
    if (_photoBusy != null) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.camera_alt_rounded), title: Text(tr('Camera')), onTap: () => Navigator.pop(c, ImageSource.camera)),
          ListTile(leading: const Icon(Icons.photo_library_rounded), title: Text(tr('Gallery')), onTap: () => Navigator.pop(c, ImageSource.gallery)),
        ]),
      ),
    );
    if (source == null || !mounted) return;
    final picked = await ImagePicker().pickImage(source: source);
    if (picked == null || !mounted) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    final isAvatar = handle == 'picture-user';
    /* cover ratio follows the site's minimum cover size (1296x360) */
    final cropped = await Navigator.push<Uint8List>(
      context,
      MaterialPageRoute(builder: (_) => CropScreen(image: bytes, aspectRatio: isAvatar ? 1 : 1296 / 360, circle: isAvatar)),
    );
    if (cropped == null || !mounted) return;
    final tooSmall = cropMinimumError(await decodedImageSize(cropped), avatar: isAvatar);
    if (tooSmall != null) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(tooSmall)));
      }
      return;
    }
    if (!isAvatar) {
      final cs = await decodedImageSize(cropped);
      if ((cs.width < 1296 || cs.height < 360) && mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(tr('This cover is smaller than 1296 x 360 pixels. The site may refuse it.'))));
      }
    }
    final isPng = cropped.length > 4 && cropped[0] == 0x89 && cropped[1] == 0x50;
    final file = File('${Directory.systemTemp.path}/crop_${DateTime.now().millisecondsSinceEpoch}.${isPng ? 'png' : 'jpg'}');
    String? stored;
    try {
      await file.writeAsBytes(cropped);
      stored = await uploadImage(
        context: context,
        file: XFile(file.path),
        handle: handle,
        multiple: false,
        setUploadingState: (b) {
          if (mounted) setState(() => _photoBusy = b ? handle : null);
        },
      );
    } finally {
      if (await file.exists()) await file.delete();
    }
    if (!mounted) return;
    setState(() => _photoBusy = null);
    if (stored != null && stored.toString().isNotEmpty) {
      setState(() => _photoDone.add(handle));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('Photo updated. Reopen your profile to see it.'))));
    }
  }

  @override
  void initState() {
    super.initState();
    _labels.forEach((section, fields) {
      final cur = widget.editable[section] is Map ? Map.from(widget.editable[section] as Map) : {};
      for (final f in fields) {
        _c['$section.${f[0]}'] = TextEditingController(text: (cur[f[0]] ?? '').toString());
      }
    });
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save(String section) async {
    if (_saving.contains(section)) return;
    setState(() {
      _saving.add(section);
      _saved.remove(section);
    });
    String? error;
    try {
      final r = await sendAPIRequest('feed/profile/edit', method: 'POST', body: {
        'section': section,
        'fields': {for (final f in _labels[section]!) f[0]: _c['$section.${f[0]}']!.text},
      });
      if (r['statusCode'] != 200) {
        final b = r['body'];
        error = (b is Map ? (b['message'] ?? b['error']) : null)?.toString() ?? tr('Could not save');
      }
    } catch (_) {
      error = tr('Could not save');
    }
    if (!mounted) return;
    setState(() {
      _saving.remove(section);
      if (error == null) _saved.add(section);
    });
    if (error != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error), action: SnackBarAction(label: tr('Retry'), onPressed: () => _save(section))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Edit profile'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        ListTile(
          key: const ValueKey('ep-basic'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.badge_outlined),
          title: Text(tr('Basic info')),
          subtitle: Text(tr('Name, gender, country, birthday, relationship, website and custom fields')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfileBasicEditScreen())),
        ),
        for (final h in const [['picture-user', 'Change profile photo', Icons.account_circle_outlined], ['cover-user', 'Change cover photo', Icons.panorama_outlined]])
          ListTile(
            key: ValueKey('ep-${h[0]}'),
            contentPadding: EdgeInsets.zero,
            leading: _photoBusy == h[0]
                ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(h[2] as IconData),
            title: Text(tr(h[1] as String)),
            trailing: _photoDone.contains(h[0]) ? const Icon(Icons.check, color: Colors.green) : const Icon(Icons.chevron_right),
            onTap: () => _changePhoto(h[0] as String),
          ),
        const SizedBox(height: 12),
        for (final section in _labels.keys.where((k) => k != 'bio' || widget.editable['bio'] is Map)) ...[
          Text(tr(_titles[section]!), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final f in _labels[section]!)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TextField(
                key: ValueKey('ep-$section-${f[0]}'),
                controller: _c['$section.${f[0]}'],
                maxLines: section == 'bio' ? 4 : 1,
                keyboardType: section == 'social' || f[0] == 'work_url' ? TextInputType.url : TextInputType.text,
                decoration: InputDecoration(labelText: tr(f[1]), border: const OutlineInputBorder()),
                onChanged: (_) => setState(() => _saved.remove(section)),
              ),
            ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton(
              key: ValueKey('ep-save-$section'),
              onPressed: _saving.contains(section) ? null : () => _save(section),
              child: _saving.contains(section)
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(_saved.contains(section) ? tr('Saved') : tr('Save')),
            ),
          ),
          const SizedBox(height: 24),
        ],
        /* no hand-off: the account's own settings screen is one tap away and saves the same route
           the site's page posts to */
        Center(
          child: TextButton.icon(
            key: const Key('ep_account_settings'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const AccountDetailsScreen())),
            icon: const Icon(Icons.badge_outlined, size: 18),
            label: Text(tr('Account settings')),
          ),
        ),
      ]),
    );
  }
}
