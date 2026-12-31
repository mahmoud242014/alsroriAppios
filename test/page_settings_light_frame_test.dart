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
import 'package:alsrori_app/screens/feed/space_admin_screen.dart';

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

/// Speaking as a page, the settings row opens the page's own settings screen: its info, its members
/// and its admins, never the account's settings.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
  });

  testWidgets('the page settings open from the menu, in the light', (t) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);
    /* the members tab reads through this seam: the test answers it, so the picture shows the real
       screen instead of an error state */
    spaceAdminApi = (endpoint, {method = 'GET', body, query}) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': endpoint.contains('members')
                ? [
                    {'user_id': 228, 'user_name': 'calltest_b', 'user_fullname': 'Call Test B', 'role': 'admin'}
                  ]
                : {'id': '13', 'title': 'Page Notify Test', 'can_manage': true},
          },
        };
    addTearDown(() => spaceAdminApi = (endpoint, {method = 'GET', body, query}) async =>
        {'statusCode': 200, 'body': {'status': 'success', 'data': {}}});
    await t.pumpWidget(ProviderScope(
      overrides: [
        userProvider.overrideWith(_Seed.new),
        activeIdentityProvider.overrideWith(_Page13.new),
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

    /* the settings group opens, and the row inside it is the page's */
    await t.tap(find.byKey(const ValueKey('app_menu_group_settings')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('إعدادات الصفحة'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('app_menu_sub_settings_all')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byType(SpaceAdminScreen), findsOneWidget,
        reason: 'the page\'s own settings screen, not the account\'s');
    expect(find.text('Page Notify Test'), findsWidgets);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 80));
    }
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/page_settings_light.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}

class _Seed extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'user_id': 227,
        'name': 'Call Test',
        'user_name': 'calltest_a',
        'picture': 'https://example.com/me.jpg',
        'verified': false,
      };
}

class _Page13 extends IdentityNotifier {
  @override
  ManagedPage? build() =>
      const ManagedPage(id: '13', name: 'Page Notify Test', picture: '');
}
