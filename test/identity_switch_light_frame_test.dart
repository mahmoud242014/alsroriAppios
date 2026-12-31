import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/providers/identity_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/utilities/managed_pages.dart';
import 'package:alsrori_app/widgets/app_menu_drawer.dart';
import 'package:alsrori_app/widgets/identity_picker.dart';

import 'support/app_fonts.dart';

/// A stand-in for the CDN: a widget test has no network, and a page avatar that draws nothing is
/// the very defect this screen is here to prove gone. The bytes are a local picture; the address
/// the widget is given is the page's own URL, and the test asserts that address.
class _ImageHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeClient();
}

class _FakeClient implements HttpClient {
  @override
  bool autoUncompress = true;
  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = const Duration(seconds: 15);
  @override
  int? maxConnectionsPerHost;
  @override
  String? userAgent;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _FakeRequest();
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async => _FakeRequest();
  @override
  void close({bool force = false}) {}
  @override
  noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeRequest implements HttpClientRequest {
  @override
  final HttpHeaders headers = _FakeHeaders();
  @override
  Future<HttpClientResponse> close() async => _FakeResponse();
  @override
  noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeHeaders implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeResponse implements HttpClientResponse {
  @override
  int get statusCode => 200;
  @override
  int get contentLength => _bytes.length;
  @override
  HttpClientResponseCompressionState get compressionState => HttpClientResponseCompressionState.notCompressed;
  final List<int> _bytes = File('test/fixtures/gift_square.png').readAsBytesSync();
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream<List<int>>.fromIterable([_bytes]).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Speaking as a page is visible and reversible: the menu draws the page, says so, and one tap puts
/// the person back.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('the menu in the light, speaking as a page and back', (t) async {
    /* the cached image provider asks the platform for a cache folder */
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    /* the address the site answered for the page on 2026-12-31 */
    const page = ManagedPage(
        id: '1',
        name: 'Alsrori',
        picture:
            'https://pub-f9bde456413e4ec4b6452a31dbb0f952.r2.dev/uploads/photos/2026/09/sngine_9eeee6fa8cafe21c2486a26752ee2f82.webp');
    HttpOverrides.global = _ImageHttpOverrides();
    addTearDown(() => HttpOverrides.global = null);
    /* the page's own picture, downloaded from the URL the site answered and handed to the avatar
       as bytes: a widget test cannot reach the CDN, and a letter proves nothing */
    final pageLogo = File('test/fixtures/alsrori_page_logo.png').readAsBytesSync();
    final myFace = File('test/fixtures/photo0.jpg').readAsBytesSync();
    identityAvatarImageProvider =
        (url) => MemoryImage(url.contains('r2.dev') ? pageLogo : myFace);
    addTearDown(() => identityAvatarImageProvider = null);
    await t.pumpWidget(ProviderScope(
      overrides: [
        userProvider.overrideWith(_Seed.new),
        activeIdentityProvider.overrideWith(_Page.new),
      ],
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
              theme: appTheme(context: context, isDark: false),
              locale: const Locale('ar', 'SA'),
              localizationsDelegates: context.localizationDelegates,
              supportedLocales: context.supportedLocales,
              home: Directionality(
                textDirection: ui.TextDirection.rtl,
                child: Builder(builder: (inner) {
                  return Scaffold(
                    backgroundColor: Theme.of(context).colorScheme.surface,
                    body: Center(
                      child: ElevatedButton(
                        onPressed: () => showAppMenu(inner),
                        child: const Text('menu'),
                      ),
                    ),
                  );
                }),
              ),
            ),
          );
        }),
      ),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 80));
    }
    await t.tap(find.text('menu'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));

    /* the card is the page's, not the person's */
    expect(find.text(page.name), findsWidgets);
    expect(find.byKey(const ValueKey('identity_page_strip')), findsOneWidget);
    expect(find.text('أنت تتصرف باسم صفحة Alsrori'), findsOneWidget);

    /* and the settings row is the page's, not the account's */
    await t.tap(find.byKey(const ValueKey('app_menu_group_settings')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('إعدادات الصفحة'), findsOneWidget,
        reason: 'while a page speaks, settings belong to the page');


    /* the card draws the page's picture, not a letter: the avatar is handed the site's URL */
    final avatar = t.widget<IdentityAvatar>(find.byType(IdentityAvatar).first);
    expect(avatar.picture, contains('r2.dev'), reason: 'the page picture reaches the avatar');
    expect(find.byType(Image), findsWidgets, reason: 'a picture is drawn, not a letter');
    expect(avatar.name, 'Alsrori');

    /* and nothing of the person's own account is left on screen */
    expect(find.byKey(const ValueKey('app_menu_row_developer')), findsNothing,
        reason: 'the developer row is the account, and the app is not speaking as the account');

    /* the bytes decode asynchronously: precache the exact instance the avatar asks for, so the
       frame that is captured is the frame with the picture in it */
    await t.runAsync(() async {
      await precacheImage(MemoryImage(pageLogo), t.element(find.byKey(const ValueKey('app_menu_profile'))));
    });
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/menu_identity_light.png').writeAsBytes(bytes!.buffer.asUint8List());
    });

    await t.tap(find.byKey(const ValueKey('identity_back_to_me')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.runAsync(() async {
      await precacheImage(MemoryImage(myFace), t.element(find.byKey(const ValueKey('app_menu_profile'))));
    });
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    final backBoundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await backBoundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/menu_back_to_me_light.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    expect(find.byKey(const ValueKey('identity_page_strip')), findsNothing);
    expect(find.text('محمود علي'), findsWidgets, reason: 'the person is back');
    final backAvatar = t.widget<IdentityAvatar>(find.byType(IdentityAvatar).first);
    expect(backAvatar.picture, contains('me.jpg'), reason: 'the person\'s own picture returns with them');
    expect(find.byKey(const ValueKey('app_menu_row_developer')), findsOneWidget,
        reason: 'the account rows come back with the account');
  });

}

class _Seed extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'user_id': 7,
        'name': 'محمود علي',
        'user_name': 'mahmoud',
        'picture': 'https://example.com/me.jpg',
        'verified': true,
      };
}

class _Page extends IdentityNotifier {
  @override
  ManagedPage? build() => const ManagedPage(
      id: '1',
      name: 'Alsrori',
      picture:
          'https://pub-f9bde456413e4ec4b6452a31dbb0f952.r2.dev/uploads/photos/2026/09/sngine_9eeee6fa8cafe21c2486a26752ee2f82.webp');

}
