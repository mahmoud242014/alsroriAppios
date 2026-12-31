import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/identity_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/utilities/managed_pages.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';

import 'support/app_fonts.dart';

/// The composer's face is the speaker's, not the account's: a post written as a page is published as
/// it, so the row above the input box has to show the page's picture.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('the composer draws the page face while the page speaks', (t) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        userProvider.overrideWith(_Me.new),
        activeIdentityProvider.overrideWith(_Page.new),
      ],
      child: EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(builder: (context) {
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('ar', 'SA'),
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            home: const Directionality(
              textDirection: ui.TextDirection.rtl,
              child: Scaffold(body: PostComposerBar()),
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
    expect(find.byType(PostComposerBar), findsOneWidget);
    final avatar = t.widget<CircleAvatar>(find.byType(CircleAvatar).first);
    expect(avatar.backgroundImage, isNotNull,
        reason: 'the page has a picture, so the row shows it');
    expect(avatar.backgroundImage.toString(), contains('page.png'));
  });
}

class _Me extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'user_id': 7,
        'user_fullname': 'محمود علي',
        'user_name': 'mahmoud',
        'user_picture': 'https://example.com/me.jpg',
      };
}

class _Page extends IdentityNotifier {
  @override
  ManagedPage? build() =>
      const ManagedPage(id: '1', name: 'Alsrori', picture: 'https://example.com/page.png');
}
