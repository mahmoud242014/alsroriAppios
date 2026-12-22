import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/profile_screen.dart';
import 'package:alsrori_app/utilities/profile_about.dart';
import 'package:alsrori_app/widgets/photo_gallery.dart';
import 'support/highlights_stub.dart';

/// A 1x1 transparent PNG: the viewer draws it instead of going to the network.
const _px =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==';

/// The profile payload as the site answers it: the header draws the resized copy and the
/// `<key>_full` address is the original the viewer should open.
Map<String, dynamic> payload({bool fulls = true, bool cover = true, bool avatar = true}) => {
      'user_id': 9,
      'user_name': 'mahmoud',
      'user_fullname': 'Mahmoud Ali',
      'is_me': 1,
      'user_cover': cover
          ? 'https://alsrori.com/content/uploads/covers/cover_thumb.png'
          : '',
      if (fulls && cover)
        'user_cover_full':
            'https://alsrori.com/content/uploads/covers/cover_full.png',
      'user_picture': avatar
          ? 'https://alsrori.com/content/uploads/users/avatar_thumb.png'
          : '',
      if (fulls && avatar)
        'user_picture_full':
            'https://alsrori.com/content/uploads/users/avatar_full.png',
    };

Future<void> pumpProfile(WidgetTester t, Map<String, dynamic> profile) async {
  /* a tall viewport so the header, tabs and the avatar that hangs below the cover are laid out */
  t.view.physicalSize = const Size(900, 2600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  final img = MemoryImage(base64Decode(_px));
  await t.pumpWidget(ProviderScope(
    overrides: [
      profileProvider.overrideWith((ref, u) async =>
          {'profile': profile, 'posts': [], 'has_more': false})
    ],
    child: MaterialApp(
        home: ProfileScreen(username: 'x', imageProvider: (_) => img)),
  ));
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

Future<void> tapAndSettle(WidgetTester t, Finder target) async {
  await t.tap(target);
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

List<String> viewerUrls(WidgetTester t) =>
    t.widget<PhotoGalleryScreen>(find.byType(PhotoGalleryScreen)).urls;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    stubHighlights();
    /* the viewer would otherwise fetch the real address in a test process */
    photoGalleryImageProvider = (_) => MemoryImage(base64Decode(_px));
    profileAboutApi = (path, {Map<String, String>? query}) async => {
          'statusCode': 200,
          'body': {'status': 'success', 'data': {}}
        };
  });

  tearDown(() => photoGalleryImageProvider = null);

  testWidgets('tapping the cover opens the full-screen viewer with the original cover',
      (t) async {
    await pumpProfile(t, payload());
    expect(find.byType(PhotoGalleryScreen), findsNothing);

    await tapAndSettle(t, find.byKey(const ValueKey('profile-cover-tap')));

    expect(find.byType(PhotoGalleryScreen), findsOneWidget);
    expect(viewerUrls(t), [
      'https://alsrori.com/content/uploads/covers/cover_full.png'
    ]);
  });

  testWidgets('tapping the avatar opens the full-screen viewer with the original picture',
      (t) async {
    await pumpProfile(t, payload());
    expect(find.byType(PhotoGalleryScreen), findsNothing);

    await tapAndSettle(t, find.byKey(const ValueKey('profile-avatar-tap')));

    expect(find.byType(PhotoGalleryScreen), findsOneWidget);
    expect(viewerUrls(t), [
      'https://alsrori.com/content/uploads/users/avatar_full.png'
    ]);
  });

  testWidgets('without a _full address the viewer opens the address the site sent',
      (t) async {
    await pumpProfile(t, payload(fulls: false));

    await tapAndSettle(t, find.byKey(const ValueKey('profile-cover-tap')));
    expect(viewerUrls(t), [
      'https://alsrori.com/content/uploads/covers/cover_thumb.png'
    ]);

    /* the viewer opens with a hero, and a tap that lands before it settles is swallowed: give it
       the time, then close. Proven by calling the button's own callback, which popped it at once. */
    await t.pump(const Duration(milliseconds: 600));
    await t.tap(find.byKey(const Key('gallery_close')));
    await t.pumpAndSettle();
    expect(find.byType(PhotoGalleryScreen), findsNothing);

    await tapAndSettle(t, find.byKey(const ValueKey('profile-avatar-tap')));
    expect(viewerUrls(t), [
      'https://alsrori.com/content/uploads/users/avatar_thumb.png'
    ]);
  });

  testWidgets('an empty cover is not a tap target', (t) async {
    await pumpProfile(t, payload(cover: false));

    /* the box is always laid out; what makes an empty cover untappable is the absent action */
    final coverTap = t.widget<GestureDetector>(find.byKey(const ValueKey('profile-cover-tap')));
    expect(coverTap.onTap, isNull);
    await tapAndSettle(t, find.byKey(const ValueKey('profile-avatar-tap')));
    expect(viewerUrls(t), [
      'https://alsrori.com/content/uploads/users/avatar_full.png'
    ]);
  });

  testWidgets('an empty avatar opens nothing, not the cover behind it', (t) async {
    await pumpProfile(t, payload(avatar: false));

    await tapAndSettle(t, find.byKey(const ValueKey('profile-avatar-tap')));

    expect(find.byType(PhotoGalleryScreen), findsNothing);
  });
}
