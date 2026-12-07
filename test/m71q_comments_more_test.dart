import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/widgets/post_engagement.dart' show showCommentsSheet;

/* The "Load more" button under a comment list. The defect the device report showed: one comment and
   a button that loads nothing. The sheet is handed the post's own comment count now, so the button
   is drawn only when the page it has is smaller than that count. Fixtures only, no live site. */

final _oneComment = [
  {'comment_id': 'c1', 'text': 'وحيد', 'user_name': 'A', 'user_photo': '', 'replies': []},
];

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    ByteData tj(List<int> b) => ByteData.sublistView(Uint8List.fromList(b));
    await (FontLoader('Tajawal')
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Regular.ttf').readAsBytes().then(tj))
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Bold.ttf').readAsBytes().then(tj)))
        .load();
    final mi =
        '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    await (FontLoader('MaterialIcons')..addFont(File(mi).readAsBytes().then(tj))).load();
  });

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  Future<void> open(WidgetTester t, {int? total}) async {
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = const Size(640, 1400);
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(
        builder: (context) => ProviderScope(
          overrides: [postCommentsProvider.overrideWith((ref, id) async => _oneComment)],
          child: MaterialApp(
            key: ValueKey('phase-$total'),
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            theme: ThemeData(fontFamily: 'Tajawal'),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showCommentsSheet(ctx, '27', totalComments: total),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('open'));
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 600));
  }

  /* One widget test for all three phases: EasyLocalization builds its tree once per process, so a
     second testWidgets in the same file pumps an empty app. */
  testWidgets('Load more follows the comment count the server reports', (t) async {
    await open(t, total: 1);
    expect(find.text('وحيد'), findsOneWidget, reason: 'the comment itself is on screen');
    expect(find.byKey(const Key('comments_load_more')), findsNothing,
        reason: 'the page already holds every comment the server reports');

    await open(t, total: 5);
    expect(find.byKey(const Key('comments_load_more')), findsOneWidget,
        reason: 'four comments are not on screen, so there is something to load');

    await open(t);
    expect(find.byKey(const Key('comments_load_more')), findsOneWidget,
        reason: 'an unknown count keeps the old behaviour');

    await t.pumpWidget(const SizedBox());
  });
}
