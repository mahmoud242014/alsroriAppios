import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/story_viewer_screen.dart';
import 'package:alsrori_app/widgets/full_screen_ad.dart';

Map mine(List<int> ids) => {
      'name': 'Me',
      'photo': 'https://example.com/avatar.jpg',
      'is_me': true,
      'items': [
        for (final i in ids)
          {
            'type': 'photo',
            'src': 'https://example.com/$i.jpg',
            'linkText': 'cap $i',
            'media_id': i
          }
      ],
    };

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    ByteData tj(List<int> b) => ByteData.sublistView(Uint8List.fromList(b));
    await (FontLoader('Tajawal')
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Regular.ttf')
              .readAsBytes()
              .then(tj))
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Bold.ttf')
              .readAsBytes()
              .then(tj)))
        .load();
    final mi =
        '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    await (FontLoader('MaterialIcons')
          ..addFont(File(mi).readAsBytes().then(tj)))
        .load();
  });

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  test('isAdsFreeUser reads ads_free (bool/1/"1") and not absent', () {
    expect(isAdsFreeUser({'ads_free': true}), true);
    expect(isAdsFreeUser({'ads_free': 1}), true);
    expect(isAdsFreeUser({'ads_free': '1'}), true);
    expect(isAdsFreeUser({'ads_free': false}), false);
    expect(isAdsFreeUser({'ads_free': null}), false);
    expect(isAdsFreeUser({}), false);
  });

  Widget app(Widget home,
          {List<Map> ads = const [], Locale loc = const Locale('ar', 'SA')}) =>
      ProviderScope(
        overrides: [storiesAdsProvider.overrideWithValue(ads)],
        child: EasyLocalization(
          supportedLocales: const [Locale('ar', 'SA')],
          path: 'assets/translations',
          fallbackLocale: const Locale('ar', 'SA'),
          startLocale: loc,
          child: Builder(
              builder: (context) => MaterialApp(
                    locale: context.locale,
                    supportedLocales: context.supportedLocales,
                    localizationsDelegates: context.localizationDelegates,
                    theme: ThemeData(fontFamily: 'Tajawal'),
                    home: home,
                  )),
        ),
      );

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets(
      'own story: delete asks first, calls the API with the media id, drops only that item; failure keeps it; other people have no delete',
      (t) async {
    t.view.physicalSize = const Size(960, 1700);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final calls = <int>[];
    var status = 500;
    storyDeleteApi = (id) async {
      calls.add(id);
      return {
        'statusCode': status,
        'body': status == 200 ? {'status': 'success', 'data': {'deleted': true, 'media_id': id}} : {}
      };
    };
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(app(StoryViewerScreen(initialGroup: 0, groups: [
        mine([11, 12])
      ])));
      // translations load over real async file I/O; give it real time before pumping
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await settle(t);
      expect(find.text('cap 11'), findsOneWidget);
      // cancel: nothing is sent
      await t.tap(find.byKey(const Key('story_delete')));
      await settle(t);
      await t.tap(find.byKey(const Key('story_delete_cancel')));
      await settle(t);
      expect(calls, isEmpty);
      // server refuses: item stays, no crash
      await t.tap(find.byKey(const Key('story_delete')));
      await settle(t);
      await t.tap(find.byKey(const Key('story_delete_confirm')));
      await settle(t);
      expect(calls, [11]);
      expect(find.text('cap 11'), findsOneWidget);
      // success: item 11 gone, item 12 shown
      status = 200;
      await t.tap(find.byKey(const Key('story_delete')));
      await settle(t);
      await t.tap(find.byKey(const Key('story_delete_confirm')));
      await settle(t);
      expect(calls, [11, 11]);
      expect(find.text('cap 11'), findsNothing);
      expect(find.text('cap 12'), findsOneWidget);
      await t.pumpWidget(app(const SizedBox()));
      await t.pump(const Duration(seconds: 6));
      // someone else's story: no delete control
      final other = mine([21]);
      other['is_me'] = false;
      await t
          .pumpWidget(app(StoryViewerScreen(initialGroup: 0, groups: [other])));
      await settle(t);
      expect(find.byKey(const Key('story_delete')), findsNothing);
      await t.pumpWidget(app(const SizedBox()));
      await t.pump(const Duration(seconds: 6));
    });
  });
}
