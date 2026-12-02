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
  Map<String, dynamic> build() => {'user_id': '1', 'user_fullname': 'Me', 'user_picture': '', 'user_verified': '1'};
}

const _c = {'comment_id': '1', 'author_name': 'Ann', 'text_plain': 'hi', 'text': 'hi', 'replies': '0', 'reactions_total_count': '0', 'author_id': '2', 'user_id': '2'};

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });

  late int reads;
  Completer<List<dynamic>>? pending;

  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(900, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    reads = 0;
    pending = null;
    commentSender = (path, body) async => {'statusCode': 200, 'body': {'status': 'success', 'data': {}}};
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
              if (reads > 1) return (pending = Completer<List<dynamic>>()).future;
              return <dynamic>[_c];
            }),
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
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await t.pump();
  }

  testWidgets('a confirmed send shows the comment at once, while the quiet re-read still hangs; one copy after it lands', (t) async {
    await open(t);
    expect(find.text('hi'), findsOneWidget); /* the loaded comment */
    await t.enterText(find.byType(TextField).last, 'fresh one');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('send-comment')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('fresh one'), findsOneWidget); /* visible without waiting for the re-read */
    expect(t.getTopLeft(find.text('fresh one')).dy < t.getTopLeft(find.text('hi')).dy, isTrue,
        reason: 'the optimistic copy belongs at the top of the list, above the older comments');
    expect(pending, isNotNull, reason: 'the quiet re-read must still be hanging for this test to prove timing');
    /* the re-read lands with the stored row: the local copy is dropped, no duplicate */
    pending!.complete(<dynamic>[
      {'comment_id': '2', 'author_name': 'Me', 'text_plain': 'fresh one', 'text': 'fresh one', 'replies': '0', 'reactions_total_count': '0', 'author_id': '1', 'user_id': '1'},
      _c,
    ]);
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('fresh one'), findsOneWidget);
    expect(find.text('hi'), findsOneWidget);
  });

  testWidgets('a refresh keeps the cached list on screen instead of a spinner', (t) async {
    await open(t);
    expect(find.text('hi'), findsOneWidget);
    /* force a hanging refresh (the send path invalidates after any send; here we send) */
    await t.enterText(find.byType(TextField).last, 'x');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('send-comment')));
    await t.pump();
    expect(find.text('hi'), findsOneWidget); /* old comment still visible during the refresh */
    expect(find.byType(ListView), findsWidgets); /* the list stayed - no full-screen loader replaced it */
  });
}
