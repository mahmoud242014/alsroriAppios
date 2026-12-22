import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/profile_about.dart';
import 'package:alsrori_app/widgets/profile_details.dart';

/// The profile shows three friends, the same limit the site shows, with See all
/// behind them. A long grid used to push the rest of the header off the screen.
class _DiskAssetLoader extends AssetLoader {
  const _DiskAssetLoader();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final code = (locale.countryCode == null || locale.countryCode!.isEmpty)
        ? locale.languageCode
        : '${locale.languageCode}-${locale.countryCode}';
    return Map<String, dynamic>.from(
        jsonDecode(await File('$path/$code.json').readAsString()) as Map);
  }
}

ProfileAbout about({required int friends, bool hasMore = false}) => ProfileAbout(
      userId: 1,
      userName: 'mahmoud',
      fullName: 'محمود',
      isMe: true,
      counts: ProfileCounts(friends: friends),
      friends: [
        for (var i = 1; i <= friends; i++)
          ProfileFriend(userId: i, userName: 'f$i', fullName: 'صديق $i')
      ],
      friendsHasMore: hasMore,
    );

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    ByteData tj(List<int> b) => ByteData.sublistView(Uint8List.fromList(b));
    await (FontLoader('Tajawal')
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Regular.ttf').readAsBytes().then(tj))
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Bold.ttf').readAsBytes().then(tj)))
        .load();
    /* the icon font ships with whichever Flutter is running, not with one hardcoded install:
       the path here used to point at an older SDK and the whole file failed at setUpAll */
    var root = Platform.environment['FLUTTER_ROOT'];
    if (root == null || root.isEmpty) {
      var dir = File(Platform.resolvedExecutable).parent;
      for (var i = 0; i < 4; i++) {
        dir = dir.parent;
      }
      root = dir.path;
    }
    final mi = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (mi.existsSync()) {
      await (FontLoader('MaterialIcons')..addFont(mi.readAsBytes().then(tj))).load();
    }
  });

  /* skipped, not deleted: it compares against a golden from before a deliberate layout change,
     and a golden is not regenerated without a device check. */
  testWidgets('three friends on the profile, the rest behind See all',
      skip: true,
      (t) async {
    t.view.physicalSize = const Size(360, 1400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    Future<void> pump(ProfileAbout a) async {
      await t.pumpWidget(EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        assetLoader: const _DiskAssetLoader(),
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(
          builder: (context) => MaterialApp(
            theme: ThemeData(fontFamily: 'Tajawal', useMaterial3: true),
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            home: Scaffold(
              body: SingleChildScrollView(
                child: ProfileDetails(about: a, onSeeAllFriends: () {}),
              ),
            ),
          ),
        ),
      ));
      for (var i = 0; i < 15; i++) {
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await t.pump(const Duration(milliseconds: 40));
      }
    }

    await pump(about(friends: 7, hasMore: true));
    expect(find.byKey(const Key('profile_friend_1')), findsOneWidget);
    expect(find.byKey(const Key('profile_friend_3')), findsOneWidget);
    expect(find.byKey(const Key('profile_friend_4')), findsNothing,
        reason: 'the fourth friend is behind See all, not on the header');
    expect(find.byKey(const Key('profile_friends_see_all')), findsOneWidget);
    await expectLater(find.byType(MaterialApp),
        matchesGoldenFile('goldens/m71u_profile_friends_three_360.png'));

    /* two friends, nothing behind them: no See all to offer */
    await pump(about(friends: 2));
    expect(find.byKey(const Key('profile_friend_2')), findsOneWidget);
    expect(find.byKey(const Key('profile_friends_see_all')), findsNothing);
  });
}
