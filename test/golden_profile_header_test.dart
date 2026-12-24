import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/profile_screen.dart';

import 'support/app_fonts.dart';

import 'support/highlights_stub.dart';

/// The profile header as it actually lays out on a narrow phone: the name with both badges beside
/// it, the username on its own line under it, and every action in one row that scrolls instead of
/// wrapping into a block.
void main() {
  setUpAll(loadAppFonts);

  setUp(() => stubHighlights());

  // skipped: needs a device check before the golden is regenerated
  testWidgets('profile header, 360 x 800', skip: true, (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    final profile = <String, dynamic>{
      'user_id': 9,
      'user_name': 'mahmoud_ali_alsorori',
      'user_fullname': 'محمود علي السروري',
      'user_verified': true,
      'user_family': true,
      'user_picture': '',
      'user_cover': '',
      'friends_count': 12,
      'followers_count': 3,
      'friendship': 'add',
      'following': 'follow',
      'user_biography': 'صاحب الموقع',
    };

    await t.pumpWidget(ProviderScope(
      overrides: [
        profileProvider.overrideWith(
            (ref, u) async => {'profile': profile, 'posts': [], 'has_more': false})
      ],
      child: const MaterialApp(home: ProfileScreen(username: 'x')),
    ));
    await t.pumpAndSettle();

    expect(find.byKey(const ValueKey('profile_username')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile_badge_tap')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-actions-row')), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/profile_header_360.png'));
  });
}
