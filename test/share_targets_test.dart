import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/widgets/post_engagement.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });
  late List<Map> sent;
  setUp(() {
    sent = [];
    shareUnsurePosts.clear();
    shareTimeout = const Duration(seconds: 20);
    shareSender = (id, {message = '', target = 'timeline', targetId = ''}) async {
      sent.add({'id': id, 'message': message, 'target': target, 'target_id': targetId});
      return {'statusCode': 200, 'body': {'status': 'success', 'data': {'target': target}}};
    };
    shareTargetsReader = () async => {'statusCode': 404, 'body': {}};
  });

  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(EasyLocalization(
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
          home: Builder(
              builder: (ctx) => Scaffold(
                  body: Center(child: ElevatedButton(onPressed: () => sharePostFlow(ctx, '9'), child: const Text('go'))))),
        ),
      ),
    ));
    for (var i = 0; i < 40 && find.text('go').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
  }

  testWidgets('no targets route: only the timeline is offered, message and target are posted', (t) async {
    await open(t);
    expect(find.byKey(const ValueKey('share-target-timeline')), findsOneWidget);
    expect(find.byKey(const ValueKey('share-target-page-5')), findsNothing);
    await t.enterText(find.byKey(const ValueKey('share-msg')), 'look at this');
    await t.tap(find.byKey(const ValueKey('share-go')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(sent.single, {'id': '9', 'message': 'look at this', 'target': 'timeline', 'target_id': ''});
  });

  testWidgets('targets list offers page/group/event; sharing to a page posts target and target_id', (t) async {
    shareTargetsReader = () async => {'statusCode': 200, 'body': {'status': 'success', 'data': {
      'pages': [
        {'id': 5, 'title': 'My Shop', 'picture': 'p.jpg'},
        {'id': '', 'title': 'skip me too'},
      ],
      'groups': [
        {'id': 7, 'title': 'Club'},
      ],
      'events': [
        {'id': 8, 'title': 'Fair'},
      ],
      'users': [
        {'id': 3, 'title': 'skip me'},
      ],
    }}};
    await open(t);
    expect(find.byKey(const ValueKey('share-target-page-5')), findsOneWidget);
    expect(find.byKey(const ValueKey('share-target-group-7')), findsOneWidget);
    expect(find.byKey(const ValueKey('share-target-event-8')), findsOneWidget);
    expect(find.text('skip me'), findsNothing);
    expect(find.text('skip me too'), findsNothing);
    expect(find.byKey(const ValueKey('share-approval-group-7')), findsOneWidget);
    expect(find.byKey(const ValueKey('share-approval-event-8')), findsOneWidget);
    expect(find.byKey(const ValueKey('share-approval-page-5')), findsNothing);
    expect(find.text('May wait for admin approval'), findsNWidgets(2));
    await t.tap(find.byKey(const ValueKey('share-target-page-5')));
    await t.pump();
    expect(find.text('Share this post to My Shop?'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('share-go')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(sent.single, {'id': '9', 'message': '', 'target': 'page', 'target_id': '5'});
    expect(find.text('Post shared'), findsOneWidget);
  });

  testWidgets('the duplicate warning is per destination', (t) async {
    shareTargetsReader = () async => {'statusCode': 200, 'body': {'status': 'success', 'data': {
      'pages': [
        {'id': 5, 'title': 'My Shop'},
      ],
      'groups': [],
      'events': [],
    }}};
    shareUnsurePosts.add(shareKey('9', 'page', '5'));
    await open(t);
    expect(find.byKey(const ValueKey('share-q')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('share-target-page-5')));
    await t.pump();
    expect(find.byKey(const ValueKey('share-warn')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('share-target-timeline')));
    await t.pump();
    expect(find.byKey(const ValueKey('share-q')), findsOneWidget);
  });
  test('loadShareTargets tolerates a missing module list and keeps order page,group,event', () async {
    shareTargetsReader = () async => {'statusCode': 200, 'body': {'status': 'success', 'data': {
      'events': [{'id': 8, 'title': 'Fair'}],
      'pages': [{'id': 5, 'title': 'My Shop'}],
    }}};
    final ts = await loadShareTargets();
    expect(ts.map((e) => '${e.type}:${e.id}').toList(), ['page:5', 'event:8']);
  });
}
