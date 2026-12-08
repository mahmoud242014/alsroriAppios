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
import 'package:alsrori_app/widgets/story_reply_box.dart' show storyReplyApi;

/* A sponsored story is a campaigns row, not a stories row: the reply goes to the campaign's owner
   and the site resolves them from campaign_id. The pill must send campaign_id as its own field,
   never the campaign id inside story_id, and it must not appear at all when the site switch is off. */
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

  /* One widget test per file: EasyLocalization builds its tree once per process. */
  testWidgets('ad story reply: campaign_id alone, and no pill when the switch is off', (t) async {
    final savedMoney = moneyStatusFetcher;
    final savedApi = storyReplyApi;
    var switchOn = true;
    moneyStatusFetcher = (p) async => {
          'statusCode': 200,
          'body': {
            'data': {'story_reply_app_enabled': switchOn ? 1 : 0}
          }
        };
    final sent = <Map<String, dynamic>>[];
    storyReplyApi = (body) async {
      sent.add(Map<String, dynamic>.from(body));
      return {
        'statusCode': 200,
        'body': {'status': 'success'}
      };
    };
    addTearDown(() {
      moneyStatusFetcher = savedMoney;
      storyReplyApi = savedApi;
    });
    t.view.physicalSize = const Size(960, 1700);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(app(StoryViewerScreen(initialGroup: 0, groups: [adGroup()])));
      await settle(t);
      expect(find.byKey(const Key('ad_story_reply')), findsOneWidget,
          reason: 'a sponsored story can be answered when the site allows replies');

      await t.tap(find.byKey(const Key('ad_story_reply')));
      await settle(t);
      expect(find.byKey(const Key('story_reply_sheet')), findsOneWidget);

      await t.enterText(find.byKey(const Key('story_reply_field')), 'مرحبا');
      await settle(t);
      await t.tap(find.byKey(const Key('story_reply_send')));
      await settle(t);
      expect(sent, hasLength(1));
      expect(sent.first['campaign_id'], 11, reason: 'the campaign travels as its own field');
      expect(sent.first.containsKey('story_id'), isFalse,
          reason: 'a campaign id in story_id is a not-found by design');
      expect(sent.first.containsKey('media_id'), isFalse);
      expect(sent.first['message'], 'مرحبا');
      expect((sent.first['event_id'] ?? '').toString().isNotEmpty, isTrue);

      /* the switch off: no pill at all, so nothing opens an empty sheet */
      switchOn = false;
      await t.pumpWidget(app(const SizedBox()));
      await settle(t);
      await t.pumpWidget(app(StoryViewerScreen(initialGroup: 0, groups: [adGroup()])));
      await settle(t);
      expect(find.byKey(const Key('ad_story_reply')), findsNothing);
      expect(find.byKey(const Key('ad_story_bar')), findsOneWidget);

      await t.pumpWidget(app(const SizedBox()));
      await t.pump(const Duration(seconds: 11));
    });
  });
}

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
