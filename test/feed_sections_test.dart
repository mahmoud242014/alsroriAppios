import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/feed/feed_sections_screen.dart';

Map<String, dynamic> post(String id, String text) => {
      'post_id': id,
      'post_type': 'text',
      'privacy': 'public',
      'time': DateTime.now().toUtc().subtract(const Duration(hours: 1)).toString().split('.').first,
      'text_plain': text,
      'post_author_name': 'Bob',
      'post_author_picture': '',
      'reactions_total_count': 0,
      'comments': '0',
      'shares': '0',
      'i_react': false,
    };

Map<String, dynamic> ok(List<Map> posts, {bool more = false}) =>
    {'statusCode': 200, 'body': {'status': 'success', 'data': posts, 'has_more': more}};
Map<String, dynamic> err(int code, String m) => {'statusCode': code, 'body': {'status': 'error', 'message': m}};

void main() {
  late List<Map<String, dynamic>> calls;
  setUp(() {
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });
  void answer(Future<Map<String, dynamic>> Function(String e, Map<String, dynamic> q) f) {
    debugSectionRequest = (e, q) {
      calls.add({'e': e, ...q});
      return f(e, q);
    };
  }

  Future<void> show(WidgetTester t, String s) async {
    t.view.physicalSize = const Size(640, 1400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(child: MaterialApp(home: FeedSectionScreen(section: s))));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
  }

  group('available sections (feed/modules data.sections)', () {
    Map<String, dynamic> mods(dynamic sections) => {'statusCode': 200, 'body': {'status': 'success', 'data': {'sections': sections}}};
    test('only exactly 1 or true is offered, in fixed order', () async {
      answer((e, q) async => mods({'memories': 1, 'popular': 1, 'discover': 0, 'saved': '1', 'scheduled': true}));
      expect(await loadAvailableSections(), ['popular', 'scheduled', 'memories']);
    });
    test('missing block, failed read, error status and exceptions offer none', () async {
      answer((e, q) async => mods(null));
      expect(await loadAvailableSections(), isEmpty);
      answer((e, q) async => err(404, 'x'));
      expect(await loadAvailableSections(), isEmpty);
      answer((e, q) async => {'statusCode': 500, 'body': 'oops'});
      expect(await loadAvailableSections(), isEmpty);
      answer((e, q) async => throw Exception('net'));
      expect(await loadAvailableSections(), isEmpty);
      answer((e, q) async => {'statusCode': 200, 'body': {'data': {'sections': [1, 1]}}});
      expect(await loadAvailableSections(), isEmpty);
    });
  });

  testWidgets('loads page 0 of the section with offset, shows posts, no write', (t) async {
    answer((e, q) async => ok([post('1', 'first'), post('2', 'second')]));
    await show(t, 'saved');
    expect(calls, [
      {'e': 'feed/posts', 'section': 'saved', 'offset': '0'}
    ]);
    expect(find.text('first'), findsOneWidget);
    expect(find.text('second'), findsOneWidget);
    expect(find.byKey(const Key('section_more')), findsNothing);
  });

  testWidgets('load more asks the next page index, de-duplicates and drops empty ids', (t) async {
    answer((e, q) async => q['offset'] == '0' ? ok([post('1', 'first')], more: true) : ok([post('1', 'first'), post('', 'noid'), post('3', 'third')]));
    await show(t, 'popular');
    await t.tap(find.byKey(const Key('section_more')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(calls.map((c) => c['offset']), ['0', '1']);
    expect(find.text('first'), findsOneWidget);
    expect(find.text('third'), findsOneWidget);
    expect(find.text('noid'), findsNothing);
    expect(find.byKey(const Key('section_more')), findsNothing);
  });

  testWidgets('a section the site switched off (404) shows the server message, no retry loop', (t) async {
    answer((e, q) async => err(404, 'Popular posts are disabled'));
    await show(t, 'popular');
    expect(find.text('Popular posts are disabled'), findsOneWidget);
    expect(calls.length, 1);
  });

  testWidgets('a 500 shows a generic error with Retry, not the body, and retry re-asks page 0', (t) async {
    var n = 0;
    answer((e, q) async => n++ == 0 ? {'statusCode': 500, 'body': {'status': 'error', 'message': 'SQL secret'}} : ok([post('1', 'back')]));
    await show(t, 'discover');
    expect(find.text('SQL secret'), findsNothing);
    expect(find.byKey(const Key('section_error')), findsOneWidget);
    await t.tap(find.byKey(const Key('section_retry')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('back'), findsOneWidget);
    expect(calls.map((c) => c['offset']), ['0', '0']);
  });

  testWidgets('a failed next page keeps the loaded posts and offers Retry for that page', (t) async {
    var n = 0;
    answer((e, q) async {
      n++;
      if (n == 1) return ok([post('1', 'kept')], more: true);
      if (n == 2) return {'statusCode': 500, 'body': 'x'};
      return ok([post('2', 'later')]);
    });
    await show(t, 'memories');
    await t.tap(find.byKey(const Key('section_more')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('kept'), findsOneWidget);
    expect(find.byKey(const Key('section_tail_retry')), findsOneWidget);
    await t.tap(find.byKey(const Key('section_tail_retry')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('later'), findsOneWidget);
    expect(calls.map((c) => c['offset']), ['0', '1', '1']);
  });

  testWidgets('an empty list says nothing here; a 200 without status success is an error', (t) async {
    answer((e, q) async => ok([]));
    await show(t, 'scheduled');
    expect(find.byKey(const Key('section_empty')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    answer((e, q) async => {'statusCode': 200, 'body': {'data': []}});
    await show(t, 'scheduled');
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('section_error')), findsOneWidget);
  });
}
