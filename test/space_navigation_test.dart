import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:alsrori_app/screens/feed/site_search_screen.dart';
import 'package:alsrori_app/screens/feed/space_screen.dart';
import 'package:alsrori_app/screens/feed/directory_screen.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart' show PostCard;

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

Map<String, dynamic> ok(dynamic data) => {'statusCode': 200, 'body': {'status': 'success', 'data': data}};
Map<String, dynamic> space(String type, {bool locked = false, List posts = const []}) => ok({
      'info': {'id': 5, 'title': 'Cairo $type', 'description': 'About it', 'picture': '', 'cover': null, 'count': 12, 'privacy': locked ? 'closed' : 'public', 'i_am_in': 'off', 'start': '2026-12-12 18:00:00', 'location': 'Cairo', 'interested': 3},
      'locked': locked,
      'posts': posts,
    });

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });
  setUp(() {
    siteSearchDebounce = const Duration(milliseconds: 50);
    siteSearchTimeout = const Duration(seconds: 15);
  });
  tearDown(() {
    debugSpaceLoader = null;
    debugDirectoryLoader = null;
    debugConnectSender = null;
  });

  Future<void> pumpApp(WidgetTester t, Widget home) async {
    t.view.physicalSize = const Size(2700, 1700);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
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
                home: home)),
      ),
    ));
    for (var i = 0; i < 40 && find.byType(Scaffold).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> settle(WidgetTester t) async {
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
  }

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('search: a page, group and event row opens SpaceScreen with that exact type and id', (t) async {
    final asked = <List<String>>[];
    debugSpaceLoader = (type, id) async {
      asked.add([type, id]);
      return space(type);
    };
    siteSearchRequest = (q, tab, o) async {
      if (tab == 'pages') return ok([{'page_id': '7', 'page_title': 'P', 'page_picture': '', 'page_likes': '1'}]);
      if (tab == 'groups') return ok([{'group_id': '8', 'group_title': 'G', 'group_picture': '', 'group_members': '1'}]);
      if (tab == 'events') return ok([{'event_id': '9', 'event_title': 'E', 'event_start_date': '2026-12-12', 'event_location': ''}]);
      return ok([]);
    };
    await mockNetworkImagesFor(() async {
      await pumpApp(t, const SiteSearchScreen());
      await t.enterText(find.byKey(const Key('site_search_input')), 'x');
      await t.pump(const Duration(milliseconds: 170));
      for (final c in [
        ['Pages', 'pages', '7', 'page'],
        ['Groups', 'groups', '8', 'group'],
        ['Events', 'events', '9', 'event'],
      ]) {
        await t.tap(find.text(c[0]));
        await settle(t);
        await t.tap(find.byKey(Key('search_item_${c[1]}_${c[2]}')));
        await settle(t);
        final w = t.widget<SpaceScreen>(find.byType(SpaceScreen));
        expect([w.type, w.id], [c[3], c[2]]);
        t.state<NavigatorState>(find.byType(Navigator)).pop();
        await settle(t);
      }
      expect(asked, [['page', '7'], ['group', '8'], ['event', '9']]);
      await end(t);
    });
  });

  testWidgets('search: missing, non-numeric, zero or negative ids are never tappable', (t) async {
    siteSearchRequest = (q, tab, o) async {
      if (tab == 'pages') {
        return ok([
          {'page_id': 'abc', 'page_title': 'Bad', 'page_picture': '', 'page_likes': '1'},
          {'page_id': '0', 'page_title': 'Zero', 'page_picture': '', 'page_likes': '1'},
          {'page_id': '-3', 'page_title': 'Neg', 'page_picture': '', 'page_likes': '1'},
          {'page_title': 'NoId', 'page_picture': '', 'page_likes': '1'},
          {'page_id': '12', 'page_title': 'Good', 'page_picture': '', 'page_likes': '1'},
        ]);
      }
      return ok([]);
    };
    await mockNetworkImagesFor(() async {
      await pumpApp(t, const SiteSearchScreen());
      await t.enterText(find.byKey(const Key('site_search_input')), 'x');
      await t.pump(const Duration(milliseconds: 170));
      await t.tap(find.text('Pages'));
      await settle(t);
      for (final id in ['abc', '0', '-3']) {
        expect(t.widget<ListTile>(find.byKey(Key('search_item_pages_$id'))).onTap, isNull, reason: 'id "$id"');
      }
      expect(find.text('NoId'), findsNothing);
      expect(t.widget<ListTile>(find.byKey(const Key('search_item_pages_12'))).onTap, isNotNull);
      await end(t);
    });
  });

  group('SpaceScreen keeps the handler decisions', () {
    testWidgets('locked=true shows the join message and no posts', (t) async {
      debugSpaceLoader = (type, id) async => space(type, locked: true, posts: [{'post_id': '1'}]);
      await mockNetworkImagesFor(() async {
        await pumpApp(t, const SpaceScreen(type: 'group', id: '5'));
        await settle(t);
        expect(find.text('Join to see the posts'), findsOneWidget);
        expect(find.text('No posts yet'), findsNothing);
        expect(find.byType(PostCard), findsNothing, reason: 'a locked response must never render the posts it carries');
        await end(t);
      });
    });
    testWidgets('unlocked with no posts says No posts yet; header shows title and counts', (t) async {
      debugSpaceLoader = (type, id) async => space(type);
      await mockNetworkImagesFor(() async {
        await pumpApp(t, const SpaceScreen(type: 'event', id: '5'));
        await settle(t);
        expect(find.text('No posts yet'), findsOneWidget);
        expect(find.text('Cairo event'), findsWidgets);
        await end(t);
      });
    });
    testWidgets('a 404 / 400 answer shows Could not load with Retry and no fallback content; Retry asks again', (t) async {
      var n = 0;
      debugSpaceLoader = (type, id) async {
        n++;
        return {'statusCode': n == 1 ? 404 : 400, 'body': {'status': 'error', 'message': 'Not found'}};
      };
      await mockNetworkImagesFor(() async {
        await pumpApp(t, const SpaceScreen(type: 'group', id: '5'));
        await settle(t);
        expect(find.text('Could not load'), findsOneWidget);
        expect(find.text('No posts yet'), findsNothing);
        expect(find.text('Join to see the posts'), findsNothing);
        await t.tap(find.text('Retry'));
        await settle(t);
        expect(n, 2, reason: 'one load, then exactly one explicit Retry: no automatic re-asks');
        expect(find.text('Could not load'), findsOneWidget);
        await end(t);
      });
    });
  });

  group('SpaceScreen extras', () {
    testWidgets('a 403-shaped answer is also an error with Retry, never content', (t) async {
      debugSpaceLoader = (type, id) async => {'statusCode': 403, 'body': {'status': 'error', 'message': 'Forbidden'}};
      await mockNetworkImagesFor(() async {
        await pumpApp(t, const SpaceScreen(type: 'event', id: '5'));
        await settle(t);
        expect(find.text('Could not load'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(find.byType(PostCard), findsNothing);
        await end(t);
      });
    });
    testWidgets('a space that fails to load shows none of the previously opened space', (t) async {
      debugSpaceLoader = (type, id) async => id == '5'
          ? space(type)
          : {'statusCode': 403, 'body': {'status': 'error', 'message': 'Forbidden'}};
      await mockNetworkImagesFor(() async {
        await pumpApp(t, Builder(builder: (c) => Scaffold(body: Column(children: [
              TextButton(key: const Key('o5'), onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const SpaceScreen(type: 'group', id: '5'))), child: const Text('open5')),
              TextButton(key: const Key('o6'), onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const SpaceScreen(type: 'group', id: '6'))), child: const Text('open6')),
            ]))));
        await t.tap(find.byKey(const Key('o5')));
        await settle(t);
        expect(find.text('Cairo group'), findsWidgets);
        t.state<NavigatorState>(find.byType(Navigator)).pop();
        await settle(t);
        await t.tap(find.byKey(const Key('o6')));
        await settle(t);
        expect(find.text('Could not load'), findsOneWidget);
        expect(find.text('Cairo group'), findsNothing);
        expect(find.text('About it'), findsNothing);
        await end(t);
      });
    });
    testWidgets('opening a space sends no like/join/go; only a tap does, once, with the right action', (t) async {
      final sent = <List<String>>[];
      debugConnectSender = (a, id) async {
        sent.add([a, id]);
        return {'statusCode': 200, 'body': {'status': 'success'}};
      };
      debugSpaceLoader = (type, id) async => space(type);
      await mockNetworkImagesFor(() async {
        await pumpApp(t, const SpaceScreen(type: 'page', id: '5'));
        await settle(t);
        expect(find.text('Like'), findsOneWidget);
        expect(sent, isEmpty, reason: 'opening is read-only');
        await t.tap(find.text('Like'));
        await settle(t);
        expect(sent, [['page-like', '5']]);
        await end(t);
      });
    });
    testWidgets('event facts are separate text runs; the counts line keeps its numbers beside their words', (t) async {
      debugSpaceLoader = (type, id) async => space(type);
      await mockNetworkImagesFor(() async {
        await pumpApp(t, const SpaceScreen(type: 'event', id: '5'));
        await settle(t);
        expect(find.text('\u20662026-12-12 18:00:00\u2069'), findsOneWidget);
        expect(find.text('Cairo'), findsOneWidget);
        expect(t.widget<Text>(find.byKey(const Key('space_event_counts'))).data, '\u206612\u2069 going  ·  \u20663\u2069 interested');
        await end(t);
      });
    });
  });

  group('directory rows', () {
    testWidgets('rows without an id are dropped, non-numeric ids are not tappable, a good id opens SpaceScreen with its type', (t) async {
      final asked = <List<String>>[];
      debugSpaceLoader = (type, id) async {
        asked.add([type, id]);
        return space(type);
      };
      debugDirectoryLoader = (type, scope) async => ok([
            if (type == 'pages') ...[
              {'page_title': 'NoId', 'page_likes': '1'},
              {'page_title': 'NoId2', 'page_likes': '1'},
              {'page_id': 'abc', 'page_title': 'Bad', 'page_likes': '1'},
              {'page_id': '4', 'page_title': 'Good', 'page_likes': '1'},
            ]
          ]);
      await mockNetworkImagesFor(() async {
        await pumpApp(t, const DirectoryScreen());
        await settle(t);
        expect(find.text('NoId'), findsNothing);
        expect(find.text('NoId2'), findsNothing);
        expect(t.widget<ListTile>(find.widgetWithText(ListTile, 'Bad')).onTap, isNull);
        await t.tap(find.widgetWithText(ListTile, 'Good'));
        await settle(t);
        final w = t.widget<SpaceScreen>(find.byType(SpaceScreen));
        expect([w.type, w.id], ['page', '4']);
        expect(asked, [['page', '4']]);
        await end(t);
      });
    });
  });
}
