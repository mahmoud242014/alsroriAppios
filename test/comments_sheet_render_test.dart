import 'dart:io';
import 'dart:ui' as ui;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/widgets/post_engagement.dart';

Future<void> _loadFonts() async {
  final root =
      '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts';
  Future<ByteData> bd(String f) async =>
      ByteData.sublistView(await File('$root/$f').readAsBytes());
  await (FontLoader('Roboto')
        ..addFont(bd('Roboto-Regular.ttf'))
        ..addFont(bd('Roboto-Medium.ttf'))
        ..addFont(bd('Roboto-Bold.ttf')))
      .load();
  await (FontLoader('MaterialIcons')..addFont(bd('MaterialIcons-Regular.otf')))
      .load();
  final f = FontLoader('Tajawal');
  for (final e in Directory('assets/fonts')
      .listSync(recursive: true)
      .whereType<File>()
      .where((e) => e.path.contains('Tajawal') && e.path.endsWith('.ttf'))) {
    f.addFont(Future.value(ByteData.sublistView(e.readAsBytesSync())));
  }
  await f.load();
}

final _comments = [
  {
    'comment_id': '1',
    'author_name': 'مصراوي Masrawy',
    'text_plain': 'ضبط المتهم المتسبب في وقوع حادث الطريق الدائري بالوراق',
    'replies': '1',
    'reactions_total_count': '14',
    'time': '2d'
  },
  {
    'comment_id': '2',
    'author_name': 'Mahmoud Elgamal',
    'text_plain':
        'قضية ضبط المتهم شئ بسيط ولكن القضية الرئيسية والهامة هي معرفة السبب الرئيسي والجزري للحريق والانفجار الذي حدث للوقوف عليه وذلك لمنعه مستقبلا وعدم حدوثه',
    'replies': '0',
    'reactions_total_count': '0'
  },
  {
    'comment_id': '3',
    'author_name': 'سنا ابراهيم',
    'text_plain': 'ربنا يحفظ الجميع',
    'replies': '0',
    'reactions_total_count': '2'
  },
];

class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() =>
      {'user_id': '1', 'user_fullname': 'محمود علي', 'user_picture': ''};
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    await _loadFonts();
  });

  {
    testWidgets(
        'comments sheet, Arabic 320 px, keyboard open and reply composer, light then dark',
        (t) async {
      final darkN = ValueNotifier(false);
      commentRepliesFetcher = (id) async => {
            'statusCode': 200,
            'body': {
              'data': [
                {
                  'comment_id': '11',
                  'author_name': 'Hana Ali',
                  'text_plain': 'رد أول على التعليق',
                  'replies': '0',
                  'reactions_total_count': '1'
                },
                {
                  'comment_id': '12',
                  'author_name': 'Omar',
                  'text_plain': 'رد ثان',
                  'replies': '0',
                  'reactions_total_count': '0'
                },
              ]
            }
          };
      final prev = FlutterError.onError;
      FlutterError.onError = (d) {
        final m = d.exceptionAsString();
        if (!m.contains('statusCode') && !m.contains('HttpException'))
          prev?.call(d);
      };
      addTearDown(() => FlutterError.onError = prev);
      t.view.devicePixelRatio = 2;
      t.view.physicalSize = const Size(320 * 2.0, 700 * 2.0);
      addTearDown(t.view.reset);
      addTearDown(t.view.resetViewInsets);
      final shot = GlobalKey();
      await t.pumpWidget(EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(
          builder: (context) => ProviderScope(
            overrides: [
              userProvider.overrideWith(() => _U()),
              postCommentsProvider.overrideWith((ref, id) async => _comments)
            ],
            child: ValueListenableBuilder<bool>(
                valueListenable: darkN,
                builder: (context, dark, _) => MaterialApp(
                      locale: context.locale,
                      supportedLocales: context.supportedLocales,
                      localizationsDelegates: context.localizationDelegates,
                      debugShowCheckedModeBanner: false,
                      theme: ThemeData(
                          fontFamily: 'Tajawal',
                          useMaterial3: true,
                          brightness:
                              dark ? Brightness.dark : Brightness.light),
                      builder: (c, ch) =>
                          RepaintBoundary(key: shot, child: ch!),
                      home: Builder(
                          builder: (ctx) => Scaffold(
                              body: Center(
                                  child: ElevatedButton(
                                      onPressed: () =>
                                          showCommentsSheet(ctx, '27'),
                                      child: const Text('open'))))),
                    )),
          ),
        ),
      ));
      // translations load over real async file I/O; give it real time before pumping
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      for (final dark in [false, true]) {
        darkN.value = dark;
        await t.pump(const Duration(milliseconds: 300));
        await t.tap(find.text('open'));
        await t.pump(const Duration(milliseconds: 500));
        await t.pump(const Duration(milliseconds: 500));
        Future<void> save(String n) async {
          final bytes = await t.runAsync(() async {
            final b = shot.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
            return (await (await b.toImage(pixelRatio: 1.5))
                    .toByteData(format: ui.ImageByteFormat.png))!
                .buffer
                .asUint8List();
          });
          File('/downloads/comments_${n}_${dark ? 'dark' : 'light'}.png')
              .writeAsBytesSync(bytes!);
        }

        await save('closed');
        /* loaded replies: the thread line wraps each reply */
        await t.tap(find.byKey(const ValueKey('vr-1')));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const ValueKey('thread-11')), findsOneWidget,
            reason: 'loaded reply is drawn inside the thread line');
        expect(find.byKey(const ValueKey('thread-12')), findsOneWidget);
        expect(find.byKey(const ValueKey('thread-1')), findsNothing,
            reason: 'top-level comments have no thread line');
        await save('replies');
        /* reply to the first comment, then open the keyboard (simulated inset) */
        await t.tap(find.byKey(const ValueKey('cr-1')));
        await t.pump();
        t.view.viewInsets = const FakeViewPadding(bottom: 300 * 2.0);
        await t.pump(const Duration(milliseconds: 400));
        final field = find.byType(TextField);
        expect(find.textContaining('محمود علي'), findsWidgets,
            reason: 'composer pill says who comments');
        final fieldRect = t.getRect(field);
        final kbTop = 700.0 - 300;
        expect(fieldRect.bottom, lessThanOrEqualTo(kbTop),
            reason: 'composer stays above the keyboard');
        expect(fieldRect.top, greaterThan(0));
        expect(t.getRect(find.byType(ListView).first).height, greaterThan(250),
            reason:
                'room for comments above the composer with the keyboard open');
        expect(find.byKey(const ValueKey('cancel-compose')), findsOneWidget);
        final firstComment = t.getRect(find.text('مصراوي Masrawy'));
        expect(firstComment.bottom, lessThan(fieldRect.top),
            reason:
                'first visible comment is above the composer, not under it');
        await save('keyboard_reply');

        t.view.resetViewInsets();
        await t.pump(const Duration(milliseconds: 300));
        Navigator.of(t.element(find.byType(TextField))).pop();
        await t.pump(const Duration(seconds: 1));
        await t.pump(const Duration(seconds: 1));
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 30));
    });
  }
}
