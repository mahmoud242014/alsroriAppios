import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';
import 'package:alsrori_app/widgets/ad_card.dart';

/// Avatars are small, but a photo behind one can be huge: without a decode cap the
/// engine decodes the full image for a 40px circle. Every avatar provider carries a
/// maxWidth so the decode happens at avatar size.
class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'user_id': '1',
        'user_fullname': 'Me',
        'user_picture': 'https://example.com/me.jpg',
      };
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('the feed composer avatar decodes at avatar size', (t) async {
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(ProviderScope(
        overrides: [userProvider.overrideWith(_U.new)],
        child: const MaterialApp(home: Scaffold(body: PostComposerBar())),
      ));
      await t.pump();
      final avatars = t.widgetList<CircleAvatar>(find.byType(CircleAvatar)).toList();
      expect(avatars, isNotEmpty);
      final provider = avatars.first.backgroundImage;
      expect(provider, isA<CachedNetworkImageProvider>());
      expect((provider as CachedNetworkImageProvider).maxWidth, 192,
          reason: 'an uncapped avatar decodes the whole photo for a 40px circle');
    });
  });

  testWidgets('the ad card advertiser avatar decodes at avatar size', (t) async {
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: AdCard(ad: {
            'campaign_id': 3,
            'advertiser_name': 'Shop',
            'advertiser_picture': 'https://example.com/shop.jpg',
            'title': 'Ad',
          }),
        ),
      ));
      await t.pump();
      final provider =
          t.widget<CircleAvatar>(find.byType(CircleAvatar).first).backgroundImage;
      expect(provider, isA<CachedNetworkImageProvider>());
      expect((provider as CachedNetworkImageProvider).maxWidth, 192);
    });
  });
}
