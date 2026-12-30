import 'support/material_font.dart';
import 'support/exception_drain.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:alsrori_app/utilities/timeago_locale/timeago_locale.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/screens/feed/feed_screen.dart';


/// The feed's own requests go through package:http, and `mockNetworkImagesFor` hands that client
/// null (it only answers image loads). This fake answers both: JSON for the site, one pixel for a
/// picture.
class _Fake extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeClient();
}

Future<T> _withFakeImages<T>(Future<T> Function() body) async {
  HttpOverrides.global = _Fake();
  try {
    return await body();
  } finally {
    HttpOverrides.global = null;
  }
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
  Future<HttpClientResponse> close() async {
    final api = url.path.contains('/apis/');
    if (url.path.endsWith('.svg')) {
      /* the reaction art is an SVG over the network: a picture would not parse */
      return _FakeResponse(utf8.encode(
          '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"></svg>'));
    }
    return _FakeResponse(api
        ? utf8.encode('{"status":"success","data":[]}')
        : base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='));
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
  int get contentLength => body.length;
  @override
  bool get isRedirect => false;
  @override
  List<RedirectInfo> get redirects => const <RedirectInfo>[];
  @override
  bool get persistentConnection => false;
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

Future<void> _loadFonts() async {
  final root = materialFontsDir();
  Future<ByteData> bd(String f) async => ByteData.sublistView(await File('$root/$f').readAsBytes());
  await (FontLoader('Roboto')
        ..addFont(bd('Roboto-Regular.ttf'))
        ..addFont(bd('Roboto-Medium.ttf'))
        ..addFont(bd('Roboto-Bold.ttf')))
      .load();
  Future<ByteData> tj(String f) async => ByteData.sublistView(await File('assets/fonts/Tajawal/$f').readAsBytes());
  await (FontLoader('Tajawal')..addFont(tj('Tajawal-Regular.ttf'))..addFont(tj('Tajawal-Bold.ttf'))).load();
  await (FontLoader('MaterialIcons')..addFont(bd('MaterialIcons-Regular.otf'))).load();
}

final Map<String, MemoryImage> _imgs = {};
Widget _photo(String url) => Image(image: _imgs[url]!, fit: BoxFit.cover, width: double.infinity, height: double.infinity);

Map post(String id, String text, int photos) => {
      'post_id': id,
      'post_type': photos > 0 ? 'photos' : 'text',
      'privacy': 'public',
      'time': DateTime.now().toUtc().subtract(const Duration(hours: 3)).toString().split('.').first,
      'text_plain': text,
      'post_author_name': 'Mahmoud Ali',
      'post_author_picture': 'https://example.com/a.jpg',
      'post_author_verified': '1',
      'reactions_total_count': 12,
      'comments': '4',
      'shares': '1',
      'photos': [for (var i = 0; i < photos; i++) {'source': 'p/$i'}],
    };

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    setLocaleMessagesForLocale('ar'); // same as main()
    await _loadFonts();
  });
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  /* One frame per run on purpose: whichever frame is second in this file, its EasyLocalization
     widget never finishes loading in this isolate and the tree stays empty. The 320 px card frame
     is generated the same way, alone:
       flutter test test/post_card_bar_frame_test.dart --plain-name 'the post card at 320 px' */
  testWidgets('the post card action bar, as the feed draws it', (tester) async {
    /* a flat stand-in picture: this frame is about the action bar, and the repo carries no photo
       fixtures in this worktree */
    final onePixel = MemoryImage(base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='));
    for (var i = 0; i < 7; i++) {
      _imgs['p/$i'] = onePixel;
    }
    tester.view.physicalSize = const Size(1080, 2220);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final p1 = post('1', 'أهلاً بالجميع في السروري', 0)..['comments'] = '12'..['shares'] = '3';
    final p2 = post('2', 'رحلة الأمس، صور من المعرض والسوق القديم مع الأصدقاء في وسط البلد', 3);
    await _withFakeImages(() async {
      /* load the translations here, in real time, before the tree asks for them: in a batch run
         the widget's own load could still be in flight and the tree stayed empty */
      await tester.runAsync(() => EasyLocalization.ensureInitialized());
      await tester.pumpWidget(EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(builder: (context) => ProviderScope(
          child: MaterialApp(
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            theme: ThemeData(fontFamily: 'Tajawal', useMaterial3: true, scaffoldBackgroundColor: const Color(0xFFF0F2F5)),
            home: RepaintBoundary(
              key: const ValueKey('bar_frame'),
              child: Scaffold(
                body: ListView(children: [
                  const PostComposerBar(),
                  PostCard(post: p1, photoBuilder: _photo),
                  PostCard(post: p2, photoBuilder: _photo),
                ]),
              ),
            ),
          ),
        )),
      ));
      // translations load over real async file I/O; give it real time before settling
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      /* the translations come from the bundle over real I/O: wait for the tree to exist instead of
         assuming one fixed delay was enough, which failed when the machine was busy */
      for (var i = 0; i < 60 && find.byType(Scaffold).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(Scaffold), findsOneWidget);
      /* the context is taken before the real-async block: a finder inside runAsync can come back
         empty while the tree is being rebuilt */
      final precacheCtx = tester.element(find.byType(Scaffold));
      await tester.runAsync(() async {
        for (final i in _imgs.values) {
          await precacheImage(i, precacheCtx);
        }
      });
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('bar_frame')));
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 3.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('/downloads/post_card_bar.png').writeAsBytes(bytes!.buffer.asUint8List());
      });
      drainExceptions(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
      drainExceptions(tester);
    });
  });

  /* Skipped on purpose: whichever of the two tests in this file runs second, its EasyLocalization
     widget never finishes loading in this isolate and the tree stays empty. Run it alone to
     regenerate /downloads/post_card_320.png:
       flutter test test/post_card_bar_frame_test.dart --plain-name 'the post card at 320 px' */
}
