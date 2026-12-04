import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/feed/forums_screen.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() => {'user_id': '1', 'user_fullname': 'Me', 'user_picture': ''};
}

Map<String, dynamic> ok(Map<String, dynamic> data) => {'statusCode': 200, 'body': {'status': 'success', 'data': data}};
Map<String, dynamic> okFlat(List data, {bool more = false}) => {'statusCode': 200, 'body': {'status': 'success', 'data': data, 'has_more': more}};

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });

  late List<MapEntry<String, Map<String, dynamic>>> writes;
  late List<MapEntry<String, Map<String, dynamic>?>> reads;
  late Map<String, dynamic> Function(String endpoint, Map<String, dynamic>? q) serve;
  late Map<String, dynamic> Function(String path, Map<String, dynamic> body) writeAnswer;

  setUp(() {
    writes = [];
    reads = [];
    writeAnswer = (path, body) => {'statusCode': 200, 'body': {'status': 'success', 'data': {}}};
    forumsWriter = (path, body) async {
      writes.add(MapEntry(path, body));
      return writeAnswer(path, body);
    };
    serve = (endpoint, q) => ok({'threads': const [], 'has_more': false});
    debugForumsApi = (endpoint, q) async {
      reads.add(MapEntry(endpoint, q));
      return serve(endpoint, q);
    };
  });
  tearDown(() => debugForumsApi = null);

  Future<void> pump(WidgetTester t, Widget home) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('en', 'US')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('en', 'US'),
      startLocale: const Locale('en', 'US'),
      child: Builder(
          builder: (context) => ProviderScope(
                overrides: [userProvider.overrideWith(() => _U())],
                child: MaterialApp(
                    locale: context.locale,
                    supportedLocales: context.supportedLocales,
                    localizationsDelegates: context.localizationDelegates,
                    home: home),
              )),
    ));
    for (var i = 0; i < 40; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> done(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  Map thread({String author = '1', Object canManage = 1}) => {
        'thread_id': '11',
        'forum_id': '3',
        'title': 'Old title',
        'text_plain': 'Old body',
        'text_edit': 'Old body\nwith a line break',
        'can_manage': canManage,
        'author_id': author,
        'author_name': 'Ann',
        'replies': '1',
        'views': '5',
        'snippet': 'Old body'
      };
  Map reply({String id = '21', String author = '1', Object canManage = 1}) =>
      {'reply_id': id, 'thread_id': '11', 'text_plain': 'Old reply', 'text_edit': 'Old reply\nkept breaks', 'can_manage': canManage, 'author_id': author, 'author_name': 'Ann'};

  testWidgets('the menu follows can_manage, not authorship', (t) async {
    serve = (endpoint, q) => ok({
      'thread': thread(author: '2', canManage: 1),
      'replies': [reply(canManage: 1), reply(id: '22', author: '1', canManage: 0)],
      'has_more': false
    });
    await pump(t, const ThreadScreen(threadId: '11'));
    expect(find.byKey(const Key('forum-own-menu-thread_id-11')), findsOneWidget);
    expect(find.byKey(const Key('forum-own-menu-reply_id-21')), findsOneWidget);
    expect(find.byKey(const Key('forum-own-menu-reply_id-22')), findsNothing); /* mine, but not allowed */
    await done(t);
  });

  testWidgets('the edit sheet prefills from text_edit', (t) async {
    serve = (endpoint, q) => ok({'thread': thread(), 'replies': [reply()], 'has_more': false});
    await pump(t, const ThreadScreen(threadId: '11'));
    await t.tap(find.byKey(const Key('forum-own-menu-thread_id-11')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('forum-edit-thread_id-11')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Old body\nwith a line break'), findsOneWidget);
    await done(t);
  });

  testWidgets('thread edit sends thread/edit with id, title and text; a 400 shows the site message', (t) async {
    serve = (endpoint, q) => ok({'thread': thread(), 'replies': const [], 'has_more': false});
    await pump(t, const ThreadScreen(threadId: '11'));
    await t.tap(find.byKey(const Key('forum-own-menu-thread_id-11')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('forum-edit-thread_id-11')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('forum-edit-title')), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('forum-edit-title')), 'New title');
    await t.enterText(find.byKey(const ValueKey('forum-edit-text')), 'New body');
    writeAnswer = (path, body) => {'statusCode': 400, 'body': {'status': 'error', 'message': 'Title too long'}};
    await t.tap(find.byKey(const ValueKey('forum-edit-save')));
    await t.pump(const Duration(milliseconds: 300));
    expect(writes.single.key, 'feed/forums/thread/edit');
    expect(writes.single.value, {'thread_id': '11', 'title': 'New title', 'text': 'New body'});
    expect(find.text('Title too long'), findsOneWidget);
    /* unknown outcome says so instead of resending */
    writeAnswer = (path, body) => {'statusCode': 500, 'body': {}};
    await t.tap(find.byKey(const ValueKey('forum-edit-save')));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Not confirmed. Check the thread before trying again.'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(writes.length, 2);
    await done(t);
  });

  testWidgets('delete asks first: cancel sends nothing, confirm sends thread/delete and pops', (t) async {
    serve = (endpoint, q) => ok({'thread': thread(), 'replies': const [], 'has_more': false});
    await pump(t, const ThreadScreen(threadId: '11'));
    await t.tap(find.byKey(const Key('forum-own-menu-thread_id-11')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('forum-delete-thread_id-11')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Delete thread?'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('forum-delete-cancel')));
    await t.pump(const Duration(milliseconds: 300));
    expect(writes, isEmpty); /* nothing sent without the confirm */
    await t.tap(find.byKey(const Key('forum-own-menu-thread_id-11')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('forum-delete-thread_id-11')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const ValueKey('forum-delete-confirm')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 400));
    expect(writes.single.key, 'feed/forums/thread/delete');
    expect(writes.single.value, {'thread_id': '11'});
    await done(t);
  });

  testWidgets('reply edit and delete use reply/edit and reply/delete with the reply id', (t) async {
    serve = (endpoint, q) => ok({'thread': thread(author: '2', canManage: 0), 'replies': [reply()], 'has_more': false});
    await pump(t, const ThreadScreen(threadId: '11'));
    expect(find.byKey(const Key('forum-own-menu-thread_id-11')), findsNothing); /* can_manage 0 */
    await t.tap(find.byKey(const Key('forum-own-menu-reply_id-21')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('forum-edit-reply_id-21')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('forum-edit-title')), findsNothing); /* replies have no title */
    await t.enterText(find.byKey(const ValueKey('forum-edit-text')), 'New reply');
    await t.tap(find.byKey(const ValueKey('forum-edit-save')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 400));
    expect(writes.single.key, 'feed/forums/reply/edit');
    expect(writes.single.value, {'reply_id': '21', 'text': 'New reply'});
    await t.tap(find.byKey(const Key('forum-own-menu-reply_id-21')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('forum-delete-reply_id-21')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Delete reply?'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('forum-delete-confirm')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 400));
    expect(writes.last.key, 'feed/forums/reply/delete');
    expect(writes.last.value, {'reply_id': '21'});
    await done(t);
  });

  testWidgets('a list row reads the thread before the edit sheet, and a can_manage 0 detail blocks it', (t) async {
    /* list row: no full text, no can_manage - the author_id fallback shows the menu */
    serve = (endpoint, q) {
      if (q?['thread_id'] != null) {
        return ok({'thread': thread(canManage: 1), 'replies': const [], 'has_more': false});
      }
      return ok({'threads': [thread()], 'has_more': false});
    };
    await pump(t, const ForumScreen(forumId: '3', title: 'General'));
    expect(find.byKey(const Key('forum-own-menu-thread_id-11')), findsOneWidget);
    await t.tap(find.byKey(const Key('forum-own-menu-thread_id-11')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('forum-edit-thread_id-11')));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(reads.any((r) => r.value?['thread_id'] == '11'), isTrue); /* the detail was read first */
    expect(find.text('Old body\nwith a line break'), findsOneWidget); /* prefilled from text_edit */
    await done(t);

    /* the same row, but the detail says can_manage 0 */
    serve = (endpoint, q) {
      if (q?['thread_id'] != null) {
        return ok({'thread': thread(canManage: 0), 'replies': const [], 'has_more': false});
      }
      return ok({'threads': [thread()], 'has_more': false});
    };
    await pump(t, const ForumScreen(forumId: '3', title: 'General'));
    await t.tap(find.byKey(const Key('forum-own-menu-thread_id-11')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('forum-edit-thread_id-11')));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('You cannot edit this.'), findsOneWidget);
    expect(find.byKey(const ValueKey('forum-edit-text')), findsNothing); /* no sheet */
    await done(t);
  });

  testWidgets('my threads pages by index and stops at has_more=false', (t) async {
    serve = (endpoint, q) {
      if (endpoint != 'feed/forums/my-threads') return ok({'threads': const [], 'has_more': false});
      if (q?['offset'] == null) {
        return okFlat([{'thread_id': '11', 'title': 'Mine one', 'snippet': 's', 'replies': '1', 'views': '2'}], more: true);
      }
      return okFlat([{'thread_id': '12', 'title': 'Mine two', 'snippet': 's', 'replies': '0', 'views': '1'}]);
    };
    await pump(t, const MyThreadsScreen());
    expect(find.byKey(const Key('my_thread_11')), findsOneWidget);
    expect(reads.first.value?['offset'], isNull); /* first page sends no offset */
    await t.tap(find.byKey(const Key('flat_more')));
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(reads.last.value?['offset'], '1');
    expect(find.byKey(const Key('my_thread_12')), findsOneWidget);
    expect(find.byKey(const Key('flat_more')), findsNothing);
    await done(t);
  });

  testWidgets('forums search sends q, type, forum_id and recursive; replies rows open their thread', (t) async {
    serve = (endpoint, q) {
      if (endpoint != 'feed/forums/search') return ok({'threads': const [], 'has_more': false});
      if (q?['type'] == 'replies') {
        return okFlat([
          {'reply_id': '21', 'thread_id': '11', 'thread_title': 'A thread', 'snippet': 'a reply', 'time': 'yesterday', 'author_id': '2', 'author_name': 'Ann'}
        ]);
      }
      return okFlat([
        {'thread_id': '11', 'title': 'A thread', 'snippet': 's', 'replies': '1', 'author_name': 'Ann'}
      ]);
    };
    await pump(t, const ForumSearchScreen(forums: const [
      {'forum_id': '3', 'forum_name': 'General', 'depth': 0},
      {'forum_id': '31', 'forum_name': 'Help', 'depth': 1},
    ]));
    expect(find.byKey(const Key('fs_thread_11')), findsOneWidget);
    expect(reads.last.value?['forum_id'], 'all');

    await t.enterText(find.byKey(const Key('forum_search_q')), 'bike');
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(reads.last.value?['q'], 'bike');

    await t.tap(find.byKey(const Key('forum_search_forum')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('General').last);
    await t.pump(const Duration(milliseconds: 300));
    expect(reads.last.value?['forum_id'], '3');
    expect(reads.last.value?['recursive'], '1'); /* on by default when a forum is chosen */

    await t.tap(find.descendant(of: find.byKey(const Key('forum_search_type')), matching: find.text('Replies')));
    for (var i = 0; i < 30 && find.byKey(const Key('fs_reply_21')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(reads.last.value?['type'], 'replies');
    expect(find.byKey(const Key('fs_reply_21')), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('fs_reply_21')));
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(find.byKey(const Key('fs_reply_21')));
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(ThreadScreen), findsOneWidget);
    await done(t);
  });
}
