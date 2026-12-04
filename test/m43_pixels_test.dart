// LOCAL ONLY - M43 pixel captures (page admin write entry, album manage entry, comment photo/voice attach, group chat compose). Not pushed to the repo.
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'support/exception_drain.dart';
import 'dart:convert';
import 'dart:io';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/feed/space_screen.dart';
import 'package:alsrori_app/screens/feed/profile_tab_screen.dart';
import 'package:alsrori_app/screens/conversation/components/chat_composer.dart';
import 'package:alsrori_app/widgets/post_engagement.dart';

Future<void> _loadFonts() async {
  final root = '${Platform.environment['HOME']}/alsrori/flutter335/bin/cache/artifacts/material_fonts';
  Future<ByteData> bd(String f) async => ByteData.sublistView(await File('$root/$f').readAsBytes());
  await (FontLoader('Roboto')..addFont(bd('Roboto-Regular.ttf'))..addFont(bd('Roboto-Medium.ttf'))..addFont(bd('Roboto-Bold.ttf'))).load();
  await (FontLoader('MaterialIcons')..addFont(bd('MaterialIcons-Regular.otf'))).load();
}

class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() => {'user_id': '1', 'user_name': 'mahmoud', 'user_fullname': 'Mahmoud', 'user_picture': ''};
}


class _DiskAssetLoader extends AssetLoader {
  const _DiskAssetLoader();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final code = '${locale.languageCode}-${locale.countryCode}';
    return Map<String, dynamic>.from(jsonDecode(await File('$path/$code.json').readAsString()) as Map);
  }
}

final k1 = GlobalKey();
final k2 = GlobalKey();
final k3 = GlobalKey();
final k4 = GlobalKey();

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    await _loadFonts();
  });
  setUp(() {
    commentOptionsFetcher = () async => {'statusCode': 200, 'body': {'data': {'comments_photos_enabled': 1, 'comment_voice_enabled': 1}}};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });
  tearDown(() {
    debugSpaceLoader = null;
    debugSpaceInfoLoader = null;
    commentPhotoUploader = null;
    commentVoiceUploader = null;
  });

  Future<void> snap(WidgetTester t, GlobalKey k, String path, {double pixelRatio = 1.5}) async {
    final png = await t.runAsync(() async {
      final b = k.currentContext!.findRenderObject() as RenderRepaintBoundary;
      return (await (await b.toImage(pixelRatio: pixelRatio)).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    });
    File(path).writeAsBytesSync(png!);
  }

  Future<void> ready(WidgetTester t) async {
    for (var i = 0; i < 60; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump();
      if (find.byType(Scaffold).evaluate().isNotEmpty) break;
    }
  }

  Widget wrapWith(GlobalKey k, Widget child, List<Override> overrides) => ProviderScope(
        overrides: overrides,
        child: EasyLocalization(
          supportedLocales: const [Locale('en', 'US')],
          path: 'assets/translations',
          assetLoader: const _DiskAssetLoader(),
          fallbackLocale: const Locale('en', 'US'),
          startLocale: const Locale('en', 'US'),
          child: Builder(
            builder: (ctx) => MaterialApp(
              debugShowCheckedModeBanner: false,
              localizationsDelegates: ctx.localizationDelegates,
              supportedLocales: ctx.supportedLocales,
              locale: ctx.locale,
              theme: ThemeData(fontFamily: 'Roboto', useMaterial3: true, scaffoldBackgroundColor: const Color(0xFFF0F2F5)),
              builder: (c, nav) => RepaintBoundary(key: k, child: nav ?? const SizedBox()),
              home: Scaffold(body: child),
            ),
          ),
        ),
      );
  Widget wrap(GlobalKey k, Widget child) => wrapWith(k, child, const []);

  testWidgets('M43 pixels', (t) async {
    t.view.physicalSize = const Size(400 * 2.0, 860 * 2.0);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);

    // 1. page admin write entry (Batch 5: can_post from feed/space/info)
    debugSpaceLoader = (ty, id) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'info': {'id': 5, 'title': 'Alsrori page', 'description': '', 'picture': '', 'cover': null, 'count': 12, 'privacy': 'public', 'i_am_in': 'on'},
              'locked': false,
              'posts': const [],
              'has_more': false,
            }
          }
        };
    debugSpaceInfoLoader = (ty, id) async => {
          'statusCode': 200,
          'body': {'status': 'success', 'data': {'type': 'page', 'id': 5, 'title': 'Alsrori page', 'can_post': 1, 'i_admin': 1, 'i_member': 1}}
        };
    await t.pumpWidget(wrap(k1, const SpaceScreen(type: 'page', id: '5')));
    await ready(t);
    await t.pumpAndSettle();
    await snap(t, k1, '/downloads/m43_page_write_entry.png');

    await t.pumpWidget(const SizedBox()); /* new provider scope: override counts may differ */
    await t.pump();
    // 2. album manage entry (own album view: rename/delete menu in the app bar)
    profileTabFetcher = (q) async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': [
              {'photo_id': '9', 'source': ''},
              {'photo_id': '10', 'source': ''}
            ],
            'has_more': false
          }
        };
    await t.pumpWidget(wrapWith(k2, const ProfileTabScreen(username: 'mahmoud', view: 'album', albumId: '7', title: 'Trips'), [userProvider.overrideWith(() => _U())]));
    await ready(t);
    await t.pumpAndSettle();
    await snap(t, k2, '/downloads/m43_album_manage.png');

    await t.pumpWidget(const SizedBox()); /* new provider scope: override counts may differ */
    await t.pump();
    // 3. comment composer with photo + voice attached
    await t.pumpWidget(wrapWith(
      k3,
      Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: ElevatedButton(onPressed: () => showCommentsSheet(ctx, '27'), child: const Text('open')),
          ),
        ),
      ),
      [
        userProvider.overrideWith(() => _U()),
        postCommentsProvider.overrideWith((ref, id) async => <dynamic>[
              {'comment_id': '1', 'author_name': 'Ann', 'text_plain': 'hi', 'text': 'hi', 'replies': '0', 'reactions_total_count': '0', 'author_id': '2', 'user_id': '2'}
            ]),
      ],
    ));
    await ready(t);
    await t.pumpAndSettle();
    await t.tap(find.text('open'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    commentPhotoUploader = (ctx) async => 'photos/2026/12/c1.jpg';
    commentVoiceUploader = (ctx) async => 'voice/2026/12/v1.m4a';
    await t.tap(find.byKey(const ValueKey('comment_attach_photo')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const ValueKey('comment_attach_voice')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await snap(t, k3, '/downloads/m43_comment_attach.png');

    await t.pumpWidget(const SizedBox()); /* new provider scope: override counts may differ */
    await t.pump();
    // 4. new group chat compose bar (two recipients selected)
    await t.pumpWidget(wrapWith(
      k4,
      const Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: ChatComposer(selectedContacts: [
            {'user_id': 7, 'user_fullname': 'Ahmed Samy', 'user_picture': ''},
            {'user_id': 9, 'user_fullname': 'Mona Adel', 'user_picture': ''},
          ]),
        ),
      ),
      [systemProvider.overrideWithValue(<String, dynamic>{})],
    ));
    await ready(t);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'hello group');
    await t.pump();
    await snap(t, k4, '/downloads/m43_group_chat_compose.png');

    drainExceptions(t);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
    drainExceptions(t);
  });
}
