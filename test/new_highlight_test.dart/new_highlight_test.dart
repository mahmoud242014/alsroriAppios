import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart' show Localization;
import 'package:easy_localization/src/translations.dart' show Translations;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/new_highlight_screen.dart';
import 'package:alsrori_app/utilities/story_highlights.dart';

/// The real "New highlight" flow: a title, the stories picked from the site's own choices, then the
/// create call and the add call. These tests pin the gate on save, the two writes, the site's own
/// refusal message, and that an unreadable create keeps its event id so a retry cannot make two.
void _load(Locale locale, String file) {
  final map = jsonDecode(File('assets/translations/$file').readAsStringSync()) as Map<String, dynamic>;
  Localization.load(locale, translations: Translations(map));
}

Map<String, dynamic> ok(dynamic data, {Map<String, dynamic> extra = const {}}) =>
    {'statusCode': 200, 'body': {'status': 'success', 'data': data, ...extra}};

Map<String, dynamic> story(int id) => {'media_id': id, 'story_id': id * 10, 'source': '', 'is_photo': 1};

Future<void> open(WidgetTester t) async {
  await t.pumpWidget(MaterialApp(
    home: Builder(
      builder: (c) => Scaffold(
        body: Center(
          child: ElevatedButton(
            key: const Key('open'),
            onPressed: () => Navigator.of(c).push(
                MaterialPageRoute(builder: (_) => const NewHighlightScreen())),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await t.tap(find.byKey(const Key('open')));
  for (var i = 0; i < 40 && find.byKey(const Key('highlight_title')).evaluate().isEmpty; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
  await t.pump(const Duration(milliseconds: 50));
}

TextButton saveButton(WidgetTester t) =>
    t.widget<TextButton>(find.byKey(const Key('highlight_save')));

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    _load(const Locale('en', 'US'), 'en-US.json');
  });

  testWidgets('save needs both a title and at least one story', (t) async {
    storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async =>
        ok([story(1), story(2)]);
    await open(t);
    expect(saveButton(t).onPressed, isNull, reason: 'nothing entered yet');
    await t.enterText(find.byKey(const Key('highlight_title')), 'Trip');
    await t.pump();
    expect(saveButton(t).onPressed, isNull, reason: 'a title alone has nothing to put in it');
    await t.tap(find.byKey(const Key('highlight_choice_1')));
    await t.pump();
    expect(find.byKey(const Key('highlight_picked_1')), findsOneWidget);
    expect(saveButton(t).onPressed, isNotNull);
    await t.tap(find.byKey(const Key('highlight_choice_1')));
    await t.pump();
    expect(find.byKey(const Key('highlight_picked_1')), findsNothing);
    expect(saveButton(t).onPressed, isNull, reason: 'unpicking leaves nothing to save');
  });

  testWidgets('save creates the highlight then adds the picked stories, both with an event id', (t) async {
    final calls = <Map<String, dynamic>>[];
    storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async {
      calls.add({'path': path, 'method': method, 'body': body});
      if (method == 'GET') return ok([story(3), story(4)]);
      if (path.endsWith('/create')) return ok({'highlight_id': 77, 'title': 'Trip', 'count': 0});
      return ok({'highlight_id': 77, 'title': 'Trip', 'count': 1});
    };
    await open(t);
    await t.enterText(find.byKey(const Key('highlight_title')), 'Trip');
    await t.tap(find.byKey(const Key('highlight_choice_4')));
    await t.tap(find.byKey(const Key('highlight_choice_3')));
    await t.pump();
    await t.tap(find.byKey(const Key('highlight_save')));
    for (var i = 0; i < 40 && find.byKey(const Key('highlight_title')).evaluate().isNotEmpty; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const Key('highlight_title')), findsNothing, reason: 'it closes once both writes are in');
    final create = calls.firstWhere((c) => '${c['path']}'.endsWith('/create'));
    final add = calls.firstWhere((c) => '${c['path']}'.endsWith('/add'));
    expect((create['body'] as Map)['title'], 'Trip');
    expect((create['body'] as Map)['cover_media_id'], 4, reason: 'the first pick becomes the cover');
    final eventId = (create['body'] as Map)['event_id'] as String;
    expect(eventId.length >= 8 && eventId.length <= 64, isTrue);
    expect(RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(eventId), isTrue);
    expect((add['body'] as Map)['id'], 77);
    expect(((add['body'] as Map)['media_ids'] as List).toSet(), {3, 4});
    expect((add['body'] as Map)['event_id'], isNotEmpty);
    expect((add['body'] as Map)['event_id'], isNot(eventId), reason: 'each write gets its own id');
  });

  testWidgets('the site refusal is shown as it came and the screen stays', (t) async {
    storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async {
      if (method == 'GET') return ok([story(1)]);
      return {'statusCode': 400, 'body': {'status': 'error', 'message': 'title already used'}};
    };
    await open(t);
    await t.enterText(find.byKey(const Key('highlight_title')), 'Trip');
    await t.tap(find.byKey(const Key('highlight_choice_1')));
    await t.pump();
    await t.tap(find.byKey(const Key('highlight_save')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('title already used'), findsOneWidget);
    expect(find.byKey(const Key('highlight_title')), findsOneWidget);
  });

  testWidgets('an unreadable create keeps its event id so the retry is a replay', (t) async {
    final creates = <String>[];
    var fail = true;
    storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async {
      if (method == 'GET') return ok([story(1)]);
      if (path.endsWith('/create')) {
        creates.add((body ?? {})['event_id'] as String);
        if (fail) return {'statusCode': 500, 'body': null};
        return ok({'highlight_id': 88, 'title': 'Trip'});
      }
      return ok({'highlight_id': 88, 'title': 'Trip'});
    };
    await open(t);
    await t.enterText(find.byKey(const Key('highlight_title')), 'Trip');
    await t.tap(find.byKey(const Key('highlight_choice_1')));
    await t.pump();
    await t.tap(find.byKey(const Key('highlight_save')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('highlight_error')), findsOneWidget);
    expect(creates.length, 1);
    fail = false;
    await t.tap(find.byKey(const Key('highlight_save')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(creates.length, 2);
    expect(creates[1], creates[0], reason: 'a retry must replay, not create a second highlight');
  });

  testWidgets('an unreadable add keeps its event id and does not create a second highlight', (t) async {
    final creates = <String>[];
    final adds = <String>[];
    var failAdd = true;
    storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async {
      if (method == 'GET') return ok([story(1)]);
      if (path.endsWith('/create')) {
        creates.add((body ?? {})['event_id'] as String);
        return ok({'highlight_id': 66, 'title': 'Trip'});
      }
      adds.add((body ?? {})['event_id'] as String);
      if (failAdd) return {'statusCode': 500, 'body': null};
      return ok({'highlight_id': 66, 'title': 'Trip'});
    };
    await open(t);
    await t.enterText(find.byKey(const Key('highlight_title')), 'Trip');
    await t.tap(find.byKey(const Key('highlight_choice_1')));
    await t.pump();
    await t.tap(find.byKey(const Key('highlight_save')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('highlight_error')), findsOneWidget);
    failAdd = false;
    await t.tap(find.byKey(const Key('highlight_save')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(adds.length, 2);
    expect(adds[1], adds[0], reason: 'the add must replay');
    expect(creates.length, 1, reason: 'the highlight already exists, so a retry must not create another');
  });

  testWidgets('no stories at all says so instead of showing an empty grid', (t) async {
    storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async => ok([]);
    await open(t);
    expect(find.byKey(const Key('highlight_empty')), findsOneWidget);
    expect(find.byKey(const Key('highlight_save')), findsOneWidget);
  });

  testWidgets('load more appends the next page of choices', (t) async {
    storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async {
      final offset = query?['offset'];
      if (offset == '0') return ok([story(1), story(2)], extra: {'has_more': true, 'next_offset': 30});
      return ok([story(5)]);
    };
    await open(t);
    expect(find.byKey(const Key('highlight_choice_1')), findsOneWidget);
    expect(find.byKey(const Key('highlight_choice_5')), findsNothing);
    await t.tap(find.byKey(const Key('highlight_more')));
    for (var i = 0; i < 20 && find.byKey(const Key('highlight_choice_5')).evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const Key('highlight_choice_5')), findsOneWidget);
    expect(find.byKey(const Key('highlight_choice_1')), findsOneWidget, reason: 'the first page stays');
    expect(find.byKey(const Key('highlight_more')), findsNothing, reason: 'no more pages');
  });
}
