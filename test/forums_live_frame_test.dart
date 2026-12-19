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

import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/feed/forums_screen.dart';

import 'support/app_fonts.dart';

/// A 1x1 transparent PNG, so an avatar in the live rows decodes without the network.
const _px = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
];

class _Png extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _PngClient();
}

class _PngClient implements HttpClient {
  @override
  bool autoUncompress = true;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _PngRequest();
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async => _PngRequest();
  @override
  void close({bool force = false}) {}
  @override
  noSuchMethod(Invocation i) => null;
}

class _PngRequest implements HttpClientRequest {
  @override
  final HttpHeaders headers = _PngHeaders();
  @override
  Future<HttpClientResponse> close() async => _PngResponse();
  @override
  void add(List<int> data) {}
  @override
  noSuchMethod(Invocation i) => null;
}

class _PngHeaders implements HttpHeaders {
  @override
  noSuchMethod(Invocation i) => null;
}

class _PngResponse implements HttpClientResponse {
  @override
  int get statusCode => 200;
  @override
  int get contentLength => _px.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  HttpHeaders get headers => _PngHeaders();
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
      {Function? onError, void Function()? onDone, bool? cancelOnError}) {
    return Stream<List<int>>.fromIterable([_px]).listen(onData,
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

/// The three forums answers exactly as the live site returned them as 194.
Map<String, dynamic> live() => Map<String, dynamic>.from(
    jsonDecode(File('/downloads/forums_live.json').readAsStringSync()) as Map);

Future<Map<String, dynamic>> _serve(String endpoint, Map<String, dynamic>? q) async {
  final l = live();
  if (endpoint == 'forums/list') return {'statusCode': 200, 'body': l['list']['body']};
  if (endpoint == 'forums/forum') {
    final id = '${q?['forum_id']}';
    return {
      'statusCode': 200,
      'body': id == '3' ? l['board3']['body'] : l['forum']['body']
    };
  }
  return {'statusCode': 200, 'body': l['thread']['body']};
}

Future<void> _frame(WidgetTester t, String title, Widget body, String out, String readyText,
    {bool wrapScaffold = true}) async {
  t.view.physicalSize = const Size(412 * 3, 892 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  container.read(userProvider.notifier).set({
    'user_id': '194',
    'user_name': 'playreview',
    'user_fullname': 'Play Review',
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
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData.light(),
          locale: context.locale,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          home: Directionality(
            textDirection: ui.TextDirection.rtl,
            child: wrapScaffold
                ? Scaffold(appBar: AppBar(title: Text(title)), body: body)
                : body,
          ),
        ),
      );
    }),
  )));
  for (var i = 0; i < 60 && find.textContaining(readyText).evaluate().isEmpty; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 60));
  }
  expect(find.textContaining(readyText), findsWidgets);
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File(out).writeAsBytes(bytes!.buffer.asUint8List());
  });
  await t.pump(const Duration(seconds: 2));
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
    HttpOverrides.global = _Png();
    debugForumsApi = _serve;
  });

  testWidgets('boards index, live', (t) async {
    await _frame(t, 'المنتديات', const ForumsTab(), '/downloads/forums_boards.png', 'قسم النقاش العام');
    expect(find.text('قسم فرعي'), findsOneWidget);
    expect(find.byKey(const Key('forums_statistics')), findsOneWidget);
    expect(find.byKey(const Key('forums_online')), findsOneWidget);
  });

  testWidgets('board 2, live', (t) async {
    await _frame(t, 'قسم النقاش العام', const ForumScreen(forumId: '2', title: 'قسم النقاش العام'),
        '/downloads/forums_board.png', 'موضوع ترحيبي', wrapScaffold: false);
    expect(find.byKey(const Key('thread_2')), findsOneWidget);
    expect(find.textContaining('Play Review'), findsWidgets);
  });

  testWidgets('thread 2, live', (t) async {
    await _frame(t, 'موضوع ترحيبي', const ThreadScreen(threadId: '2'),
        '/downloads/forums_thread.png', 'رد تجريبي', wrapScaffold: false);
    expect(find.byKey(const Key('reply_2')), findsOneWidget);
    expect(find.byKey(const Key('reply_3')), findsOneWidget);
    expect(find.textContaining('اختبار تجريبي'), findsWidgets);
  });
}
