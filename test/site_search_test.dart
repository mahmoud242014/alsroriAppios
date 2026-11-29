import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/screens/feed/site_search_screen.dart';
import 'package:alsrori_app/screens/feed/post_detail_screen.dart';


class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

Map<String, dynamic> ok(List data) => {'statusCode': 200, 'body': {'status': 'success', 'data': data}};
Map user(int id, String f, String l, String u) => {'user_id': '$id', 'user_firstname': f, 'user_lastname': l, 'user_name': u, 'user_picture': 'https://example.com/$id.jpg', 'user_verified': '0'};

void main() {
  late List<List<Object>> calls;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });
  setUp(() {
    calls = [];
    siteSearchDebounce = const Duration(milliseconds: 50);
    siteSearchTimeout = const Duration(seconds: 15);
  });

  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(2700, 1700);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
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
              home: const SiteSearchScreen())),
    ));
    for (var i = 0; i < 40 && find.byKey(const Key('site_search_input')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> type(WidgetTester t, String q) async {
    await t.enterText(find.byKey(const Key('site_search_input')), q);
    await t.pump(const Duration(milliseconds: 120));
    await t.pump(const Duration(milliseconds: 50));
  }

  Future<void> done(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('a query asks the server for the users tab, page 0, and lists name and username', (t) async {
    siteSearchRequest = (q, tab, o) async {
      calls.add([q, tab, o]);
      return ok([user(1, 'Sara', 'Ali', 'sara'), user(2, 'Omar', 'Hassan', 'omar')]);
    };
    await mockNetworkImagesFor(() async {
      await open(t);
      expect(find.byKey(const Key('search_hint_users')), findsOneWidget);
      await type(t, '  sa ');
      expect(calls, [['sa', 'users', 0]], reason: 'trimmed, one request, users tab only, and a short page does not chain more requests');
      expect(find.text('Sara Ali'), findsOneWidget);
      expect(find.text('\u2066@sara\u2069'), findsOneWidget);
      expect(find.text('Omar Hassan'), findsOneWidget);
      await done(t);
    });
  });

  testWidgets('a blank query sends nothing', (t) async {
    siteSearchRequest = (q, tab, o) async {
      calls.add([q, tab, o]);
      return ok([]);
    };
    await mockNetworkImagesFor(() async {
      await open(t);
      await type(t, '   ');
      expect(calls, isEmpty);
      await done(t);
    });
  });

  testWidgets('other tabs load only when opened, with their own tab name', (t) async {
    siteSearchRequest = (q, tab, o) async {
      calls.add([q, tab, o]);
      if (tab == 'pages') return ok([{'page_id': '7', 'page_title': 'Cairo Cafe', 'page_name': 'cairocafe', 'page_picture': '', 'page_likes': '12'}]);
      return ok([user(1, 'Sara', 'Ali', 'sara')]);
    };
    await mockNetworkImagesFor(() async {
      await open(t);
      await type(t, 'ca');
      expect(calls.map((c) => c[1]), ['users']);
      await t.tap(find.text('Pages'));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      expect(calls.map((c) => c[1]), ['users', 'pages']);
      expect(find.text('Cairo Cafe'), findsOneWidget);
      expect(find.text('12 likes'), findsOneWidget);
      await done(t);
    });
  });

  testWidgets('an empty list is "No results", not an error', (t) async {
    siteSearchRequest = (q, tab, o) async => ok([]);
    await mockNetworkImagesFor(() async {
      await open(t);
      await type(t, 'zzz');
      expect(find.byKey(const Key('search_empty_users')), findsOneWidget);
      expect(find.byKey(const Key('search_error_users')), findsNothing);
      await done(t);
    });
  });

  final bad = <String, Future<Map<String, dynamic>> Function()>{
    '500': () async => {'statusCode': 500, 'body': {'status': 'error', 'message': 'x'}},
    '200 without status success': () async => {'statusCode': 200, 'body': {'data': []}},
    '200 data not a list': () async => {'statusCode': 200, 'body': {'status': 'success', 'data': 'x'}},
    '200 non-map body': () async => {'statusCode': 200, 'body': 'ok'},
    'exception': () async => throw Exception('net'),
  };
  for (final e in bad.entries) {
    testWidgets('failure ${e.key}: shows the error (never "No results"), Retry asks the same page again', (t) async {
      var fail = true;
      siteSearchRequest = (q, tab, o) async {
        calls.add([q, tab, o]);
        return fail ? await e.value() : ok([user(1, 'Sara', 'Ali', 'sara')]);
      };
      await mockNetworkImagesFor(() async {
        await open(t);
        await type(t, 'sa');
        expect(find.byKey(const Key('search_error_users')), findsOneWidget);
        expect(find.byKey(const Key('search_empty_users')), findsNothing);
        fail = false;
        await t.tap(find.byKey(const Key('search_retry_users')));
        await t.pump();
        await t.pump(const Duration(milliseconds: 100));
        expect(calls, [['sa', 'users', 0], ['sa', 'users', 0]]);
        expect(find.text('Sara Ali'), findsOneWidget);
        await done(t);
      });
    });
  }

  testWidgets('timeout is a failure with Retry', (t) async {
    siteSearchTimeout = const Duration(milliseconds: 100);
    siteSearchRequest = (q, tab, o) => Completer<Map<String, dynamic>>().future;
    await mockNetworkImagesFor(() async {
      await open(t);
      await type(t, 'sa');
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('search_error_users')), findsOneWidget);
      await done(t);
    });
  });

  testWidgets('an old answer that arrives after the query changed does not fill the new list', (t) async {
    final first = Completer<Map<String, dynamic>>();
    siteSearchRequest = (q, tab, o) {
      calls.add([q, tab, o]);
      if (q == 'sa') return first.future;
      return Future.value(ok([user(9, 'Nour', 'Adel', 'nour')]));
    };
    await mockNetworkImagesFor(() async {
      await open(t);
      await type(t, 'sa');
      await type(t, 'no');
      expect(find.text('Nour Adel'), findsOneWidget);
      first.complete(ok([user(1, 'Sara', 'Ali', 'sara')]));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('Sara Ali'), findsNothing, reason: 'stale answer for "sa" must be dropped');
      expect(find.text('Nour Adel'), findsOneWidget);
      await done(t);
    });
  });

  testWidgets('paging: scrolling asks offset 1, an empty page ends the list, duplicates are dropped', (t) async {
    siteSearchRequest = (q, tab, o) async {
      calls.add([q, tab, o]);
      if (o == 0) return ok([for (var i = 1; i <= 12; i++) user(i, 'U$i', 'X', 'u$i')]);
      if (o == 1) return ok([user(12, 'U12', 'X', 'u12'), user(13, 'U13', 'X', 'u13')]);
      return ok([]);
    };
    await mockNetworkImagesFor(() async {
      await open(t);
      await type(t, 'u');
      expect(calls.length, 1);
      await t.drag(find.byKey(const Key('search_list_users')), const Offset(0, -3000));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(calls.length, 2, reason: 'reaching the end by scrolling loads the next page once');
      await t.drag(find.byKey(const Key('search_list_users')), const Offset(0, -3000));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(calls.map((c) => c[2]).toList().sublist(0, 3), [0, 1, 2]);
      expect(calls.length, 3, reason: 'the empty page ends the list, no further request');
      expect(find.text('U12 X'), findsOneWidget, reason: 'duplicate id 12 listed once');
      await done(t);
    });
  });

  testWidgets('a verified user shows the badge; user, group rows are tappable', (t) async {
    siteSearchRequest = (q, tab, o) async {
      if (tab == 'users') return ok([{...user(1, 'Sara', 'Ali', 'sara'), 'user_verified': '1'}]);
      return ok([{'group_id': '3', 'group_title': 'Devs', 'group_picture': '', 'group_members': '5'}]);
    };
    await mockNetworkImagesFor(() async {
      await open(t);
      await type(t, 'x');
      expect(find.byIcon(Icons.verified), findsOneWidget);
      expect(t.widget<ListTile>(find.byKey(const Key('search_item_users_1'))).onTap, isNotNull);
      await t.tap(find.text('Groups'));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      expect(t.widget<ListTile>(find.byKey(const Key('search_item_groups_3'))).onTap, isNotNull, reason: 'group with id 3 opens SpaceScreen');
      expect(find.text('5 members'), findsOneWidget);
      await done(t);
    });
  });

  testWidgets('posts and blogs tabs use their own tab name; a post row opens the post screen by its id', (t) async {
    final loaded = <String>[];
    debugPostLoader = (id) async {
      loaded.add(id);
      throw 'x';
    };
    addTearDown(() => debugPostLoader = null);
    siteSearchRequest = (q, tab, o) async {
      calls.add([q, tab, o]);
      if (tab == 'blogs') {
        return ok([{'post_id': '88', 'post_author_name': 'Mona', 'blog': {'title': 'Cairo tips', 'text': '<p>Best <b>cafes</b></p>'}}]);
      }
      if (tab == 'posts') return ok([{'post_id': '55', 'post_author_name': 'Sara Ali', 'post_author_picture': '', 'text_plain': 'hello &amp; welcome'}]);
      return ok([]);
    };
    await mockNetworkImagesFor(() async {
      await open(t);
      await type(t, 'ca');
      await t.tap(find.text('Posts'));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      expect(calls.map((c) => c[1]), ['users', 'posts']);
      expect(find.text('Sara Ali'), findsOneWidget);
      expect(find.text('hello & welcome'), findsOneWidget);
      await t.tap(find.byKey(const Key('search_item_posts_55')));
      await t.pump(const Duration(milliseconds: 500));
      await t.pump(const Duration(milliseconds: 500));
      expect(loaded, ['55']);
      await t.pageBack();
      await t.pump(const Duration(milliseconds: 500));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('site_search_input')), findsOneWidget);
      await t.tap(find.text('Blogs'));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      expect(calls.map((c) => c[1]), ['users', 'posts', 'blogs']);
      expect(find.text('Cairo tips'), findsOneWidget);
      expect(find.text('Best cafes'), findsOneWidget);
      await done(t);
    });
  });

  testWidgets('rows without a usable id or username are dropped or not tappable, never opening another item', (t) async {
    siteSearchRequest = (q, tab, o) async {
      if (tab == 'users') {
        return ok([
          user(1, 'Sara', 'Ali', ''),
          {'user_firstname': 'No', 'user_lastname': 'Id', 'user_name': 'noid'},
          user(2, 'Omar', 'H', 'omar'),
        ]);
      }
      return ok([
        {'post_id': 'abc', 'post_author_name': 'Bad', 'text_plain': 'x'},
        {'post_author_name': 'NoId', 'text_plain': 'y'},
        {'post_id': '7', 'post_author_name': 'Good', 'text_plain': 'z'},
      ]);
    };
    await mockNetworkImagesFor(() async {
      await open(t);
      await type(t, 'x');
      expect(find.text('No Id'), findsNothing, reason: 'no user_id: dropped');
      expect(t.widget<ListTile>(find.byKey(const Key('search_item_users_1'))).onTap, isNull, reason: 'empty username: not tappable');
      expect(t.widget<ListTile>(find.byKey(const Key('search_item_users_2'))).onTap, isNotNull);
      await t.tap(find.text('Posts'));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('NoId'), findsNothing);
      expect(t.widget<ListTile>(find.byKey(const Key('search_item_posts_abc'))).onTap, isNull, reason: 'non-numeric id: not tappable');
      expect(t.widget<ListTile>(find.byKey(const Key('search_item_posts_7'))).onTap, isNotNull);
      await done(t);
    });
  });

  testWidgets('a failed next page keeps the loaded results and offers Retry for that page only', (t) async {
    var failPage1 = true;
    siteSearchRequest = (q, tab, o) async {
      calls.add([q, tab, o]);
      if (o == 0) return ok([for (var i = 1; i <= 12; i++) user(i, 'U$i', 'X', 'u$i')]);
      if (o == 1 && failPage1) return {'statusCode': 500, 'body': {'status': 'error'}};
      return ok([]);
    };
    await mockNetworkImagesFor(() async {
      await open(t);
      await type(t, 'u');
      await t.drag(find.byKey(const Key('search_list_users')), const Offset(0, -3000));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(calls.map((c) => c[2]), [0, 1]);
      expect(find.byKey(const Key('search_error_users')), findsNothing, reason: 'loaded rows stay, no full-screen error');
      expect(find.byKey(const Key('search_item_users_12')), findsOneWidget);
      expect(find.byKey(const Key('search_retry_users')), findsOneWidget);
      failPage1 = false;
      await t.tap(find.byKey(const Key('search_retry_users')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(calls.map((c) => c[2]), [0, 1, 1], reason: 'the same page again');
      expect(find.byKey(const Key('search_item_users_12')), findsOneWidget);
      await done(t);
    });
  });
}
