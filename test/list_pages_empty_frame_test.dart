import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/contacts/contacts_screen.dart';
import 'package:alsrori_app/screens/notifications/notifications_screen.dart';
import 'package:alsrori_app/screens/feed/events_screen.dart';
import 'package:alsrori_app/screens/feed/forums_screen.dart';
import 'package:alsrori_app/screens/feed/profile_memories.dart';
import 'package:alsrori_app/screens/feed/site_search_screen.dart';

import 'support/app_fonts.dart';

/// A 1x1 transparent PNG, so any avatar decodes without the network.
const _px = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
];

class _Fake extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeClient();
}

class _FakeClient implements HttpClient {
  @override
  bool autoUncompress = true;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _FakeRequest(url);
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async => _FakeRequest(url);
  @override
  void close({bool force = false}) {}
  @override
  noSuchMethod(Invocation i) => null;
}

class _FakeRequest implements HttpClientRequest {
  final Uri url;
  _FakeRequest(this.url);
  @override
  final HttpHeaders headers = _FakeHeaders();
  @override
  bool followRedirects = true;
  @override
  int maxRedirects = 5;
  @override
  int contentLength = -1;
  @override
  bool bufferOutput = true;
  @override
  bool persistentConnection = false;
  @override
  Future<HttpClientResponse> get done async => _FakeResponse(const [], true);
  @override
  Future<HttpClientResponse> close() async {
    /* every list answer is empty: what a list page does with nothing to show is the question */
    final isJson = !url.path.contains('.png') &&
        !url.path.contains('.jpg') &&
        !url.path.contains('.webp');
    final body = isJson
        ? utf8.encode('{"status":"success","data":[],"has_more":false,"message":""}')
        : _px;
    return _FakeResponse(body, isJson);
  }

  @override
  void add(List<int> data) {}
  @override
  Future<void> addStream(Stream<List<int>> stream) async {}
  @override
  noSuchMethod(Invocation i) => null;
}

class _FakeHeaders implements HttpHeaders {
  @override
  ContentType? get contentType => ContentType('application', 'json', charset: 'utf-8');
  @override
  String? value(String name) =>
      name.toLowerCase() == 'content-type' ? 'application/json; charset=utf-8' : null;
  @override
  List<String>? operator [](String name) => value(name) == null ? null : [value(name)!];
  @override
  void forEach(void Function(String name, List<String> values) action) {
    action('content-type', ['application/json; charset=utf-8']);
  }

  @override
  noSuchMethod(Invocation i) => null;
}

class _FakeResponse implements HttpClientResponse {
  final List<int> body;
  final bool isJson;
  _FakeResponse(this.body, this.isJson);
  @override
  int get statusCode => 200;
  @override
  int get contentLength => body.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  HttpHeaders get headers => _FakeHeaders();
  @override
  String get reasonPhrase => 'OK';
  @override
  bool get isRedirect => false;
  @override
  bool get persistentConnection => false;
  @override
  List<RedirectInfo> get redirects => const [];
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
      {Function? onError, void Function()? onDone, bool? cancelOnError}) {
    return Stream<List<int>>.fromIterable([body]).listen(onData,
        onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  }

  @override
  noSuchMethod(Invocation i) => null;
}

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

class _OneScreen extends RootStackRouter {
  _OneScreen(this.make);
  final Widget Function() make;
  @override
  RouteType get defaultRouteType => const RouteType.material();
  @override
  List<AutoRoute> get routes => [
        AutoRoute(page: PageInfo('OnlyRoute', builder: (_) => make()), initial: true),
      ];
}

Future<void> _frame(WidgetTester t, Widget Function() make, String out, String ready) async {
  t.view.physicalSize = const Size(393 * 3, 853 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  container.read(userProvider.notifier).set({
    'user_id': '194',
    'user_name': 'playreview',
    'user_fullname': 'Play Review',
    'user_live_messages_counter': '0',
    'user_notifications_counter': '0',
  });
  await t.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        return RepaintBoundary(
          key: const ValueKey('frame'),
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: appTheme(context: context, isDark: true),
            locale: context.locale,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            routerConfig: _OneScreen(make).config(),
          ),
        );
      }),
    ),
  ));
  /* the title is there before the answer is: wait for the answer itself, which is the moment the
     loading dot gives way to the list or to its empty sentence */
  /* with no sentence to wait for, give the screen a fixed stretch of real time to draw */
  if (ready.isEmpty) {
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 80));
    }
  }
  for (var i = 0; i < 80; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 80));
    final spinning = find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
    if (!spinning && (ready.isEmpty || find.textContaining(ready).evaluate().isNotEmpty)) break;
  }
  expect(t.takeException(), isNull, reason: 'an empty list must not throw');
  expect(find.byType(CircularProgressIndicator), findsNothing,
      reason: 'an answer arrived, so nothing may still be spinning');
  if (ready.isNotEmpty) {
    expect(find.textContaining(ready), findsWidgets,
        reason: 'a settled empty list says so in words');
  }
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File(out).writeAsBytes(bytes!.buffer.asUint8List());
  });
  /* the screens poll: take the tree down and let the cancelled timers settle before the test ends */
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 2));
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar', 'x-auth-token': 'probe'});
    await EasyLocalization.ensureInitialized();
    HttpOverrides.global = _Fake();
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
    /* the four screens that reach the site through their own seams: every one answers with nothing,
       so the question is what each of them draws when there is nothing to show */
    Map<String, dynamic> empty() => {
          'statusCode': 200,
          'body': {'status': 'success', 'data': [], 'has_more': false, 'message': ''}
        };
    siteSearchRequest = (q, tab, offset) async => empty();
    trendingHashtagsRequest = () async => empty();
    eventsRequest = (q) async => empty();
    memoriesRequest = (q) async => empty();
    debugForumsApi = (endpoint, query) async => empty();
  });

  testWidgets('notifications, nothing to show', (t) async {
    await _frame(t, () => const NotificationsScreen(), '/downloads/notifications_empty.png', 'لا توجد إشعارات');
  });

  testWidgets('contacts, nothing to show', (t) async {
    await _frame(t, () => const ContactsScreen(), '/downloads/contacts_empty.png', 'لم يتم العثور على مستخدمين');
  });

  testWidgets('search, nothing to show', (t) async {
    await _frame(t, () => const SiteSearchScreen(), '/downloads/search_empty.png', '');
  });

  testWidgets('forums boards, nothing to show', (t) async {
    /* the boards tab lives inside the feed's scaffold in the app: a bare tab has no Material ancestor
       and draws its sentence in the test's font instead of the app's */
    await _frame(t, () => const Scaffold(body: ForumsTab()), '/downloads/forums_empty.png', '');
  });

  testWidgets('events, nothing to show', (t) async {
    await _frame(t, () => const EventsScreen(), '/downloads/events_empty.png', '');
  });

  testWidgets('memories, nothing to show', (t) async {
    await _frame(t, () => const ProfileMemoriesScreen(userId: '194'), '/downloads/memories_empty.png', '');
  });

}
