import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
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
import 'package:alsrori_app/screens/feed/profile_screen.dart';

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
        'user_id': '228',
        'user_fullname': 'Call Test',
        'user_name': 'calltest_b',
        'user_picture': '',
      };
}

/// One transparent pixel: the profile's image seam draws it instead of fetching a picture.
final Uint8List _px = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGO4dO3RfwAIkgOKwPt9egAAAABJRU5ErkJggg==');

/// The site's own profile answer, read live on 30 Dec for @mahmoudali: the profile row plus
/// three posts with their media stripped, because a render has no image cache.
const String _profileBody = r'''
{"status": "success", "data": {"profile": {"user_id": 1, "user_name": "mahmoudali", "user_firstname": "Mahmoud", "user_lastname": "Ali", "user_fullname": "Mahmoud Ali", "user_picture": "https://pub-f9bde456413e4ec4b6452a31dbb0f952.r2.dev/uploads/photos/2026/12/alsrori_22a4e260f9607c9eb390483234648625.jpg", "user_cover": "https://pub-f9bde456413e4ec4b6452a31dbb0f952.r2.dev/uploads/photos/2026/12/alsrori_25fae4446180544b7f76c24d2845d2c9_cropped.png", "user_verified": true, "user_family_verified": 0, "user_gender": "1", "user_biography": "I&#039;m Mahmoud Ali, the CEO and lead developer at THE MA Designs. With over 10 years of experience in web development, I specialize in creating innovative digital solutions that drive business growth.\r\n\r\nMy expertise spans both frontend and backend technologies, allowing me to deliver complete, end-to-end solutions tailored to your specific needs.", "user_note": "", "user_subscribed": true, "friends_count": "13", "mutual_friends_count": 0, "i_follow": false, "is_friend": false, "is_me": false, "friendship": "add", "following": "follow"}, "posts": [], "has_more": false}}
''';

String _bodyFor(Uri url) {
  final p = url.path;
  if (p.contains('feed/profile')) return _profileBody;
  return jsonEncode({'status': 'success', 'data': []});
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
              home: Directionality(
                textDirection: ui.TextDirection.rtl,
                child: ProfileScreen(
                  username: 'mahmoudali',
                  imageProvider: (_) => MemoryImage(_px),
                ),
              ),
            ),
          ),
        );
      }),
    ));
    for (var i = 0; i < 40; i++) {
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

  testWidgets('profile, dark', (t) async {
    await shot(t, dark: true, file: '/downloads/profile_dark.png');
  });

  testWidgets('profile, light', (t) async {
    await shot(t, dark: false, file: '/downloads/profile_light.png');
  });
}
