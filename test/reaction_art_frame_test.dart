import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/widgets/post_engagement.dart';
import 'package:alsrori_app/widgets/reaction_art.dart' show reactionPngBytes;
import 'package:alsrori_app/widgets/site_reaction_art.dart';

import 'support/app_fonts.dart';

/// The reaction strip and the reactions as they are drawn now: the site's own pictures, with the
/// app's embedded copy behind them, so no face depends on a request that can fail.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    /* the translations are read once, before any tree is built: a second tree in the same file
       otherwise came up empty while it waited on the bundle */
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  for (final dark in [false]) {
    testWidgets('reaction strip and reaction row, light',
        (t) async {
      t.view.physicalSize = const Size(1170, 1500);
      t.view.devicePixelRatio = 3.0;
      addTearDown(t.view.reset);

      final comment = {
        'comment_id': 31,
        'text': 'الاكل كان حلو اوي، شكرا ليكم',
        'i_react': true,
        'i_reaction': 'love',
        'reactions_total_count': 3,
        'reaction_like': 1,
        'reaction_love': 2,
        'author_name': 'سام',
      };

      Widget screen(BuildContext context, bool dark) {
        final theme = appTheme(context: context, isDark: dark);
        return RepaintBoundary(
          key: const ValueKey('frame'),
          child: MaterialApp(
            theme: theme,
            locale: const Locale('ar', 'SA'),
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: Scaffold(
                backgroundColor: theme.colorScheme.surface,
                body: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      /* the comment's own action row plus its summary, the way a post draws them */
                      CommentActions(comment: comment, onReply: () {}),
                      const SizedBox(height: 12),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child:
                            CommentReactionSummary(comment: comment, total: 3),
                      ),
                      const SizedBox(height: 24),
                      /* every reaction the strip offers, side by side. Below the row on purpose:
                         the strip opens over the top of the screen, and anything up there shows
                         through the pill's shadow and reads as a second face. */
                      Wrap(spacing: 10, runSpacing: 10, children: [
                        for (final type in const [
                          'like',
                          'love',
                          'haha',
                          'wow',
                          'sad',
                          'angry',
                          'yay'
                        ])
                          SiteReactionImage(
                              key: ValueKey('face_$type'),
                              type: type,
                              size: 30),
                      ]),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }

      final mode = dark ? 'dark' : 'light';
      await t.pumpWidget(EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(builder: (context) => screen(context, dark)),
      ));

      /* the translations and the pictures are real bytes read from the bundle: both need real
         time, not just pumped frames, or the frame is captured before anything has decoded */
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 500)));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 120));
      }

      Future<void> shot(String file) async {
        final boundary = t.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('frame')));
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2.0);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(file).writeAsBytes(bytes!.buffer.asUint8List());
        });
      }

      /* decode the embedded bytes for real before the frame is taken: pumped frames alone leave
         the pictures blank in the shot even though the app draws them fine */
      await t.runAsync(() async {
        final ctx = t.element(find.byKey(const ValueKey('face_like')));
        for (final type in const ['like', 'love', 'haha', 'wow', 'sad', 'angry', 'yay']) {
          final bytes = reactionPngBytes(type);
          if (bytes != null) await precacheImage(MemoryImage(bytes), ctx);
        }
      });
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const ValueKey('face_love')), findsOneWidget);
      await shot('/downloads/react_row_$mode.png');

      /* the strip itself, opened from the comment's own button */
      await t.tap(find.byKey(const ValueKey('cl-31')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('reaction_strip')), findsOneWidget);
      for (final type in const [
        'like',
        'love',
        'haha',
        'wow',
        'sad',
        'angry',
        'yay'
      ]) {
        expect(find.byKey(Key('reaction_item_$type')), findsOneWidget);
      }
      await shot('/downloads/react_strip_$mode.png');
    });
  }
}
