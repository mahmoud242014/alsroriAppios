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
import 'package:alsrori_app/widgets/profile_avatar.dart';

import 'support/app_fonts.dart';

/// A 1x1 transparent PNG, so any avatar decodes without the network.
const _px = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
];

/// Which state the list under test is put in: an answer with nothing, no answer at all, or the
/// site's own answer captured live.
String _state = 'empty';

/// Fictional rows using the site response shapes, keyed by endpoint.
final Map<String, Map<String, dynamic>> _live = {};

/// The site's answer for a URL, or null when the capture has nothing for it.
Map<String, dynamic>? _liveFor(String url) {
  for (final e in _live.entries) {
    if (url.contains(e.key)) return e.value;
  }
  return null;
}

/// The answer a seam gives: nothing to show, never, or the site's own page.
Future<Map<String, dynamic>> _answer(String endpoint) {
  if (_state == 'loading') return Completer<Map<String, dynamic>>().future;
  /* the site's own answer only when the frame is asking for a populated list */
  final live = _state == 'populated' ? _live[endpoint] : null;
  return Future.value({
    'statusCode': 200,
    'body': live ?? {'status': 'success', 'data': [], 'has_more': false, 'message': ''}
  });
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
  Future<HttpClientResponse> get done async => _FakeResponse(const [], true);
  @override
  Future<HttpClientResponse> close() async {
    /* the site's api lives under /apis/php: everything else on the wire is a picture */
    final isJson = url.path.contains('apis/php');
    /* a loading frame is a request the site has not answered yet */
    if (isJson && _state == 'loading') return Completer<HttpClientResponse>().future;
    final live = (isJson && _state == 'populated') ? _liveFor(url.path) : null;
    final body = isJson
        ? utf8.encode(jsonEncode(
            live ?? {'status': 'success', 'data': [], 'has_more': false, 'message': ''}))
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

Future<void> _frame(WidgetTester t, Widget Function() make, String out, String ready,
    {String state = 'empty', Future<void> Function(WidgetTester)? prep}) async {
  _state = state;
  t.view.physicalSize = const Size(393 * 3, 853 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  container.read(userProvider.notifier).set({
    'user_id': '1000',
    'user_name': 'fixtureviewer',
    'user_fullname': 'Fixture Viewer',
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
  /* the translations load off disk asynchronously: give the screen real time to build before a prep
     step looks for its field */
  if (prep != null) {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 60));
    }
    await prep(t);
  }
  /* the title is there before the answer is: wait for the answer itself, which is the moment the
     loading dot gives way to the list or to its empty sentence */
  /* with no sentence to wait for, give the screen a fixed stretch of real time to draw */
  if (ready.isEmpty && state != 'loading') {
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 80));
    }
  }
  // List completion and independent avatar image loading are different states.
  final listSpinner = find.byElementPredicate((e) {
    if (e.widget is! CircularProgressIndicator) return false;
    var inAvatar = false;
    e.visitAncestorElements((ancestor) {
      inAvatar = ancestor.widget is ProfileAvatar;
      return !inAvatar;
    });
    return !inAvatar;
  });
  for (var i = 0; i < 80; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 80));
    final spinning = listSpinner.evaluate().isNotEmpty;
    if (state == 'loading' ? spinning : (!spinning && (ready.isEmpty || find.textContaining(ready).evaluate().isNotEmpty))) break;
  }
  expect(t.takeException(), isNull, reason: 'an empty list must not throw');
  if (state == 'loading') {
    expect(listSpinner, findsWidgets,
        reason: 'a request with no answer yet must show that it is working');
  } else {
    expect(listSpinner, findsNothing,
        reason: 'an answer arrived, so nothing may still be spinning');
  }
  if (out.endsWith('notifications_populated.png')) {
    final avatar = t.getRect(find.byKey(const ValueKey('notification_avatar')).first);
    final name = t.getRect(find.byKey(const ValueKey('notification_name')).first);
    final message = t.getRect(find.byKey(const ValueKey('notification_message')).first);
    expect(avatar.left, greaterThan(name.right), reason: 'Arabic puts the avatar on the right');
    expect(message.top, greaterThanOrEqualTo(name.bottom), reason: 'the name has its own line');
  }
  if (out.endsWith('search_loading.png')) {
    expect(t.getSize(find.byKey(const Key('search_loading'))), const Size.square(40));
  }
  if (out.endsWith('memories_populated.png')) {
    expect(find.byKey(const Key('memories_count')), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Text && w.key.toString().contains('memory_label_')), findsWidgets);
  }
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
  /* let any one-shot timer a row armed fire while the tree is still up, then take the tree down and
     let the cancelled timers settle */
  await t.pump(const Duration(seconds: 30));
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 2));
  if (state == 'loading') await t.pump(const Duration(seconds: 90));
}

void main() {
  /* one test's leftover timer must not land on the next one */
  tearDown(() {
    _state = 'empty';
    imageCache.clear();
    imageCache.clearLiveImages();
  });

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
    /* Fictional rows exercise the shape without committing anyone's live account data. */
    final dir = Directory('test/fixtures/list_pages');
    if (dir.existsSync()) {
      for (final f in dir.listSync().whereType<File>()) {
        final m = jsonDecode(f.readAsStringSync()) as Map;
        _live[m['endpoint'] as String] = Map<String, dynamic>.from(m['body'] as Map);
      }
    }
    /* the four screens that reach the site through their own seams: the seam answers whatever state
       the frame is asking for */
    siteSearchRequest = (q, tab, offset) => _answer('feed/search');
    trendingHashtagsRequest = () => _answer('feed/hashtags/trending');
    eventsRequest = (q) => _answer('events/list');
    memoriesRequest = (q) => _answer('profile/memories');
    debugForumsApi = (endpoint, query) => _answer(endpoint);
  });

  testWidgets('notification avatar mirrors to the left in English', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: NotificationsList(
      items: const [{
        'notification_id': 'fixture', 'action': 'comment', 'name': 'Amina Example',
        'message': 'Added a comment', 'seen': '1',
      }], onOpen: (_) {},
    ))));
    final avatar = t.getRect(find.byKey(const ValueKey('notification_avatar')));
    final name = t.getRect(find.byKey(const ValueKey('notification_name')));
    expect(avatar.right, lessThan(name.left));
  });

  /* Every list is proved in three states: a request with no answer yet, an answer with nothing to
     show, and the site's own answer. The loading frame must show that it is working; the empty frame
     must say so in Arabic and leave nothing spinning. */
  for (final state in ['loading', 'empty', 'populated']) {
    testWidgets('notifications, $state', (t) async {
      await _frame(t, () => const NotificationsScreen(), '/downloads/notifications_$state.png',
          state == 'populated' ? 'تفاعل مع مشاركتك' : (state == 'empty' ? 'لا توجد إشعارات' : ''),
          state: state);
    });

    testWidgets('contacts, $state', (t) async {
      await _frame(t, () => const ContactsScreen(), '/downloads/contacts_$state.png',
          state == 'populated' ? 'Amina Example' : (state == 'empty' ? 'لم يتم العثور على مستخدمين' : ''),
          state: state);
    });

    testWidgets('search, $state', (t) async {
      await _frame(t, () => const SiteSearchScreen(), '/downloads/search_$state.png',
          state == 'populated' ? 'Amina Example' : (state == 'empty' ? 'لا توجد نتائج' : ''), state: state,
          prep: (t) async {
            /* results only exist after a query, so every state types one: loading is the wait after
               the query, empty is an empty answer, populated uses fictional people */
            await t.enterText(find.byType(EditableText).first, 'a');
            await t.pump(const Duration(milliseconds: 600));
          });
    });

    if (state != 'populated') testWidgets('forums boards, $state', (t) async {
      await _frame(t, () => const Scaffold(body: ForumsTab()), '/downloads/forums_$state.png', state == 'empty' ? 'لا شيء هنا بعد' : '',
          state: state);
    });

    if (state != 'populated') testWidgets('events, $state', (t) async {
      await _frame(t, () => const EventsScreen(), '/downloads/events_$state.png', state == 'empty' ? 'لا توجد بيانات للعرض' : '', state: state);
    });

    testWidgets('memories, $state', (t) async {
      await _frame(t, () => const ProfileMemoriesScreen(userId: '1000'), '/downloads/memories_$state.png',
          state == 'empty' ? 'لا توجد بيانات للعرض' : '', state: state);
    });
  }
}
