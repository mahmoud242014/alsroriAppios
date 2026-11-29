import 'dart:async';
import 'dart:convert';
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


class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

Map<String, dynamic> _err(int c, [String m = 'm']) => {'statusCode': c, 'body': {'status': 'error', 'message': m}};

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });
  setUp(() {
    storyDeleteTimeout = const Duration(seconds: 20);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  const unsure = 'Not confirmed as deleted. Check your story before deleting again.';
  const rejectedMsg = 'Could not delete the story. Try again.';
  const notFound = 'Story not found. It may already be deleted.';

  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(960, 1700);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [storiesAdsProvider.overrideWithValue(const [])],
      child: EasyLocalization(
        supportedLocales: const [Locale('en', 'US')],
        path: 'assets/translations',
        assetLoader: const _Disk(),
        fallbackLocale: const Locale('en', 'US'),
        startLocale: const Locale('en', 'US'),
        child: Builder(
            builder: (context) => MaterialApp(
                locale: context.locale,
                supportedLocales: context.supportedLocales,
                localizationsDelegates: context.localizationDelegates,
                home: StoryViewerScreen(initialGroup: 0, groups: [mine([11, 12])]))),
      ),
    ));
    for (var i = 0; i < 40 && find.byKey(const Key('story_delete')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> del(WidgetTester t) async {
    await t.tap(find.byKey(const Key('story_delete')));
    for (var i = 0; i < 6; i++) await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('story_delete_confirm')));
    for (var i = 0; i < 6; i++) await t.pump(const Duration(milliseconds: 100));
  }

  final cases = <String, (Future<Map<String, dynamic>> Function(int), String)>{
    '500 API': ((id) async => _err(500), unsure),
    '200 without data': ((id) async => {'statusCode': 200, 'body': {'status': 'success'}}, unsure),
    '200 deleted false': ((id) async => {'statusCode': 200, 'body': {'status': 'success', 'data': {'deleted': false, 'media_id': id}}}, unsure),
    '200 other media id': ((id) async => {'statusCode': 200, 'body': {'status': 'success', 'data': {'deleted': true, 'media_id': 99}}}, unsure),
    '200 valid data but no status success': ((id) async => {'statusCode': 200, 'body': {'data': {'deleted': true, 'media_id': id}}}, unsure),
    '200 non-map body': ((id) async => {'statusCode': 200, 'body': 'ok'}, unsure),
    '429 proxy': ((id) async => {'statusCode': 429, 'body': 'x'}, unsure),
    'exception': ((id) async => throw Exception('net'), unsure),
    '403 API': ((id) async => _err(403), rejectedMsg),
    '404 other error message': ((id) async => _err(404, 'Page not found'), unsure),
    '404 localized message': ((id) async => _err(404, 'القصة غير موجودة'), unsure),
    '404 no message': ((id) async => {'statusCode': 404, 'body': {'status': 'error'}}, unsure),
    '404 html body': ((id) async => {'statusCode': 404, 'body': '<html>Not Found</html>'}, unsure),
    '404 status not error': ((id) async => {'statusCode': 404, 'body': {'status': 'success', 'message': 'm'}}, unsure),
  };
  for (final e in cases.entries) {
    testWidgets('story delete ${e.key}: item stays, ${e.value.$2}', (t) async {
      storyDeleteApi = e.value.$1;
      await mockNetworkImagesFor(() async {
        await open(t);
        await del(t);
        expect(find.text(e.value.$2), findsOneWidget);
        expect(find.text('cap 11'), findsOneWidget);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 6));
      });
    });
  }

  testWidgets('story delete timeout is unknown and the item stays', (t) async {
    storyDeleteTimeout = const Duration(milliseconds: 100);
    storyDeleteApi = (id) => Completer<Map<String, dynamic>>().future;
    await mockNetworkImagesFor(() async {
      await open(t);
      await t.tap(find.byKey(const Key('story_delete')));
      for (var i = 0; i < 6; i++) await t.pump(const Duration(milliseconds: 100));
      await t.tap(find.byKey(const Key('story_delete_confirm')));
      for (var i = 0; i < 10; i++) await t.pump(const Duration(milliseconds: 100));
      expect(find.text(unsure), findsOneWidget);
      expect(find.text('cap 11'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
    });
  });

  testWidgets('story delete grounded success removes only that item', (t) async {
    storyDeleteApi = (id) async => {'statusCode': 200, 'body': {'status': 'success', 'data': {'deleted': true, 'media_id': id}}};
    await mockNetworkImagesFor(() async {
      await open(t);
      await del(t);
      expect(find.text('cap 11'), findsNothing);
      expect(find.text('cap 12'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
    });
  });

  testWidgets('story delete 404 with the API error shape: absent, so dropped locally with the neutral notice', (t) async {
    storyDeleteApi = (id) async => _err(404, 'Story not found');
    await mockNetworkImagesFor(() async {
      await open(t);
      await del(t);
      expect(find.text(notFound), findsOneWidget);
      expect(find.text('cap 11'), findsNothing);
      expect(find.text('cap 12'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
    });
  });
}
