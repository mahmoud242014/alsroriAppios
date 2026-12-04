import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/widgets/post_engagement.dart';

class _DiskAssetLoader extends AssetLoader {
  const _DiskAssetLoader();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final code = '${locale.languageCode}-${locale.countryCode}';
    return Map<String, dynamic>.from(jsonDecode(await File('$path/$code.json').readAsString()) as Map);
  }
}

class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() => {'user_id': '1', 'user_fullname': 'Me', 'user_picture': ''};
}

const _c = {'comment_id': '1', 'author_name': 'Ann', 'text_plain': 'hi', 'text': 'hi', 'replies': '0', 'reactions_total_count': '0', 'author_id': '1', 'user_id': '1', 'edit_comment': true, 'delete_comment': true};

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });

  late List<List<dynamic>> calls;
  late Future<Map<String, dynamic>> Function(String, Map<String, dynamic>) next;

  setUp(() {
    calls = [];
    commentSendTimeout = const Duration(seconds: 20);
    commentSender = (path, body) {
      calls.add([path, body]);
      return next(path, body);
    };
    commentPhotoUploader = null;
    commentVoiceUploader = null;
    commentOptionsFetcher = () async => {'statusCode': 200, 'body': {'data': {'comments_photos_enabled': 1, 'comment_voice_enabled': 1}}};
  });
  tearDown(() {
    commentPhotoUploader = null;
    commentVoiceUploader = null;
  });

  Future<void> open(WidgetTester t, {bool replies = false}) async {
    t.view.physicalSize = const Size(900, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('en', 'US')],
      path: 'assets/translations',
      assetLoader: const _DiskAssetLoader(),
      fallbackLocale: const Locale('en', 'US'),
      startLocale: const Locale('en', 'US'),
      child: Builder(
        builder: (context) => ProviderScope(
          overrides: [
            userProvider.overrideWith(() => _U()),
            postCommentsProvider.overrideWith((ref, id) async => <dynamic>[replies ? {..._c, 'replies': '3', 'edit_comment': false, 'delete_comment': false} : _c]),
          ],
          child: MaterialApp(
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            home: Builder(
                builder: (ctx) => Scaffold(
                    body: Center(
                        child: ElevatedButton(
                            onPressed: () => showCommentsSheet(ctx, '27'), child: const Text('open'))))),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 40 && find.text('open').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    await t.tap(find.text('open'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
  }

  Future<void> tapSend(WidgetTester t) async {
    await t.tap(find.byKey(const ValueKey('send-comment')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
  }

  testWidgets('a photo comment sends the pending source and needs no text', (t) async {
    next = (p, b) async => {'statusCode': 200, 'body': {'status': 'success', 'message': 'ok', 'data': []}};
    await open(t);
    commentPhotoUploader = (ctx) async => 'photos/2026/12/c1.jpg';
    await t.tap(find.byKey(const ValueKey('comment_attach_photo')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('comment_photo_chip')), findsOneWidget);
    await tapSend(t);
    expect(calls.length, 1, reason: 'media alone is a complete comment');
    expect(calls[0][0], 'feed/comment');
    expect(calls[0][1]['photo'], 'photos/2026/12/c1.jpg');
    expect(calls[0][1].containsKey('voice_note'), isFalse);
    expect(find.byKey(const Key('comment_photo_chip')), findsNothing, reason: 'attachment cleared after a confirmed send');
  });

  testWidgets('a voice note on a reply sends voice_note with reply_to', (t) async {
    next = (p, b) async => {'statusCode': 200, 'body': {'status': 'success', 'message': 'ok', 'data': []}};
    await open(t);
    await t.tap(find.text('Reply').first);
    await t.pump();
    commentVoiceUploader = (ctx) async => 'voice/2026/12/v1.m4a';
    await t.tap(find.byKey(const ValueKey('comment_attach_voice')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('comment_voice_chip')), findsOneWidget);
    await tapSend(t);
    expect(calls.length, 1);
    expect(calls[0][1]['voice_note'], 'voice/2026/12/v1.m4a');
    expect(calls[0][1]['reply_to'], '1');
  });

  testWidgets('nothing typed and nothing attached sends nothing', (t) async {
    next = (p, b) async => {'statusCode': 200, 'body': {'status': 'success', 'message': 'ok', 'data': []}};
    await open(t);
    await tapSend(t);
    expect(calls, isEmpty, reason: 'the site refuses an empty comment; no request leaves the phone');
  });

  testWidgets('an unknown outcome keeps the attachment and never resends by itself', (t) async {
    next = (p, b) async => {'statusCode': 500, 'body': {'status': 'error'}};
    await open(t);
    commentPhotoUploader = (ctx) async => 'photos/2026/12/c2.jpg';
    await t.tap(find.byKey(const ValueKey('comment_attach_photo')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await tapSend(t);
    expect(calls.length, 1);
    expect(find.byKey(const Key('comment_photo_chip')), findsOneWidget, reason: 'attachment kept for the retry decision');
    await t.pump(const Duration(seconds: 5));
    expect(calls.length, 1, reason: 'never resent by itself');
  });

  testWidgets('editing is text only: attach buttons hidden', (t) async {
    next = (p, b) async => {'statusCode': 200, 'body': {'status': 'success', 'message': 'ok', 'data': []}};
    await open(t);
    await t.tap(find.byKey(const ValueKey('cm-1')));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const ValueKey('cm-edit')));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('comment_attach_photo')), findsNothing);
    expect(find.byKey(const ValueKey('comment_attach_voice')), findsNothing);
  });

  testWidgets('gates: both off, photo only, voice only, unreadable all keep the right buttons hidden', (t) async {
    next = (p, b) async => {'statusCode': 200, 'body': {'status': 'success', 'data': []}};
    Future<void> check(Future<Map<String, dynamic>> Function() f, bool photo, bool voice) async {
      commentOptionsFetcher = f;
      await open(t);
      expect(find.byKey(const ValueKey('comment_attach_photo')).evaluate().isNotEmpty, photo);
      expect(find.byKey(const ValueKey('comment_attach_voice')).evaluate().isNotEmpty, voice);
      Navigator.of(t.element(find.byType(TextField).first), rootNavigator: true).pop();
      await t.pumpAndSettle();
    }
    Map<String, dynamic> o(int p, int v) => {'statusCode': 200, 'body': {'data': {'comments_photos_enabled': p, 'comment_voice_enabled': v}}};
    await check(() async => o(0, 0), false, false);
    await check(() async => o(1, 0), true, false);
    await check(() async => o(0, 1), false, true);
    await check(() async => {'statusCode': 500, 'body': {}}, false, false);
    await check(() async => throw Exception('x'), false, false);
  });

  testWidgets('replies: has_more shows More replies, page index 1 is requested, last page hides it', (t) async {
    next = (p, b) async => {'statusCode': 200, 'body': {'status': 'success', 'data': []}};
    Map<String, dynamic> rep(int i) => {..._c, 'comment_id': 'r$i', 'author_name': 'Rep$i', 'text_plain': 'reply$i', 'text': 'reply$i', 'replies': '0', 'edit_comment': false, 'delete_comment': false};
    commentRepliesFetcher = (id) async => {'statusCode': 200, 'body': {'data': [rep(1)], 'has_more': true}};
    final pages = <int>[];
    commentRepliesPageFetcher = (id, page) async {
      pages.add(page);
      return {'statusCode': 200, 'body': {'data': [rep(10 + page)], 'has_more': page < 2}};
    };
    await open(t, replies: true);
    await t.tap(find.byKey(const ValueKey('vr-1')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('reply1'), findsOneWidget);
    expect(find.byKey(const ValueKey('mr-1')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('mr-1')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(pages, [1]);
    expect(find.text('reply11'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('mr-1')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(pages, [1, 2]);
    expect(find.text('reply12'), findsOneWidget);
    expect(find.byKey(const ValueKey('mr-1')), findsNothing);
  });
}
