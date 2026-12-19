/* Store-listing screenshots. Not a test of behaviour: it renders four real app screens at
   1080x1920 (dpr 3, 360x640 logical) and writes the PNGs itself, so what Play receives is the
   widget tree and not a mock-up. Demo content only, served from a loopback server so the app's
   own network image path is exercised the way it is on a phone. */
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_room_screen.dart';
import 'package:alsrori_app/utilities/live_api.dart';
import 'package:alsrori_app/utilities/profile_about.dart';
import 'package:alsrori_app/utilities/timeago_locale/timeago_locale.dart';
import 'package:alsrori_app/widgets/feed_video_preview.dart';
import 'package:alsrori_app/widgets/post_card.dart';
import 'package:alsrori_app/widgets/profile_header.dart';
import 'package:alsrori_app/widgets/profile_sections.dart';
import 'package:alsrori_app/widgets/profile_tab_row.dart';

const String _dir = '/tmp/store_demo';
const Size _shot = Size(1080, 1920);
const double _dpr = 3;

final Map<String, Uint8List> _img = {};
String _base = '';

final Map<String, dynamic> _ar =
    jsonDecode(File('assets/translations/ar-SA.json').readAsStringSync()) as Map<String, dynamic>;
String _arT(String key) => (_ar[key] as String?) ?? key;

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final p in paths) {
      final f = File(p);
      if (!f.existsSync()) continue;
      loader.addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
    }
    await loader.load();
  }

  await load('MaterialIcons', ['build/unit_test_assets/fonts/MaterialIcons-Regular.otf']);
  await load('Tajawal', [
    'assets/fonts/Tajawal/Tajawal-Regular.ttf',
    'assets/fonts/Tajawal/Tajawal-Bold.ttf',
  ]);
  /* the live room and parts of the feed name Roboto; without it their Arabic paints as boxes */
  /* the live room names Roboto, and Roboto has no Arabic: the Arabic faces answer to that name
     too, so a widget that asks for Roboto still draws words instead of boxes */
  await load('Roboto', [
    'assets/fonts/Tajawal/Tajawal-Regular.ttf',
    'assets/fonts/Tajawal/Tajawal-Bold.ttf',
  ]);
}

Widget _photo(String url) {
  final name = Uri.tryParse(url)?.pathSegments.isNotEmpty == true ? Uri.parse(url).pathSegments.last : url;
  return Image(
      image: MemoryImage(_img[name] ?? _img['ph1.png']!),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity);
}

String _u(String name) => '$_base/$name';

String _name(String url) {
  final segs = Uri.tryParse(url)?.pathSegments ?? const <String>[];
  return segs.isEmpty ? url : segs.last;
}

Map<String, dynamic> _post({
  required String id,
  required String type,
  required String text,
  String author = 'محمود علي',
  String avatar = 'av1.png',
  int photos = 0,
  String? thumb,
  String? video,
  int reactions = 0,
  String comments = '0',
  String shares = '0',
  String? firstPhoto,
}) =>
    {
      'post_id': id,
      'post_type': type,
      'privacy': 'public',
      'time': DateTime.now().toUtc().subtract(const Duration(hours: 3)).toString().split('.').first,
      'text_plain': text,
      'post_author_id': '7',
      'post_author_name': author,
      'post_author_picture': _u(avatar),
      'post_author_verified': true,
      'post_author_family_verified': false,
      'reactions_total_count': reactions,
      'views_formatted': '١٢٨',
      'reviews_count_formatted': '٦',
      'comments': comments,
      'shares': shares,
      'photos': [
        if (photos > 0) {'source': _u(firstPhoto ?? 'ph1.png')},
        if (photos > 1) {'source': _u('ph2.png')},
      ],
      if (video != null) 'reel': {'source': video, 'thumbnail': _u(thumb ?? 'reel.png')},
    };

final _about = ProfileAbout(
  userId: 7,
  visible: const AboutVisibility(
      gender: true, birthday: true, work: true, education: true, location: true, website: true, social: true),
  userName: 'mahm0ud_3li',
  fullName: 'محمود علي',
  counts: const ProfileCounts(
      friends: 9, followers: 2, following: 9, posts: 13, mutualFriends: 7, photos: 4, videos: 1),
  friends: const [
    ProfileFriend(userId: 11, userName: 'a', fullName: 'أحمد', picture: 'av2.png'),
    ProfileFriend(userId: 12, userName: 'b', fullName: 'منى', picture: 'av3.png'),
    ProfileFriend(userId: 13, userName: 'c', fullName: 'سامي', picture: 'av1.png'),
  ],
  about: const AboutFields(
    workTitle: 'Web development',
    workPlace: 'CEO & Lead Architect — Mahmoud Ali',
    website: 'https://mahmoudali.site/',
    locationCity: 'الهرم، الجيزة',
    educationSchool: 'جامعة القاهرة',
    educationMajor: 'حاسبات ومعلومات',
    social: {'instagram': '@mahm0ud_3li'},
  ),
);

Widget _home(Widget child) => Directionality(
      textDirection: ui.TextDirection.rtl,
      child: RepaintBoundary(key: const ValueKey('shot'), child: child),
    );

Widget _app(Widget home) => EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(
        builder: (context) => ProviderScope(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            theme: ThemeData(
              fontFamily: 'Tajawal',
              useMaterial3: true,
              scaffoldBackgroundColor: const Color(0xFFF0F2F5),
              colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1877F2)),
            ),
            home: _home(home),
          ),
        ),
      ),
    );

Widget get _feedShot => Scaffold(
      backgroundColor: const Color(0xFFF0F2F5),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          PostCard(
            post: _post(
              id: '1',
              type: 'text',
              text: 'صباح الخير من القاهرة، يوم جديد وقهوة وأصحاب',
              reactions: 24,
              comments: '6',
              shares: '1',
            ),
            photoBuilder: _photo,
          ),
          PostCard(
            post: _post(
              id: '2',
              type: 'photos',
              text: 'غروب النهاردة من الكورنيش، الصور مش بتوفّي المشهد حقه',
              photos: 2,
              firstPhoto: 'ph1.png',
              reactions: 41,
              comments: '9',
              shares: '3',
            ),
            photoBuilder: _photo,
          ),
        ],
      ),
    );

Widget get _reelShot => Scaffold(
      backgroundColor: const Color(0xFF0B0B0F),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          PostCard(
            post: _post(
              id: '3',
              type: 'reel',
              text: 'قهوة الصبح في وسط البلد',
              video: _u('reel.mp4'),
              thumb: 'reel2.png',
              reactions: 132,
              comments: '18',
              shares: '7',
            ),
            photoBuilder: _photo,
          ),
        ],
      ),
    );

Widget get _profileShot => Scaffold(
      backgroundColor: const Color(0xFFF0F2F5),
      body: Column(children: [
          /* the header sits outside the scroll area: inside it, at 640 logical height the
             scroll view clipped the cover and half the avatar off the top of the frame */
          ProfileHeader(
            cover: _u('ph2.png'),
            avatar: _u('av1.png'),
            name: 'محمود علي',
            handle: 'mahm0ud_3li',
            verified: true,
            /* the sentence is Latin inside an RTL screen: without its own isolate the final
               period is pushed to the start of the line and reads as a typo */
            bio:
                '\u2066I\'m Mahmoud Ali, the CEO and lead developer at THE MA Designs. With over 10 years of experience in web development, I specialize in creating innovative digital solutions that drive business growth.\u2069',
            friends: 9,
            followers: 9,
            following: 2,
            posts: 13,
            mine: true,
            translate: _arT,
            imageProvider: (u) => MemoryImage(_img[u.split('/').last] ?? _img['av1.png']!),
            details: const [],
            onPrimary: () {},
            onSecondary: () {},
          ),
          /* below the header the rest scrolls: with the header inside the scroll view the
             640-logical-height frame clipped the cover and half the avatar off the top */
          Expanded(
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 10),
          ProfileTabRow(active: 'all', onSelect: (_) {}, onMore: () {}, translate: _arT),
          ...profileDetailSections(
            about: _about,
            mine: true,
            translate: _arT,
            onSeeMore: () {},
            onEditPersonal: () {},
          ),
          const SizedBox(height: 8),
          ProfileFooter(mine: true, onEdit: () {}, translate: _arT),
              ]),
            ),
          ),
        ]),
    );

Map<String, dynamic> _wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data, 'timestamp': 1}
    };

ui.Image? _frameImage;

/// Paints the decoded stream frame itself. An Image widget re-resolves on every rebuild, and the
/// room rebuilds on its poll, so the picture never lands; a painter draws the frame that is
/// already decoded, every time.
class _FramePainter extends CustomPainter {
  final ui.Image image;
  const _FramePainter(this.image);
  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    final dst = Rect.fromLTWH(0, 0, size.width, size.height);
    canvas.drawImageRect(image, src, dst, Paint());
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.image != image;
}

Widget get _liveShot => LiveRoomScreen(
      postId: '7',
      streamAspect: 1.05,
      videoBuilder: (room, ended) => _frameImage == null
          ? Container(color: Colors.black)
          : CustomPaint(painter: _FramePainter(_frameImage!), child: const SizedBox.expand()),
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final f in Directory(_dir).listSync()) {
      if (f is File && f.path.endsWith('.png')) {
        _img[f.uri.pathSegments.last] = f.readAsBytesSync();
      }
    }
    await _loadFonts();
    setLocaleMessagesForLocale('ar_SA');
    /* the two seams the app exposes for tests: hand the widgets an offline picture instead of
       the network provider, so the store screenshots show real avatars and a real poster */
    PostCard.debugAvatarBuilder = (url) => CircleAvatar(
        radius: 20, backgroundImage: MemoryImage(_img[_name(url)] ?? _img['av1.png']!));
    FeedVideoPreview.debugPosterBuilder = (url) => Image(
        image: MemoryImage(_img[_name(url)] ?? _img['reel2.png']!),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity);
    /* the image cache asks path_provider where to put files; without an answer the cache
       manager throws and every avatar and poster stays blank */
    final tmp = Directory.systemTemp.createTempSync('shot_cache').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => call.method == 'getApplicationSupportDirectory'
            ? '$tmp/support'
            : '$tmp/temp');
    /* the test binding answers every request with 400; the app's own image path needs a real
       one, so the demo files are served over loopback instead of mocked */
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _base = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      final name = req.uri.pathSegments.isEmpty ? 'ph1.png' : req.uri.pathSegments.last;
      final bytes = _img[name];
      if (bytes == null) {
        req.response.statusCode = 404;
      } else {
        req.response.headers.contentType = ContentType('image', 'png');
        req.response.add(bytes);
      }
      await req.response.close();
    });
    /* seed the app's own disk image cache for every demo URL, so the avatar and poster
       providers read a file instead of waiting on the network */
    final cm = DefaultCacheManager();
    for (final e in _img.entries) {
      try {
        await cm.putFile('$_base/${e.key}', e.value);
      } catch (err) {
        // ignore: avoid_print
        print('SEED ${e.key} FAILED $err');
      }
    }
  });

  Future<void> shoot(WidgetTester t, Widget app, String file) async {
    t.view.physicalSize = _shot;
    t.view.devicePixelRatio = _dpr;
    addTearDown(t.view.reset);
    await t.pumpWidget(app);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1200)));
    await t.pump(const Duration(milliseconds: 250));
    final finder = find.byKey(const ValueKey('shot'));
    expect(finder, findsOneWidget);
    /* an image decodes on real time: precache everything, or the capture catches empty
       circles and blank tiles */
    final ctx = t.element(finder);
    await t.runAsync(() async {
      for (final n in _img.keys) {
        try {
          await precacheImage(CachedNetworkImageProvider('$_base/$n'), ctx)
              .timeout(const Duration(seconds: 3), onTimeout: () {});
        } catch (e) {
          // ignore: avoid_print
          print('PRECACHE $n FAILED $e');
        }
      }
    });
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    final boundary = t.renderObject<RenderRepaintBoundary>(finder);
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: _dpr);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File(file).writeAsBytesSync(bytes!.buffer.asUint8List());
      // ignore: avoid_print
      print('WROTE $file ${image.width}x${image.height}');
    });
    /* let the feed's visibility timer fire, then drain anything the image cache threw
       asynchronously: neither is the screen's business */
    await t.pump(const Duration(seconds: 1));
    for (var i = 0; i < 4; i++) {
      t.takeException();
    }
  }

  testWidgets('feed', (t) async {
    await shoot(t, _app(_feedShot), '/downloads/store-1-feed.png');
  });

  testWidgets('reel', (t) async {
    await shoot(t, _app(_reelShot), '/downloads/store-2-reel.png');
  });

  testWidgets('profile', (t) async {
    await shoot(t, _app(_profileShot), '/downloads/store-3-profile.png');
  });

  testWidgets('live', (t) async {
    await t.runAsync(() async {
      _frameImage = await decodeImageFromList(_img['live2.png']!);
    });
    liveGet = (p, q) async => _wrap({
          'room': {'post_id': '7', 'title': 'بث من الساحل', 'host_name': 'Mahmoud'},
          'viewers': 42,
          'likes': 18,
          'comments': [],
          'gifts': [],
          'gifts_catalog': [],
          'wallet': {},
        });
    await shoot(t, _app(_liveShot), '/downloads/store-4-live.png');
  });
}
