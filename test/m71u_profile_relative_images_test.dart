import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/profile_screen.dart';
import 'package:alsrori_app/utilities/functions.dart';
import 'package:alsrori_app/widgets/photo_gallery.dart';
import 'support/highlights_stub.dart';

/// The site answers some accounts with a bare path instead of a full address. The cover and
/// the avatar still have to draw, and tapping them has to open the picture itself.
const _px =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==';

/// No `_full` keys here: exactly what his own account sends.
Map<String, dynamic> relativePayload() => {
      'user_id': 9,
      'user_name': 'mahmoud',
      'user_fullname': 'Mahmoud Ali',
      'is_me': 1,
      'user_cover': 'content/uploads/covers/cover_thumb.png',
      'user_picture': 'content/uploads/users/avatar_thumb.png',
    };

Future<void> pumpProfile(WidgetTester t, Map<String, dynamic> profile) async {
  t.view.physicalSize = const Size(900, 2600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  final img = MemoryImage(base64Decode(_px));
  await t.pumpWidget(ProviderScope(
    overrides: [
      profileProvider.overrideWith(
          (ref, u) async => {'profile': profile, 'posts': [], 'has_more': false})
    ],
    child: MaterialApp(
        home: ProfileScreen(username: 'x', imageProvider: (_) => img)),
  ));
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

List<String> viewerUrls(WidgetTester t) =>
    t.widget<PhotoGalleryScreen>(find.byType(PhotoGalleryScreen)).urls;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    stubHighlights();
  });

  test('a bare path is resolved against the site, a full address is left alone', () {
    expect(absoluteImageUrl('content/uploads/covers/c.png'),
        'https://alsrori.com/content/uploads/covers/c.png');
    expect(absoluteImageUrl('/content/uploads/covers/c.png'),
        'https://alsrori.com/content/uploads/covers/c.png');
    expect(absoluteImageUrl('https://alsrori.com/a.png'), 'https://alsrori.com/a.png');
    expect(absoluteImageUrl('  '), '');
    expect(absoluteImageUrl('ftp://example.com/a.png'), '',
        reason: 'nothing but http(s) reaches an image loader');
    expect(imageToOpen('content/uploads/a.png'),
        'https://alsrori.com/content/uploads/a.png');
  });

  testWidgets('the cover opens even when the site gave a bare path', (t) async {
    await mockNetworkImagesFor(() async {
      await pumpProfile(t, relativePayload());
      await t.tap(find.byKey(const ValueKey('profile-cover-tap')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
    });
    expect(viewerUrls(t), ['https://alsrori.com/content/uploads/covers/cover_thumb.png']);
  });

  testWidgets('the avatar opens even when the site gave a bare path', (t) async {
    await mockNetworkImagesFor(() async {
      await pumpProfile(t, relativePayload());
      await t.tap(find.byKey(const ValueKey('profile-avatar-tap')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
    });
    expect(viewerUrls(t), ['https://alsrori.com/content/uploads/users/avatar_thumb.png']);
  });
}
