import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/utilities/managed_pages.dart';
import 'package:alsrori_app/widgets/post_engagement.dart';

/* the bundle loader completes only for the first EasyLocalization instance in a test file */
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

const _c = {'comment_id': '1', 'author_name': 'Ann', 'text_plain': 'hi', 'text': 'hi', 'replies': '0', 'reactions_total_count': '0', 'author_id': '9', 'user_id': '9', 'edit_comment': false, 'delete_comment': false};

/// Commenting as yourself or as a page you administer, like the site: the choice is in the composer,
/// it is sent with the comment, and the row that appears is the one the server wrote back.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });

  late List<Map<String, dynamic>> calls;
  late Map<String, dynamic> answer;

  /// How long the comments read takes. The row drawn for a just-posted comment is replaced as soon
  /// as the re-read lands, so a test that looks at that row holds the read back a little.
  Duration readDelay = Duration.zero;

  setUp(() {
    calls = [];
    managedPagesRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': [
              {'page_id': '12', 'page_name': 'Cairo Bites', 'page_picture': 'https://x/p.jpg'},
              {'page_id': '13', 'page_name': 'Alsrori', 'page_picture': ''},
            ]
          }
        };
    commentSender = (path, body) async {
      calls.add({'path': path, 'body': body});
      return answer;
    };
  });

  tearDown(() {
    managedPagesRequest = () => throw UnimplementedError();
    readDelay = Duration.zero;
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
              if (readDelay > Duration.zero) {
                await Future<void>.delayed(readDelay);
              }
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
  }

  testWidgets('the composer shows who it will comment as, and the pages are all offered', (t) async {
    await open(t);

    expect(find.byKey(const ValueKey('comment_identity_bar')), findsOneWidget);
    /* the composer's hint says the same words, so the bar's own label is the one checked */
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('comment_identity_bar')),
            matching: find.text('Comment as Me')),
        findsOneWidget);

    await t.tap(find.byKey(const ValueKey('comment_identity_bar')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const ValueKey('comment_identity_me')), findsOneWidget);
    expect(find.byKey(const ValueKey('comment_identity_page_12')), findsOneWidget);
    expect(find.byKey(const ValueKey('comment_identity_page_13')), findsOneWidget);
    expect(find.text('Cairo Bites'), findsOneWidget);
  });

  testWidgets('a comment written as a page carries as_page and is drawn as the page', (t) async {
    readDelay = const Duration(milliseconds: 600);
    /* the server's own row: what it says is what is drawn */
    answer = {
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'comment': {
            'comment_id': '9001',
            'author_name': 'Cairo Bites',
            'author_picture': 'https://x/p.jpg',
            'text_plain': 'from the page',
            'text': 'from the page',
            'author_id': '12',
          }
        }
      }
    };
    await open(t);

    await t.tap(find.byKey(const ValueKey('comment_identity_bar')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byKey(const ValueKey('comment_identity_page_12')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));

    expect(find.text('Comment as Cairo Bites'), findsOneWidget);

    await t.enterText(find.byType(TextField).last, 'from the page');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('send-comment')));
    await t.pump();
    /* short: the row drawn for the posted comment is replaced by the re-read, and this test is
       about the row the answer produced */
    await t.pump(const Duration(milliseconds: 80));

    expect(calls.length, 1);
    expect(calls.single['path'], 'feed/comment');
    expect(calls.single['body']['as_page'], '12');
    expect(calls.single['body']['message'], 'from the page');
    /* the row on screen is the server's: its id, its name */
    expect(find.text('from the page'), findsOneWidget);
    /* let the held-back read land, so no timer is left running at the end of the test */
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('choosing yourself sends no as_page at all', (t) async {
    readDelay = const Duration(milliseconds: 600);
    answer = {
      'statusCode': 200,
      'body': {'status': 'success', 'data': <String, dynamic>{}},
    };
    await open(t);

    await t.enterText(find.byType(TextField).last, 'as me');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('send-comment')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 80));

    expect(calls.length, 1);
    expect(calls.single['body'].containsKey('as_page'), isFalse);
    /* no answer carrying a comment: the person's own name is drawn, not a page's */
    expect(find.text('as me'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('a person with no pages sees no selector', (t) async {
    managedPagesRequest = () async => {
          'statusCode': 200,
          'body': {'status': 'success', 'data': <dynamic>[]}
        };
    await open(t);

    expect(find.byKey(const ValueKey('comment_identity_bar')), findsNothing);
  });

  testWidgets('a page the site refuses (403) is dropped and the text stays', (t) async {
    readDelay = const Duration(milliseconds: 600);
    answer = {
      'statusCode': 403,
      'body': {'status': 'error', 'code': 403, 'message': 'not an admin'},
    };
    await open(t);

    await t.tap(find.byKey(const ValueKey('comment_identity_bar')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byKey(const ValueKey('comment_identity_page_12')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));

    await t.enterText(find.byType(TextField).last, 'refused one');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('send-comment')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 120));

    /* the identity goes back to the person, and the words are still there to send again */
    expect(find.text('Comment as Me'), findsWidgets);
    expect(find.text('refused one'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('a page list that cannot be read leaves the selector out', (t) async {
    managedPagesRequest = () async => {'statusCode': 500, 'body': {'status': 'error'}};
    await open(t);

    expect(find.byKey(const ValueKey('comment_identity_bar')), findsNothing);
  });
}
