import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';

Map<String, dynamic> post({bool own = false, dynamic save = false, dynamic pinned = false, dynamic cd = '0'}) => {
      'post_id': '9',
      'post_type': 'text',
      'privacy': 'public',
      'time': DateTime.now().toUtc().subtract(const Duration(hours: 1)).toString().split('.').first,
      'text_plain': 'hi',
      'post_author_name': 'Bob',
      'post_author_picture': '',
      'reactions_total_count': 0,
      'comments': '0',
      'shares': '0',
      'i_react': false,
      'manage_post': own ? '1' : '0',
      'i_save': save,
      'pinned': pinned,
      'comments_disabled': cd,
    };

void main() {
  late List<List> sent;
  setUp(() {
    sent = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });
  void answer(Future<PostActionResult> Function(String e, Map<String, dynamic> b) f) {
    PostCard.menuRequest = (e, b) {
      sent.add([e, b]);
      return f(e, b);
    };
  }

  Future<void> pump(WidgetTester t, Map<String, dynamic> p) async {
    t.view.physicalSize = const Size(640, 1400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(child: MaterialApp(home: Scaffold(body: ListView(children: [PostCard(post: p)])))));
    await t.pump();
  }

  Future<void> choose(WidgetTester t, String label) async {
    await t.tap(find.byKey(const Key('post_menu')));
    await t.pumpAndSettle();
    await t.tap(find.text(label));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
  }

  Future<List<String>> items(WidgetTester t) async {
    await t.tap(find.byKey(const Key('post_menu')));
    await t.pumpAndSettle();
    final l = t.widgetList(find.byWidgetPredicate((w) => w is PopupMenuItem)).map((e) => ((e as PopupMenuItem).child as Text).data!).toList();
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    return l;
  }

  testWidgets('menu items: others see Save and Hide, the owner sees Save, Pin, comments, Edit, Delete', (t) async {
    await pump(t, post());
    expect(await items(t), ['Save post', 'Hide post', 'Report']);
    await pump(t, post(own: true));
    expect(await items(t), ['Save post', 'Pin post', 'Turn off comments', 'Edit post', 'Delete post', 'Report']);
  });

  testWidgets('labels follow the server fields (i_save bool, pinned bool, comments_disabled string)', (t) async {
    await pump(t, post(own: true, save: true, pinned: true, cd: '1'));
    expect(await items(t), ['Unsave post', 'Unpin post', 'Turn on comments', 'Edit post', 'Delete post', 'Report']);
    expect(find.byKey(const Key('post_pinned_icon')), findsOneWidget);
    expect(find.byKey(const Key('post_saved_icon')), findsOneWidget);
  });

  testWidgets('save sends the wanted state, label flips only after a 200 answer', (t) async {
    answer((e, b) async => PostActionResult.ok({'i_save': true}));
    await pump(t, post());
    await choose(t, 'Save post');
    expect(sent, [
      ['feed/post/save', {'post_id': '9', 'save': 1}]
    ]);
    expect(find.byKey(const Key('post_saved_icon')), findsOneWidget);
    expect(await items(t), contains('Unsave post'));
    answer((e, b) async => PostActionResult.ok({'i_save': false}));
    await choose(t, 'Unsave post');
    expect(sent.last, ['feed/post/save', {'post_id': '9', 'save': 0}]);
    expect(find.byKey(const Key('post_saved_icon')), findsNothing);
  });

  testWidgets('a refusal shows the server message and keeps the state', (t) async {
    answer((e, b) async => const PostActionResult.refused('Not allowed here'));
    await pump(t, post(own: true));
    await choose(t, 'Pin post');
    expect(find.text('Not allowed here'), findsOneWidget);
    expect(find.byKey(const Key('post_pinned_icon')), findsNothing);
    expect(sent.length, 1);
  });

  testWidgets('unknown outcome: state kept, not-confirmed notice, never resent until Retry is tapped', (t) async {
    var n = 0;
    answer((e, b) async => n++ == 0 ? const PostActionResult.unknown() : PostActionResult.ok({'pinned': true}));
    await pump(t, post(own: true));
    await choose(t, 'Pin post');
    expect(find.textContaining('Not confirmed'), findsOneWidget);
    expect(find.byKey(const Key('post_pinned_icon')), findsNothing);
    await t.pump(const Duration(seconds: 2));
    expect(sent.length, 1, reason: 'no automatic resend');
    await t.tap(find.text('Retry'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(sent.length, 2);
    expect(sent.last, ['feed/post/pin', {'post_id': '9', 'pin': 1}]);
    expect(find.byKey(const Key('post_pinned_icon')), findsOneWidget);
  });

  testWidgets('comments toggle sends enable from the confirmed state', (t) async {
    answer((e, b) async => PostActionResult.ok({'comments_disabled': true}));
    await pump(t, post(own: true));
    await choose(t, 'Turn off comments');
    expect(sent.single, ['feed/post/comments_toggle', {'post_id': '9', 'enable': 0}]);
    expect(await items(t), contains('Turn on comments'));
  });

  testWidgets('hide removes the card only after hidden:true; a 200 without it keeps the card', (t) async {
    answer((e, b) async => PostActionResult.ok({'hidden': false}));
    await pump(t, post());
    await choose(t, 'Hide post');
    expect(find.byKey(const Key('post_hidden')), findsNothing);
    expect(find.text('hi'), findsOneWidget);
    expect(find.textContaining('Not confirmed'), findsOneWidget);
    expect(find.text('Post hidden'), findsNothing);
    answer((e, b) async => PostActionResult.ok({'hidden': true}));
    await choose(t, 'Hide post');
    expect(find.byKey(const Key('post_hidden'), skipOffstage: false), findsOneWidget);
    expect(find.byKey(const Key('post_menu')), findsNothing);
    expect(find.text('hi'), findsNothing);
    expect(sent.last, ['feed/post/hide', {'post_id': '9'}]);
  });

  testWidgets('a parent rebuild with the old post map does not undo a confirmed save', (t) async {
    answer((e, b) async => PostActionResult.ok({'i_save': true}));
    final p = post();
    await pump(t, p);
    await choose(t, 'Save post');
    await t.pumpWidget(ProviderScope(child: MaterialApp(home: Scaffold(body: ListView(children: [PostCard(post: p)])))));
    await t.pump();
    expect(find.byKey(const Key('post_saved_icon')), findsOneWidget);
  });

  testWidgets('while the request is in flight nothing changes and the menu is locked', (t) async {
    final c = Completer<PostActionResult>();
    answer((e, b) => c.future);
    await pump(t, post());
    await choose(t, 'Save post');
    expect(find.byKey(const Key('post_saved_icon')), findsNothing, reason: 'no optimistic state');
    await t.tap(find.byKey(const Key('post_menu')), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(find.text('Hide post'), findsNothing, reason: 'menu locked while busy');
    c.complete(PostActionResult.ok({'i_save': true}));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('post_saved_icon')), findsOneWidget);
    expect(sent.length, 1);
  });
}
