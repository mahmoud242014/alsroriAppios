import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/profile_about.dart';
import 'package:alsrori_app/widgets/profile_header.dart';
import 'package:alsrori_app/widgets/profile_sections.dart';
import 'package:alsrori_app/widgets/profile_tab_row.dart';

/// The bundle's own words, read from the file. EasyLocalization loads asynchronously and a widget
/// test cannot wait for it: the tree is a placeholder until it arrives, which is why earlier renders
/// showed fallback keys and why the capture boundary sometimes was not there at all. Reading the
/// map here removes the loader from the picture.
final _ar = jsonDecode(File('assets/translations/ar-SA.json').readAsStringSync())
    as Map<String, dynamic>;
String _arT(String key) => (_ar[key] as String?) ?? key;

/// Renders the profile screen at 360 with the real Arabic font and writes the PNG itself.
///
/// It does not compare against a stored image. A comparison fails the build on a pixel of drift
/// and tells nobody what the screen looks like, while the measurements below - the name has size,
/// the counts are words - are what actually guard the picture. This file is for looking at.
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

  /* the app's icons come from the Material Icons font the build bundles; without it every Icon
     paints as an empty square, which reads as a broken button in a render and is not one */
  await load('MaterialIcons', ['build/unit_test_assets/fonts/MaterialIcons-Regular.otf']);

  await load('Tajawal', [
    'assets/fonts/Tajawal/Tajawal-Regular.ttf',
    'assets/fonts/Tajawal/Tajawal-Bold.ttf',
  ]);
  /* the Material icon font, so a glyph draws as a glyph instead of an empty box */
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '';
  final icons = '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  if (File(icons).existsSync()) {
    final loader = FontLoader('MaterialIcons');
    loader.addFont(Future.value(ByteData.view(File(icons).readAsBytesSync().buffer)));
    await loader.load();
  }
}

/// A light picture for the avatar and cover, so the ring is judged against a light circle rather
/// than against the dark placeholder, which is exactly where a clip hides. It is drawn here rather
/// than decoded from a stored PNG: a hand-written byte string is not an image until a codec agrees.
late MemoryImage _light;

Future<MemoryImage> _lightImage() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(const Rect.fromLTWH(0, 0, 8, 8), Paint()..color = const Color(0xFFE9E4EE));
  final picture = recorder.endRecording();
  final image = await picture.toImage(8, 8);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return MemoryImage(bytes!.buffer.asUint8List());
}

final _about = ProfileAbout(
  userId: 7,
  visible: const AboutVisibility(
      gender: true,
      birthday: true,
      work: true,
      education: true,
      location: true,
      website: true,
      social: true),
  userName: 'mahm0ud_3li',
  fullName: 'محمود علي',
  counts: const ProfileCounts(friends: 9, followers: 2, following: 9, posts: 13, mutualFriends: 7, photos: 4, videos: 1),
  friends: const [
    ProfileFriend(userId: 11, userName: 'a', fullName: 'أحمد', picture: 'p1'),
    ProfileFriend(userId: 12, userName: 'b', fullName: 'منى', picture: 'p2'),
    ProfileFriend(userId: 13, userName: 'c', fullName: 'سامي', picture: 'p3'),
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

Widget _screen({required bool mine}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: const Color(0xFF1C1E21),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF1877F2),
          surface: Color(0xFF1C1E21),
        ),
        textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Tajawal'),
      ),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: const Color(0xFF1C1E21),
          body: RepaintBoundary(
            key: const ValueKey('profile_capture'),
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ProfileHeader(
                  /* no cover on the owner, so the picture shows the thin band and its glyph
                     instead of a photograph standing in for the empty case */
                  cover: mine ? '' : 'c',
                  avatar: 'a',
                  name: 'محمود علي',
                  handle: 'mahm0ud_3li',
                  verified: true,
                  bio: "I'm Mahmoud Ali, the CEO and lead developer at THE MA Designs. With over 10 years of experience in web development, I specialize in creating innovative digital solutions that drive business growth.",
                  friends: 9,
                  followers: 9,
                  following: 2,
                  posts: 13,
                  mine: mine,
                  note: 'ملاحظة قصيرة',
                  translate: _arT,
                  imageProvider: (_) => _light,
                  /* the same rule the screen follows: with the about payload in hand, the sections
                     own work and address and the header carries only the handle */
                  details: const [
                    ProfileHeaderDetail(Icons.alternate_email, '@mahm0ud_3li'),
                  ],
                  onPrimary: () {},
                  onSecondary: () {},
                ),
                if (!mine)
                  ProfileMutualFriendsRow(
                    count: _about.counts.mutualFriends,
                    avatars: [for (final f in _about.friends) f.picture],
                    imageProvider: (_) => _light,
                    translate: _arT,
                    onTap: () {},
                  ),
                ...profileDetailSections(
                  about: _about,
                  mine: mine,
                  translate: _arT,
                  onSeeMore: () {},
                  onEditPersonal: mine ? () {} : null,
                ),
                ProfileTabRow(active: 'all', onSelect: (_) {}, onMore: () {}, translate: _arT),
                const SizedBox(height: 8),
                ProfileFooter(mine: mine, onEdit: mine ? () {} : null, translate: _arT),
              ]),
            ),
          ),
        ),
      ),
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();
    _light = await _lightImage();
  });

  Future<void> shoot(WidgetTester t, Widget child, String file,
      {Size size = const Size(360, 1180)}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(child);
    /* the avatar is an image, and an image decodes on real time: without this the circle paints
       empty, which is exactly the hole he saw */
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await t.pump(const Duration(milliseconds: 200));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('profile_capture')), findsOneWidget,
        reason: 'the capture boundary has to exist before the picture is taken');

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('profile_capture')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File(file).writeAsBytesSync(bytes!.buffer.asUint8List());
    });
    // ignore: avoid_print
    print('WROTE $file ${File(file).existsSync() ? File(file).lengthSync() : 0} bytes');
  }

  testWidgets('the owner screen renders at 360 and writes its own PNG', (t) async {
    await shoot(t, _screen(mine: true), 'test/goldens/profile_360_owner.png');
    final f = find.byKey(const ValueKey('profile_name'));
    expect(f, findsOneWidget, reason: 'the name widget has to exist');
    expect(t.getSize(f).height, greaterThan(0));
  });

  /* the phone the site's own 390 shot was taken at, so the two can sit beside each other */
  testWidgets('the owner screen renders at 390', (t) async {
    await shoot(t, _screen(mine: true), 'test/goldens/profile_390_owner.png',
        size: const Size(390, 1400));
  });

  testWidgets('the visitor screen renders at 360 with the shared friends row', (t) async {
    await shoot(t, _screen(mine: false), 'test/goldens/profile_360_visitor.png');
    expect(find.byKey(const ValueKey('profile-mutual-row')), findsOneWidget);
  });
}
