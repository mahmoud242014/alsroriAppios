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
import 'package:alsrori_app/widgets/story_reply_box.dart';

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


  late dynamic savedReply, savedStatus, savedReact, savedTimeout;
  setUp(() {
    savedReply = storyReplyApi;
    savedStatus = moneyStatusFetcher;
    savedTimeout = storyReplyTimeout;
    moneyStatusFetcher = (p) async => {'statusCode': 200, 'body': {'data': {'story_reply_app_enabled': 1}}};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });
  tearDown(() {
    storyReplyApi = savedReply;
    moneyStatusFetcher = savedStatus;
    storyReplyTimeout = savedTimeout;
  });

  Widget app(Widget home) => ProviderScope(
        key: UniqueKey(),
        overrides: [storiesAdsProvider.overrideWithValue(const [])],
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
                    home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: home)),
                  )),
        ),
      );

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpBox(WidgetTester t) async {
    t.view.physicalSize = const Size(960, 1700);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(const StoryReplyBox(mediaId: 7, storyId: 3)));
    for (var i = 0; i < 20 && find.byType(StoryReplyBox).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await t.pump();
    }
    await settle(t);
  }

  Future<void> typeAndSend(WidgetTester t, String s) async {
    await t.enterText(find.byKey(const Key('story_reply_field')), s);
    await t.pump(const Duration(seconds: 6));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('story_reply_send')));
    await settle(t);
  }

  Map<String, dynamic> ok() => {'statusCode': 200, 'body': {'status': 'success', 'data': {'conversation_id': 1}}};

  Future<void> step0(WidgetTester t) async {
    moneyStatusFetcher = (p) async => {'statusCode': 200, 'body': {'data': {'story_reply_app_enabled': 0}}};
    await pumpBox(t);
    expect(find.byKey(const Key('story_reply_box')), findsNothing);
    moneyStatusFetcher = (p) async => throw Exception('offline');
    await pumpBox(t);
    expect(find.byKey(const Key('story_reply_box')), findsNothing);
  }

  Future<void> step1(WidgetTester t) async {
    final calls = <Map<String, dynamic>>[];
    storyReplyApi = (b) async {
      calls.add(b);
      return ok();
    };
    await pumpBox(t);
    expect(find.byKey(const Key('story_reply_box')), findsOneWidget);
    await typeAndSend(t, '  hello  ');
    expect(calls.length, 1);
    expect(calls[0]['message'], 'hello');
    expect(calls[0]['media_id'], 7);
    expect(calls[0].containsKey('story_id'), false);
    expect(RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(calls[0]['event_id']), true);
    expect(t.widget<TextField>(find.byKey(const Key('story_reply_field'))).controller!.text, '');
  }

  Future<void> step2(WidgetTester t) async {
    var n = 0;
    storyReplyApi = (b) async {
      n++;
      return ok();
    };
    await pumpBox(t);
    await typeAndSend(t, '   ');
    expect(n, 0);
  }

  Future<void> step3(WidgetTester t) async {
    storyReplyApi = (b) async => {'statusCode': 400, 'body': {'status': 'error', 'message': 'You cannot send a message to yourself'}};
    await pumpBox(t);
    await typeAndSend(t, 'hi');
    expect(find.text('You cannot send a message to yourself'), findsOneWidget);
    expect(t.widget<TextField>(find.byKey(const Key('story_reply_field'))).controller!.text, 'hi');
  }

  Future<void> step4(WidgetTester t) async {
    final calls = <Map<String, dynamic>>[];
    var fail = true;
    storyReplyApi = (b) async {
      calls.add(b);
      if (fail) return {'statusCode': 500, 'body': 'oops'};
      return ok();
    };
    await pumpBox(t);
    await typeAndSend(t, 'hi');
    await t.pump(const Duration(seconds: 30));
    await t.pump(const Duration(seconds: 1));
    expect(calls.length, 1, reason: 'no automatic resend');
    expect(t.widget<TextField>(find.byKey(const Key('story_reply_field'))).controller!.text, 'hi');
    await t.pump(const Duration(seconds: 6));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('story_reply_send')));
    await settle(t);
    expect(calls.length, 2);
    expect(calls[1]['event_id'], calls[0]['event_id'], reason: 'same text, same event id');
    await t.enterText(find.byKey(const Key('story_reply_field')), 'hi there');
    await t.pump(const Duration(seconds: 6));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('story_reply_send')));
    await settle(t);
    expect(calls[2]['event_id'] == calls[0]['event_id'], false, reason: 'edited text is a new message');
    fail = false;
    await t.pump(const Duration(seconds: 6));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('story_reply_send')));
    await settle(t);
    expect(calls[3]['event_id'], calls[2]['event_id']);
    expect(t.widget<TextField>(find.byKey(const Key('story_reply_field'))).controller!.text, '');
  }

  testWidgets('story reply box', (t) async {
    final steps = [step0, step1, step2, step3, step4];
    for (final st in steps) {
      /* fresh handlers for each step */
      storyReplyApi = savedReply;
      moneyStatusFetcher = (p) async => {'statusCode': 200, 'body': {'data': {'story_reply_app_enabled': 1}}};
      storyReplyTimeout = savedTimeout;
      await st(t);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 11));
    }
  });
}
