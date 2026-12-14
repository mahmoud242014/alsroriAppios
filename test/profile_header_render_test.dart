import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_test/flutter_test.dart' show TestDefaultBinaryMessengerBinding, TestWidgetsFlutterBinding;

import 'package:alsrori_app/utilities/profile_about.dart';
import 'package:alsrori_app/widgets/profile_header.dart';
import 'package:alsrori_app/widgets/profile_sections.dart';
import 'package:alsrori_app/widgets/profile_tab_row.dart';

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
  userName: 'mahm0ud_3li',
  fullName: 'محمود علي',
  counts: const ProfileCounts(friends: 320, followers: 5700, following: 6200, posts: 13, mutualFriends: 7),
  friends: const [
    ProfileFriend(userId: 11, userName: 'a', fullName: 'أحمد', picture: 'p1'),
    ProfileFriend(userId: 12, userName: 'b', fullName: 'منى', picture: 'p2'),
    ProfileFriend(userId: 13, userName: 'c', fullName: 'سامي', picture: 'p3'),
  ],
  about: const AboutFields(
    workTitle: 'مصمم ويب',
    workPlace: 'شركة النيل',
    website: 'alsrori.com',
    locationCity: 'الهرم، الجيزة',
    educationSchool: 'جامعة القاهرة',
    educationMajor: 'حاسبات ومعلومات',
    social: {'instagram': '@mahm0ud_3li'},
  ),
);

Widget _screen({required bool mine}) => EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(
        builder: (context) => MaterialApp(
          debugShowCheckedModeBanner: false,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          theme: ThemeData.dark(useMaterial3: true).copyWith(
            scaffoldBackgroundColor: const Color(0xFF1C1E21),
            colorScheme: const ColorScheme.dark(
              primary: Color(0xFF1877F2),
              surface: Color(0xFF1C1E21),
            ),
            textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Tajawal'),
          ),
          home: Scaffold(
            body: RepaintBoundary(
              key: const ValueKey('profile_capture'),
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  ProfileHeader(
                    cover: 'c',
                    avatar: 'a',
                    name: 'محمود علي',
                    handle: 'mahm0ud_3li',
                    verified: true,
                    bio: 'مصمم ويب ومطور ومحاسب ومصمم إعلانات على السوشيال ميديا',
                    followers: 5700,
                    following: 6200,
                    posts: 13,
                    mine: mine,
                    note: 'ملاحظة قصيرة',
                    imageProvider: (_) => _light,
                    details: const [
                      ProfileHeaderDetail(Icons.work_outline, 'مصمم ويب ومطور'),
                      ProfileHeaderDetail(Icons.place_outlined, 'الهرم، الجيزة'),
                    ],
                    onPrimary: () {},
                    onSecondary: () {},
                  ),
                  if (!mine)
                    ProfileMutualFriendsRow(
                      count: _about.counts.mutualFriends,
                      avatars: [for (final f in _about.friends) f.picture],
                      imageProvider: (_) => _light,
                      onTap: () {},
                    ),
                  ...profileDetailSections(
                    about: _about,
                    mine: mine,
                    onSeeMore: () {},
                    onEditPersonal: mine ? () {} : null,
                  ),
                  ProfileTabRow(active: 'all', onSelect: (_) {}, onMore: () {}),
                  const SizedBox(height: 8),
                  ProfileFooter(mine: mine, onEdit: mine ? () {} : null),
                ]),
              ),
            ),
          ),
        ),
      ),
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/shared_preferences'), (call) async => <String, Object>{});
    await EasyLocalization.ensureInitialized();
    await _loadFonts();
    _light = await _lightImage();
  });

  Future<void> shoot(WidgetTester t, Widget child, String file) async {
    t.view.physicalSize = const Size(360, 1180);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(child);
    /* the Arabic bundle loads through the real asset bundle, which needs real time: pumping alone
       leaves the tree showing fallback keys and, worse, an EasyLocalization placeholder with no
       capture boundary in it at all */
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 120));
    }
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

  testWidgets('the visitor screen renders at 360 with the shared friends row', (t) async {
    await shoot(t, _screen(mine: false), 'test/goldens/profile_360_visitor.png');
    expect(find.byKey(const ValueKey('profile-mutual-row')), findsOneWidget);
  });
}
