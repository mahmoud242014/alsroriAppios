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

/* the bundle loader completes only for the first EasyLocalization instance in a test file: read from disk */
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
  late int reads;
  var failReads = false;
  late Future<Map<String, dynamic>> Function(String, Map<String, dynamic>) next;

  setUp(() {
    calls = [];
    reads = 0;
    commentSendTimeout = const Duration(seconds: 20);
    commentSender = (path, body) {
      calls.add([path, body]);
      return next(path, body);
    };
  });

  Future<void> open(WidgetTester t) async {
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
            postCommentsProvider.overrideWith((ref, id) async {
              reads++;
              if (failReads) throw Exception('read down');
              return <dynamic>[_c];
            })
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

  Future<void> type(WidgetTester t, String s) async {
    await t.enterText(find.byType(TextField).last, s);
    await t.pump();
  }

  Future<void> tapSend(WidgetTester t) async {
    await t.tap(find.byKey(const ValueKey('send-comment')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
  }

  const unsureText = 'Not confirmed as posted. Your text is kept. Check the comments before sending it again.';
  const retryText = 'Could not post your comment. Your text is kept, tap send to retry.';

  testWidgets('HTTP 500 on a new comment: unknown outcome, text kept, comments re-read, deliberate resend asks first', (t) async {
    next = (p, b) async => {'statusCode': 500, 'body': {'status': 'error', 'message': 'x'}};
    await open(t);
    final before = reads;
    await type(t, 'hello there');
    await tapSend(t);
    expect(calls.length, 1);
    expect(find.text(unsureText), findsOneWidget);
    expect(find.text('hello there'), findsOneWidget, reason: 'text kept');
    expect(reads, greaterThan(before), reason: 'comments re-read so a stored comment shows');
    await t.pump(const Duration(seconds: 5));
    expect(calls.length, 1, reason: 'never resent by itself');
    /* deliberate resend: warning first, nothing sent until confirmed */
    await tapSend(t);
    expect(find.byKey(const Key('comment_resend_dialog')), findsOneWidget);
    expect(calls.length, 1);
    await t.tap(find.byKey(const Key('comment_resend_cancel')));
    await t.pump(const Duration(milliseconds: 500));
    expect(calls.length, 1);
    expect(find.text('hello there'), findsOneWidget);
    next = (p, b) async => {'statusCode': 200, 'body': {'status': 'success', 'message': 'ok', 'data': []}};
    await tapSend(t);
    await t.tap(find.byKey(const Key('comment_resend_confirm')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(calls.length, 2);
    expect(find.text('hello there'), findsNothing, reason: 'cleared after a confirmed success');
    expect(find.text(unsureText), findsNothing);
  });

  testWidgets('no answer within the timeout: unknown outcome, text kept', (t) async {
    commentSendTimeout = const Duration(milliseconds: 200);
    final never = Completer<Map<String, dynamic>>();
    next = (p, b) => never.future;
    await open(t);
    await type(t, 'slow one');
    await t.tap(find.byKey(const ValueKey('send-comment')));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text(unsureText), findsOneWidget);
    expect(find.text('slow one'), findsOneWidget);
    expect(calls.length, 1);
  });

  testWidgets('HTTP 400: known rejection, plain retry without the duplicate warning', (t) async {
    next = (p, b) async => {'statusCode': 400, 'body': {'status': 'error', 'message': 'no'}};
    await open(t);
    await type(t, 'rejected');
    await tapSend(t);
    expect(find.text(retryText), findsOneWidget);
    expect(find.text(unsureText), findsNothing);
    await tapSend(t);
    expect(find.byKey(const Key('comment_resend_dialog')), findsNothing);
    expect(calls.length, 2, reason: 'a rejected comment was not stored, a retry is safe');
  });

  for (final c in <String, Map<String, dynamic>>{
    '200 with a non-map body': {'statusCode': 200, 'body': 'ok'},
    '200 without status success': {'statusCode': 200, 'body': {'data': []}},
    '200 with a list body': {'statusCode': 200, 'body': []},
    '429 from a proxy (no API error shape)': {'statusCode': 429, 'body': 'slow down'},
    '400 with a malformed body': {'statusCode': 400, 'body': null},
    '502 html-ish': {'statusCode': 502, 'body': {}},
  }.entries) {
    testWidgets('new comment, ${c.key}: unknown outcome, text kept, resend asks first', (t) async {
      next = (p, b) async => c.value;
      await open(t);
      await type(t, 'maybe stored');
      await tapSend(t);
      expect(find.text(unsureText), findsOneWidget);
      expect(find.text('maybe stored'), findsOneWidget);
      expect(find.text(retryText), findsNothing);
      await tapSend(t);
      expect(find.byKey(const Key('comment_resend_dialog')), findsOneWidget);
      expect(calls.length, 1);
    });
  }

  testWidgets('API rejection shapes 401/403/404 are known: plain retry, no warning', (t) async {
    for (final code in [401, 403, 404]) {
      next = (p, b) async => {'statusCode': code, 'body': {'status': 'error', 'message': 'm'}};
      await open(t);
      await type(t, 'x$code');
      await tapSend(t);
      expect(find.text(retryText), findsOneWidget, reason: '$code');
      expect(find.text(unsureText), findsNothing, reason: '$code');
      await t.pumpWidget(const SizedBox());
      await t.pump();
    }
  });

  testWidgets('re-read failure after an unknown outcome: notice and text survive, nothing thrown', (t) async {
    next = (p, b) async => {'statusCode': 500, 'body': {'status': 'error', 'message': 'x'}};
    await open(t);
    failReads = true;
    await type(t, 'keep me');
    await tapSend(t);
    expect(find.text(unsureText), findsOneWidget);
    expect(find.text('keep me'), findsOneWidget);
    expect(calls.length, 1);
    failReads = false;
  });

  testWidgets('replies re-read failure after an unknown reply send is quiet (no snackbar over the composer)', (t) async {
    next = (p, b) async => {'statusCode': 500, 'body': {'status': 'error', 'message': 'x'}};
    commentRepliesFetcher = (id) async => throw Exception('down');
    await open(t);
    await t.tap(find.text('Reply').first);
    await t.pump();
    await type(t, 'reply text');
    await tapSend(t);
    expect(find.text(unsureText), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(calls.single[1]['reply_to'], '1');
  });

  testWidgets('resend consent is per text and target: changing either does not inherit the warning', (t) async {
    next = (p, b) async => {'statusCode': 500, 'body': {'status': 'error', 'message': 'x'}};
    await open(t);
    await type(t, 'first');
    await tapSend(t);
    expect(find.text(unsureText), findsOneWidget);
    /* typing clears the stale notice */
    await type(t, 'second');
    expect(find.text(unsureText), findsNothing);
    await tapSend(t);
    expect(find.byKey(const Key('comment_resend_dialog')), findsNothing, reason: 'a different comment is not a resend');
    expect(calls.length, 2);
    /* going back to the first text is a resend again */
    await type(t, 'first');
    await tapSend(t);
    expect(find.byKey(const Key('comment_resend_dialog')), findsOneWidget);
    expect(calls.length, 2);
    await t.tap(find.byKey(const Key('comment_resend_cancel')));
    await t.pump(const Duration(milliseconds: 500));
    /* same text to a different target (a reply) is a different comment */
    await t.tap(find.text('Reply').first);
    await t.pump();
    await tapSend(t);
    expect(find.byKey(const Key('comment_resend_dialog')), findsNothing);
    expect(calls.length, 3);
  });

  const editUnsure = 'Not confirmed as saved. Your edit is kept. Check the comment before saving again. People mentioned in it might be notified twice.';
  testWidgets('edit: unknown outcome keeps the edit, warns about possible repeat mention notices, never auto-resends; a 400 is a plain retry', (t) async {
    next = (p, b) async => {'statusCode': 500, 'body': {'status': 'error', 'message': 'x'}};
    await open(t);
    await t.tap(find.byKey(const ValueKey('cm-1')));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const ValueKey('cm-edit')));
    await t.pump(const Duration(milliseconds: 500));
    await type(t, 'edited');
    await tapSend(t);
    expect(calls.single[0], 'feed/comment/edit');
    expect(find.text(editUnsure), findsOneWidget);
    expect(find.text(retryText), findsNothing);
    expect(find.text('edited'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    expect(calls.length, 1);
    next = (p, b) async => {'statusCode': 400, 'body': {'status': 'error', 'message': 'x'}};
    await tapSend(t);
    expect(find.byKey(const Key('comment_resend_dialog')), findsNothing);
    expect(find.text(retryText), findsOneWidget);
    expect(find.text(editUnsure), findsNothing);
    expect(calls.length, 2);
  });
}
