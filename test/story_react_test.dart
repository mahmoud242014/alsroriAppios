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
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;

Map mine(List<int> ids, {bool me = true}) => {
      'name': 'Me',
      'photo': 'https://example.com/avatar.jpg',
      'is_me': me,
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

  late dynamic saved;
  setUp(() {
    saved = storyReactor;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  Widget app(Widget home,
          {List<Map> ads = const [], Locale loc = const Locale('ar', 'SA')}) =>
      ProviderScope(
        key: UniqueKey(),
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

  tearDown(() => storyReactor = saved);

  var opened = false;
  Future<void> open(WidgetTester t, Map g) async {
    t.view.physicalSize = const Size(960, 1700);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(StoryViewerScreen(initialGroup: 0, groups: [g])));
    if (!opened) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      opened = true;
    }
    await settle(t);
    expect(find.textContaining('cap '), findsOneWidget);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(app(const SizedBox()));
    await t.pump(const Duration(seconds: 11));
  }

  Future<void> case0(WidgetTester t) async {
    await mockNetworkImagesFor(() async {
      final savedStatus = moneyStatusFetcher;
      moneyStatusFetcher = (p) async => {'statusCode': 200, 'body': {'data': {'story_reply_app_enabled': 1}}};
      await open(t, mine([31], me: false));
      for (final r in storyReactionTypes) {
        expect(find.byKey(Key('story_react_$r')), findsOneWidget);
      }
      expect(find.byKey(const Key('story_message_pill')), findsOneWidget,
          reason: 'reply pill on someone else\'s story');
      await close(t);
      await open(t, mine([32]));
      expect(find.byKey(const Key('story_react_like')), findsNothing);
      expect(find.byKey(const Key('story_message_pill')), findsNothing, reason: 'no reply pill on my own story');
      moneyStatusFetcher = savedStatus;
      await close(t);
    });
  }
  Future<void> case1(WidgetTester t) async {
    final calls = <Map<String, dynamic>>[];
    storyReactor = (p, body) async {
      calls.add(body);
      return {'statusCode': 200, 'body': {'status': 'success'}};
    };
    await mockNetworkImagesFor(() async {
      await open(t, mine([41], me: false));
      expect(find.byKey(const Key('story_react_picked_love')), findsNothing);
      await t.tap(find.byKey(const Key('story_react_love')));
      await settle(t);
      expect(calls.length, 1);
      expect(calls.single['media_id'], 41);
      expect(calls.single['reaction'], 'love');
      expect(find.byKey(const Key('story_react_picked_love')), findsOneWidget);
      await close(t);
    });
  }
  Future<void> case2(WidgetTester t) async {
    var n = 0;
    var throwIt = false;
    storyReactor = (p, body) async {
      n++;
      if (throwIt) throw Exception('offline');
      return {'statusCode': 400, 'body': {'status': 'error', 'message': 'Story not found'}};
    };
    await mockNetworkImagesFor(() async {
      await open(t, mine([51], me: false));
      await t.ensureVisible(find.byKey(const Key('story_react_wow')));
      await t.pump();
      await t.tap(find.byKey(const Key('story_react_wow')));
      await settle(t);
      expect(find.text('Story not found'), findsOneWidget);
      expect(find.byKey(const Key('story_react_picked_wow')), findsNothing);
      expect(n, 1);
      throwIt = true;
      ScaffoldMessenger.of(t.element(find.byType(Scaffold).first)).hideCurrentSnackBar();
      await settle(t);
      await t.ensureVisible(find.byKey(const Key('story_react_sad')));
      await t.pump();
      await t.tap(find.byKey(const Key('story_react_sad')));
      await settle(t);
      await t.pump(const Duration(seconds: 6));
      expect(find.byKey(const Key('story_react_picked_sad')), findsNothing);
      expect(n, 2);
      await close(t);
    });
  }
  testWidgets('story reactions: bar visibility, success pick, 400 and unknown outcome', (t) async {
    // one test body: per-file widget-test isolation here blanks later pages (cause not isolated)
    await case0(t);
    await case1(t);
    await case2(t);
  });
}
