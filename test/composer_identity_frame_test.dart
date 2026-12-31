import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/identity_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/utilities/managed_pages.dart';
import 'package:alsrori_app/utilities/speaking_identity.dart';
import 'package:alsrori_app/widgets/feed_greeting.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';

import 'support/app_fonts.dart';

/// The identity switch is a switch of the app, not of a sheet: the greeting names whoever speaks and
/// the composer's face is theirs. Two pictures, the same two widgets, only the identity changed.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('the greeting and the composer follow the identity, person then page', (t) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(1170, 700);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    final container = ProviderContainer(overrides: [userProvider.overrideWith(_Me.new)]);
    addTearDown(container.dispose);

    await t.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(builder: (context) {
          return RepaintBoundary(
            key: const ValueKey('frame'),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: const Locale('ar', 'SA'),
              localizationsDelegates: context.localizationDelegates,
              supportedLocales: context.supportedLocales,
              home: Directionality(
                textDirection: ui.TextDirection.rtl,
                child: Scaffold(
                  backgroundColor: Theme.of(context).colorScheme.surface,
                  body: Consumer(builder: (context, ref, _) {
                    final who = ref.watch(speakingIdentityProvider);
                    return Column(children: [
                      FeedGreeting(name: who.name),
                      const PostComposerBar(),
                    ]);
                  }),
                ),
              ),
            ),
          );
        }),
      ),
    ));
    /* the bundle loads from the asset bundle asynchronously: until it has, EasyLocalization draws
       nothing, which is the empty tree a single pump leaves behind */
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }

    Future<void> shot(String path) async {
      final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(path).writeAsBytes(bytes!.buffer.asUint8List());
      });
    }

    /* the person */
    expect(find.textContaining('محمود'), findsWidgets,
        reason: 'the greeting names the person while the person speaks');
    await shot('/downloads/composer_identity_person.png');

    /* the page, chosen the way the menu chooses it */
    await t.runAsync(() => container.read(activeIdentityProvider.notifier).use(
        const ManagedPage(id: '1', name: 'Alsrori', picture: '')));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.textContaining('Alsrori'), findsWidgets,
        reason: 'the greeting names the page the app now speaks as');
    expect(find.byType(CircleAvatar), findsWidgets, reason: 'the row still draws a face');
    await shot('/downloads/composer_identity_page.png');
  });
}

class _Me extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'user_id': 7,
        'user_fullname': 'محمود علي',
        'user_name': 'mahmoud',
        /* no picture: this frame proves the name and the row, and a network image would need the
           cache plugin and a timer of its own. The picture is asserted in composer_identity_test */
        'user_picture': '',
      };
}
