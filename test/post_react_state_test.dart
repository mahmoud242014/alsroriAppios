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
import 'package:alsrori_app/widgets/post_card.dart';
import 'package:alsrori_app/widgets/site_reaction_art.dart';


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
    setLocaleMessagesForLocale('ar');
    await _loadFonts();
  });
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  Map card({required bool reacted, required int count, String? reaction}) => {
        'post_id': '7',
        'post_type': 'text',
        'privacy': 'public',
        'time': DateTime.now().toUtc().subtract(const Duration(hours: 6)).toString().split('.').first,
        'text_plain': 'نص البوست اللي شايفه',
        'post_author_name': 'Play Review',
        'post_author_picture': 'https://example.com/a.jpg',
        'reactions_total_count': count,
        'comments': '0',
        'shares': '0',
        'i_react': reacted,
        'i_reaction': reaction,
        'photos': const [],
      };

  testWidgets('a post nobody reacted to does not look reacted', (tester) async {
    final onePixel = MemoryImage(base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='));
    _imgs['p/0'] = onePixel;
    tester.view.physicalSize = const Size(360 * 3, 900 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final posts = [
      card(reacted: false, count: 0),                 // nobody reacted, the member did not either
      card(reacted: true, count: 1, reaction: 'like'), // the member's own like
    ];

    await _withFakeImages(() async {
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
            theme: ThemeData(
                fontFamily: 'Tajawal',
                useMaterial3: true,
                brightness: Brightness.dark,
                scaffoldBackgroundColor: const Color(0xFF16181D)),
            home: RepaintBoundary(
              key: const ValueKey('react_frame'),
              child: Scaffold(
                body: ListView(children: [
                  for (final p in posts) PostCard(post: p, photoBuilder: _photo),
                ]),
              ),
            ),
          ),
        )),
      ));
      for (var i = 0; i < 40 && find.byType(Scaffold).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await tester.pump();

      final buttons = find.byKey(const Key('post_react_button'));
      expect(buttons, findsNWidgets(2));
      /* the first post: the neutral outline, no reaction picture, and no count */
      final first = buttons.at(0);
      expect(find.descendant(of: first, matching: find.byType(SiteReactionImage)), findsNothing,
          reason: 'a post with no reaction must not draw a reaction picture');
      expect(find.descendant(of: first, matching: find.byIcon(Icons.sentiment_satisfied_alt_outlined)),
          findsOneWidget);
      /* the second post: the member's own reaction picture */
      final second = buttons.at(1);
      expect(find.descendant(of: second, matching: find.byType(SiteReactionImage)), findsOneWidget,
          reason: 'a post the member liked shows the reaction picture');

      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('react_frame')));
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('/downloads/post_react_state.png').writeAsBytes(bytes!.buffer.asUint8List());
      });
      drainExceptions(tester);
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
    drainExceptions(tester);
  });
}
