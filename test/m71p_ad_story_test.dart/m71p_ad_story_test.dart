import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/feed/money_gifts.dart' show moneyStatusFetcher;
import 'package:alsrori_app/screens/feed/story_viewer_screen.dart';

/* The site sends sponsored groups beside real ones. These fixtures copy that contract exactly:
   group is_ad/is_ads true, id ad_<campaign>, campaign_id, ad_title, ad_description, and a group
   story_id that is the CAMPAIGN id. The item carries is_ad true, id ad_media_<campaign>,
   story_id null, can_delete false, is_me false. A real story item has NO is_ad key at all. */
Map adGroup({String campaign = '11'}) => {
      'id': 'ad_$campaign',
      'is_ad': true,
      'is_ads': true,
      'campaign_id': campaign,
      'story_id': int.parse(campaign),
      'ad_title': 'عرض المتجر',
      'ad_description': 'خصم هذا الأسبوع',
      'name': 'متجر الصرورية',
      'photo': 'https://example.com/avatar.jpg',
      'is_me': false,
      'time': DateTime.now().toIso8601String(),
      'items': [
        {
          'id': 'ad_media_$campaign',
          'is_ad': true,
          'story_id': null,
          'media_id': 0,
          'can_delete': false,
          'is_me': false,
          'type': 'photo',
          'src': 'https://example.com/ad.jpg',
        }
      ],
    };

Map realGroup({int storyId = 3}) => {
      'id': storyId,
      'story_id': storyId,
      'name': 'A',
      'photo': 'https://example.com/avatar.jpg',
      'is_me': false,
      'time': DateTime.now().toIso8601String(),
      'items': [
        {'type': 'photo', 'src': 'https://example.com/story.jpg', 'media_id': 5},
      ],
    };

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
    final mi =
        '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    await (FontLoader('MaterialIcons')..addFont(File(mi).readAsBytes().then(tj))).load();
  });

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  Widget app(Widget child) => ProviderScope(
        overrides: [
          systemProvider.overrideWithValue({
            'chat_photos_enabled': '1',
            'chat_voice_notes_enabled': '1',
            'chat_typing_enabled': '0',
          })
        ],
        child: EasyLocalization(
          supportedLocales: const [Locale('ar', 'SA')],
          path: 'assets/translations',
          fallbackLocale: const Locale('ar', 'SA'),
          startLocale: const Locale('ar', 'SA'),
          child: Builder(
            builder: (context) => MaterialApp(
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              theme: ThemeData(fontFamily: 'Tajawal'),
              home: child,
            ),
          ),
        ),
      );

  /* One widget test for all three screens: EasyLocalization builds its tree once per process, so a
     second testWidgets in the same file pumps an empty app. Same pattern as story_dock_test. */
  testWidgets('ad stories: sponsored bar only, real stories unchanged, one switch', (t) async {
    final savedMoney = moneyStatusFetcher;
    moneyStatusFetcher = (p) async => {
          'statusCode': 200,
          'body': {
            'data': {'story_reply_app_enabled': 1}
          }
        };
    var reacts = 0;
    var deletes = 0;
    final savedReact = storyReactor;
    final savedDelete = storyDeleteApi;
    storyReactor = (p, b) async {
      reacts++;
      return {
        'statusCode': 200,
        'body': {'status': 'success'}
      };
    };
    storyDeleteApi = (id) async {
      deletes++;
      return {
        'statusCode': 200,
        'body': {'status': 'success'}
      };
    };
    addTearDown(() {
      moneyStatusFetcher = savedMoney;
      storyReactor = savedReact;
      storyDeleteApi = savedDelete;
      storyAdsEnabled = true;
    });
    t.view.physicalSize = const Size(960, 1700);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await mockNetworkImagesFor(() async {
      /* 1. an ad group: its own sponsored bar, none of the story chrome */
      await t.pumpWidget(app(StoryViewerScreen(initialGroup: 0, groups: [adGroup()])));
      await settle(t);
      expect(find.byKey(const Key('ad_story_bar')), findsOneWidget);
      expect(find.byKey(const Key('ad_story_badge')), findsOneWidget);
      expect(find.byKey(const Key('ad_story_title')), findsOneWidget);
      expect(find.text('عرض المتجر'), findsOneWidget);
      expect(find.byKey(const Key('story_header')), findsNothing,
          reason: 'no author header, so no "now" freshness label for an ad');
      expect(find.byKey(const Key('story_bottom_bar')), findsNothing,
          reason: 'no reply pill and no quick reactions');
      expect(find.byKey(const Key('story_message_pill')), findsNothing);
      expect(find.byKey(const Key('story_quick_reactions')), findsNothing);
      expect(find.byKey(const Key('story_delete')), findsNothing);
      expect(find.textContaining('Story not found'), findsNothing);

      /* tapping and dragging the ad must not reach any story route */
      await t.tapAt(t.getCenter(find.byKey(const Key('ad_story_bar'))));
      await settle(t);
      await t.drag(find.byKey(const Key('ad_story_bar')), const Offset(0, -260));
      await settle(t);
      expect(reacts, 0, reason: 'no feed/story/react for an ad id');
      expect(deletes, 0, reason: 'no feed/story/delete for an ad id');
      expect(find.textContaining('Story not found'), findsNothing);

      /* 2. a real story keeps its header, reply bar and reactions */
      await t.pumpWidget(app(StoryViewerScreen(initialGroup: 0, groups: [realGroup()])));
      await settle(t);
      expect(find.byKey(const Key('story_header')), findsOneWidget);
      expect(find.byKey(const Key('story_bottom_bar')), findsOneWidget);
      expect(find.byKey(const Key('story_quick_reactions')), findsOneWidget);
      expect(find.byKey(const Key('ad_story_bar')), findsNothing);

      /* 3. the switch off drops the ad group and leaves the real story untouched */
      storyAdsEnabled = false;
      await t.pumpWidget(app(StoryViewerScreen(initialGroup: 0, groups: [adGroup(), realGroup()])));
      await settle(t);
      expect(find.byKey(const Key('ad_story_bar')), findsNothing, reason: 'the ad group is dropped');
      expect(find.byKey(const Key('story_header')), findsOneWidget,
          reason: 'the real story is still there');

      await t.pumpWidget(app(const SizedBox()));
      await t.pump(const Duration(seconds: 11));
    });
  });

  test('the ad tests are keyed to == true, and a real item has no is_ad key', () {
    final ad = adGroup();
    final real = realGroup();
    expect(isAdStoryGroup(Map<String, dynamic>.from(ad)), isTrue);
    expect(isAdStoryGroup(Map<String, dynamic>.from(real)), isFalse,
        reason: 'a real group carries no is_ad key, so a falsy test would misfire on null');
    expect(isAdStoryItem(Map<String, dynamic>.from((ad['items'] as List).first as Map)), isTrue);
    expect(isAdStoryItem(Map<String, dynamic>.from((real['items'] as List).first as Map)), isFalse);
    /* a group without campaign_id still resolves its campaign from the group story_id */
    final noCampaign = Map<String, dynamic>.from(ad)..remove('campaign_id');
    expect(adCampaignForGroup([
      {'campaign_id': 11, 'url': 'https://example.com/p'}
    ], noCampaign)!['url'], 'https://example.com/p');
  });
}

/// Bounded pumps: story pages show an endless image spinner, so pumpAndSettle never ends.
Future<void> settle(WidgetTester t) async {
  await t.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
    dynamic ex;
    while ((ex = t.takeException()) != null) {
      final m = ex.toString();
      if (!m.contains('MissingPluginException') && !m.contains('Future<HttpClientRequest>')) throw ex;
    }
  }
}
