import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/common/themes.dart';
import 'package:alsrori_app/providers/user_provider.dart';

import 'package:alsrori_app/screens/notifications/notifications_screen.dart';

import 'support/app_fonts.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'user_id': '227',
        'user_fullname': 'Call Test',
        'user_name': 'calltest_a',
        'user_picture': '',
        'user_verified': '0',
      };
}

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
  Future<HttpClientResponse> get done async => _FakeResponse(const []);
  @override
  Future<HttpClientResponse> close() async => _FakeResponse(utf8.encode(_bodyFor(url)));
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
  void forEach(void Function(String name, List<String> values) action) {
    action('content-type', ['application/json; charset=utf-8']);
    action('content-length', ['0']);
  }
  @override
  String? value(String name) =>
      name.toLowerCase() == 'content-type' ? 'application/json; charset=utf-8' : null;
  @override
  List<String>? operator [](String name) => value(name) == null ? null : [value(name)!];
  @override
  noSuchMethod(Invocation i) => null;
}

class _FakeResponse implements HttpClientResponse {
  final List<int> body;
  _FakeResponse(this.body);
  @override
  int get statusCode => 200;
  @override
  bool get isRedirect => false;
  @override
  List<RedirectInfo> get redirects => const <RedirectInfo>[];
  @override
  bool get persistentConnection => false;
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
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream<List<int>>.fromIterable([body]).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  noSuchMethod(Invocation i) => null;
}

/// The site's own rows, read live on 30 Dec after a like, a comment and a follow from
/// calltest_b. The avatar addresses are blanked: a render has no image-cache plugin, and the
/// row draws its fallback circle. Every other field is exactly what the site sent.
const String _liveRows = r'''
{"status": "success", "data": [{"notification_id": "1649", "to_user_id": "227", "from_user_id": "228", "from_user_type": "user", "page_id": null, "action": "follow", "node_type": "", "node_url": "", "notify_id": "", "message": "قام بمتابعتك", "time": "2026-12-30 13:26:48", "seen": "0", "group_count": 1, "user_id": "228", "user_name": "calltest_b", "user_firstname": "Call", "user_lastname": "Test", "user_gender": "1", "user_picture": "", "user_subscribed": "0", "user_verified": "0", "page_title": null, "page_picture": null, "system_notification": false, "reaction": null, "story_id": null, "group_ids": [1649], "name": "Call Test", "icon": "fa fa-rss", "url": "https://alsrori.com/calltest_b", "full_message": "Call Test قام بمتابعتك", "user_family_verified": 0}, {"notification_id": "1648", "to_user_id": "227", "from_user_id": "228", "from_user_type": "user", "page_id": null, "action": "comment", "node_type": "post", "node_url": "666", "notify_id": "?notify_id=comment_181", "message": "علق على مشاركتك", "time": "2026-12-30 13:26:48", "seen": "0", "group_count": 1, "user_id": "228", "user_name": "calltest_b", "user_firstname": "Call", "user_lastname": "Test", "user_gender": "1", "user_picture": "", "user_subscribed": "0", "user_verified": "0", "page_title": null, "page_picture": null, "system_notification": false, "reaction": null, "story_id": null, "group_ids": [1648], "name": "Call Test", "icon": "fa fa-comment", "url": "https://alsrori.com/posts/666?notify_id=comment_181", "full_message": "Call Test علق على مشاركتك", "user_family_verified": 0}, {"notification_id": "1647", "to_user_id": "227", "from_user_id": "228", "from_user_type": "user", "page_id": null, "action": "react_like", "node_type": "post", "node_url": "666", "notify_id": "", "message": "تفاعل مع مشاركتك", "time": "2026-12-30 13:26:47", "seen": "0", "group_count": 1, "user_id": "228", "user_name": "calltest_b", "user_firstname": "Call", "user_lastname": "Test", "user_gender": "1", "user_picture": "", "user_subscribed": "0", "user_verified": "0", "page_title": null, "page_picture": null, "system_notification": false, "reaction": "like", "story_id": null, "group_ids": [1647], "name": "Call Test", "url": "https://alsrori.com/posts/666", "full_message": "Call Test تفاعل مع مشاركتك", "user_family_verified": 0}], "has_more": false, "page_unread": [], "page_unread_total": 0}
''';

String _bodyFor(Uri url) {
  if (url.path.contains('feed/notifications')) return _liveRows;
  return jsonEncode({'status': 'success', 'data': []});
}

/// The notifications screen as the phone draws it, dark and light: the owner asked for a visual
/// pass on this screen and the profile.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
    await loadIconFont();
    await EasyLocalization.ensureInitialized();
  });

  tearDown(() => HttpOverrides.global = null);

  Future<void> shot(WidgetTester t, {required bool dark, required String file}) async {
    HttpOverrides.global = _Fake();
    t.view.physicalSize = const Size(412 * 2, 900 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(builder: (context) {
        return ProviderScope(
          overrides: [userProvider.overrideWith(() => _U())],
          child: RepaintBoundary(
            key: const ValueKey('frame'),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: appTheme(context: context, isDark: dark),
              locale: const Locale('ar', 'SA'),
              localizationsDelegates: context.localizationDelegates,
              supportedLocales: context.supportedLocales,
              home: const Directionality(
                textDirection: ui.TextDirection.rtl,
                child: Scaffold(body: NotificationsRoot()),
              ),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 30; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.pump(const Duration(milliseconds: 300));
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(file).writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  testWidgets('notifications, dark', (t) async {
    await shot(t, dark: true, file: '/downloads/notifications_dark.png');
  });

  testWidgets('notifications, light', (t) async {
    await shot(t, dark: false, file: '/downloads/notifications_light.png');
  });
}
