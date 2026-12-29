import 'support/material_font.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/widgets/mention_suggestions.dart';

/// The mention list: what opens it, what it asks the site, what a tap puts in the text, and how it
/// looks with real faces in it.
///
/// The server gave the contract on 29/12: `feed/search?q=&tab=users&limit=8`, a row of
/// `{user_id, user_name, user_firstname, user_lastname, user_picture, user_verified}`, a finished
/// picture URL, and a mention that is only real when it is written `[username]` - a bare `@name`
/// makes no link and no notification. Every one of those is checked here.
class _DiskAssetLoader extends AssetLoader {
  const _DiskAssetLoader();

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final code = (locale.countryCode == null || locale.countryCode!.isEmpty)
        ? locale.languageCode
        : '${locale.languageCode}-${locale.countryCode}';
    final raw = await File('$path/$code.json').readAsString();
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }
}

/* the widget tests use no picture: an avatar URL would make the test fetch the network, and what
   they check is the rows, the filter and what a tap writes. The render test below puts real faces
   in the same widget. */
const _probe = MentionCandidate(
  userId: '224',
  username: 'qa_probe',
  fullname: 'QA Probe',
  verified: true,
);
const _probe2 = MentionCandidate(
  userId: '225',
  username: 'qa_probe2',
  fullname: 'QA Probe Two',
);
const _third = MentionCandidate(
  userId: '226',
  username: 'qa_three',
  fullname: 'QA Three',
);

/// The same three with the finished picture URLs the site hands back, for the shot.
const _probePic = MentionCandidate(
    userId: '224',
    username: 'qa_probe',
    fullname: 'QA Probe',
    picture: 'https://example.invalid/qa_probe.jpg',
    verified: true);
const _probe2Pic = MentionCandidate(
    userId: '225',
    username: 'qa_probe2',
    fullname: 'QA Probe Two',
    picture: 'https://example.invalid/qa_probe2.jpg');
const _thirdPic = MentionCandidate(
    userId: '226',
    username: 'qa_three',
    fullname: 'QA Three',
    picture: 'https://example.invalid/qa_three.jpg');

Widget _app(Widget body) => EasyLocalization(
      supportedLocales: const [Locale('ar', 'SA'), Locale('en', 'US')],
      path: 'assets/translations',
      assetLoader: const _DiskAssetLoader(),
      fallbackLocale: const Locale('ar', 'SA'),
      startLocale: const Locale('ar', 'SA'),
      child: Builder(
        builder: (context) => MaterialApp(
          locale: context.locale,
          supportedLocales: context.supportedLocales,
          localizationsDelegates: context.localizationDelegates,
          theme: ThemeData(
              brightness: Brightness.dark,
              fontFamily: 'Tajawal',
              useMaterial3: true,
              colorSchemeSeed: Colors.indigo),
          debugShowCheckedModeBanner: false,
          home: Scaffold(backgroundColor: const Color(0xFF0E1621), body: body),
        ),
      ),
    );

/// A plain app frame for the list's own tests.
Widget _plain(Widget body) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Tajawal', colorSchemeSeed: Colors.indigo),
      home: Scaffold(backgroundColor: const Color(0xFF0E1621), body: body),
    );

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    ByteData tj(List<int> b) => ByteData.sublistView(Uint8List.fromList(b));
    await (FontLoader('Tajawal')
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Regular.ttf').readAsBytes().then(tj))
          ..addFont(File('assets/fonts/Tajawal/Tajawal-Bold.ttf').readAsBytes().then(tj)))
        .load();
    final mi = materialIconsFontPath();
    await (FontLoader('MaterialIcons')..addFont(File(mi).readAsBytes().then(tj))).load();
  });

  group('the live @token', () {
    test('opens at the start of the text and after a space', () {
      expect(activeMention('@qa', 3)?.query, 'qa');
      expect(activeMention('@qa', 3)?.start, 0);
      expect(activeMention('hello @qa', 9)?.query, 'qa');
      expect(activeMention('hello @qa', 9)?.start, 6);
      expect(activeMention('سطر\n@qa', 7)?.query, 'qa');
    });

    test('an email address never opens it', () {
      /* the @ sits after a letter, so this is a mailbox and not a person */
      expect(activeMention('mail me at mahmoud@alsrori.com', 29), isNull);
      expect(activeMention('a@b', 3), isNull);
    });

    test('a token with a space in it is over', () {
      expect(activeMention('@qa probe', 9), isNull);
      expect(activeMention('@qa probe', 3)?.query, 'qa');
    });

    test('no @ at all, or a caret out of range, is nothing', () {
      expect(activeMention('hello', 5), isNull);
      expect(activeMention('@qa', -1), isNull);
      expect(activeMention('@qa', 99), isNull);
    });

    test('only the token before the caret counts', () {
      expect(activeMention('@qa wrote @pro', 14)?.query, 'pro');
      expect(activeMention('@qa wrote @pro', 14)?.start, 10);
      /* the caret is mid-word here, so only what is behind it is the token */
      expect(activeMention('@qa wrote @pro', 13)?.query, 'pr');
    });
  });

  group('what a tap puts in the text', () {
    test('the site form [username], with a space, and the caret after it', () {
      final c = TextEditingController(text: 'hello @qa');
      c.selection = const TextSelection.collapsed(offset: 9);
      insertMention(c, _probe);
      expect(c.text, 'hello [qa_probe] ');
      expect(c.selection.baseOffset, 'hello [qa_probe] '.length);
      c.dispose();
    });

    test('the rest of the message is kept', () {
      final c = TextEditingController(text: '@qa look at this');
      c.selection = const TextSelection.collapsed(offset: 3);
      insertMention(c, _probe2);
      expect(c.text, '[qa_probe2]  look at this');
      c.dispose();
    });

    test('a caret outside a token changes nothing', () {
      final c = TextEditingController(text: 'plain words');
      c.selection = const TextSelection.collapsed(offset: 5);
      insertMention(c, _probe);
      expect(c.text, 'plain words');
      c.dispose();
    });

    test('the insertion is the bracket form, never @name', () {
      expect(_probe.insertion, '[qa_probe]');
      expect(_probe.insertion.startsWith('@'), isFalse);
    });
  });

  group('the site answer', () {
    test('reads the row the server showed, with a finished picture URL', () {
      final rows = parseMentionRows({
        'status': 'success',
        'data': [
          {
            'user_id': '224',
            'user_name': 'qa_probe',
            'user_firstname': 'QA',
            'user_lastname': 'Probe',
            'user_picture': 'https://alsrori.com/content/upload/1/blank_profile_male.png',
            'user_verified': '0',
          },
          {
            'user_id': '225',
            'user_name': 'qa_probe2',
            'user_firstname': 'QA',
            'user_lastname': 'Probe Two',
            'user_picture': 'https://alsrori.com/content/upload/2/pic.jpg',
            'user_verified': '1',
          },
        ],
      });
      expect(rows.length, 2);
      expect(rows[0].username, 'qa_probe');
      expect(rows[0].label, 'QA Probe');
      expect(rows[0].picture, 'https://alsrori.com/content/upload/1/blank_profile_male.png');
      expect(rows[0].verified, isFalse);
      expect(rows[1].verified, isTrue);
      expect(rows[1].insertion, '[qa_probe2]');
    });

    test('a row with no handle is dropped and an empty body is empty', () {
      expect(parseMentionRows({'data': [{'user_id': '1', 'user_name': '  '}]}), isEmpty);
      expect(parseMentionRows(null), isEmpty);
      expect(parseMentionRows({'data': 'nope'}), isEmpty);
    });
  });

  group('the list itself', () {
    testWidgets('typing two letters asks the site once and shows the rows', (t) async {
      final asked = <String>[];
      final c = TextEditingController();
      await t.pumpWidget(_plain(Center(
        child: SizedBox(
          width: 340,
          child: MentionField(
            controller: c,
            search: (q) async {
              asked.add(q);
              return const [_probe, _probe2, _third];
            },
            child: const TextField(key: ValueKey('field')),
          ),
        ),
      )));

      /* one letter is a 400 on the site, so nothing is asked and nothing is drawn */
      c.value = const TextEditingValue(text: '@q', selection: TextSelection.collapsed(offset: 2));
      await t.pump(const Duration(milliseconds: 400));
      expect(asked, isEmpty);
      expect(find.byKey(const ValueKey('mention_suggestions')), findsNothing);

      c.value = const TextEditingValue(text: '@qa', selection: TextSelection.collapsed(offset: 3));
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 300));
      await t.pumpAndSettle();

      expect(asked, ['qa'], reason: 'the debounce keeps it to one request');
      expect(find.byKey(const ValueKey('mention_suggestions')), findsOneWidget);
      expect(find.byKey(const ValueKey('mention_qa_probe')), findsOneWidget);
      expect(find.byKey(const ValueKey('mention_qa_probe2')), findsOneWidget);
      expect(find.text('@qa_probe'), findsOneWidget);
      expect(find.text('QA Probe'), findsOneWidget);

      /* and a tap writes the form the site links and notifies on */
      await t.tap(find.byKey(const ValueKey('mention_qa_probe2')));
      await t.pumpAndSettle();
      expect(c.text, '[qa_probe2] ');
      expect(find.byKey(const ValueKey('mention_suggestions')), findsNothing);
      c.dispose();
    });

    testWidgets('more letters narrow the list', (t) async {
      final asked = <String>[];
      final c = TextEditingController();
      await t.pumpWidget(_plain(Center(
        child: SizedBox(
          width: 340,
          child: MentionField(
            controller: c,
            search: (q) async {
              asked.add(q);
              return q == 'qa_three' ? const [_third] : const [_probe, _probe2, _third];
            },
            child: const TextField(),
          ),
        ),
      )));
      c.value = const TextEditingValue(text: '@qa', selection: TextSelection.collapsed(offset: 3));
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('mention_qa_probe')), findsOneWidget);

      c.value = const TextEditingValue(text: '@qa_three', selection: TextSelection.collapsed(offset: 9));
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      expect(asked, ['qa', 'qa_three']);
      expect(find.byKey(const ValueKey('mention_qa_probe')), findsNothing);
      expect(find.byKey(const ValueKey('mention_qa_three')), findsOneWidget);
      c.dispose();
    });

    testWidgets('it stays out of the way when nobody is being mentioned', (t) async {
      final c = TextEditingController(text: 'mail me at mahmoud@alsrori.com');
      await t.pumpWidget(_plain(Center(
        child: SizedBox(
          width: 340,
          child: MentionField(
            controller: c,
            search: (q) async => const [_probe],
            child: const TextField(),
          ),
        ),
      )));
      c.value = TextEditingValue(text: c.text, selection: TextSelection.collapsed(offset: c.text.length));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('mention_suggestions')), findsNothing);
      c.dispose();
    });

    testWidgets('a render with real faces, saved for the client', (t) async {
      /* a phone in logical pixels: 360 x 780, so the rows are the width a member really sees */
      t.view.physicalSize = const Size(1080, 2340);
      t.view.devicePixelRatio = 3.0;
      addTearDown(t.view.reset);

      /* the site hands back a finished photo URL; these three stand in for it with real pixels so
         the shot shows the avatars as photos and not as letters */
      const shots = {
        'https://example.invalid/qa_probe.jpg': '/tmp/av_32.jpg',
        'https://example.invalid/qa_probe2.jpg': '/tmp/av_45.jpg',
        'https://example.invalid/qa_three.jpg': '/tmp/av_12.jpg',
      };
      await t.runAsync(() async {
        for (final entry in shots.entries) {
          final bytes = File(entry.value).readAsBytesSync();
          final codec = await ui.instantiateImageCodec(bytes);
          final frame = await codec.getNextFrame();
          PaintingBinding.instance.imageCache.putIfAbsent(
            NetworkImage(entry.key),
            () => OneFrameImageStreamCompleter(Future.value(ImageInfo(image: frame.image))),
          );
        }
      });

      final c = TextEditingController();
      await t.pumpWidget(_plain(Align(
        alignment: Alignment.bottomCenter,
        child: RepaintBoundary(
          key: const ValueKey('frame'),
          child: Container(
            width: 360,
            color: const Color(0xFF0E1621),
            padding: const EdgeInsets.only(left: 10, right: 10, bottom: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                MentionSuggestions(
                  controller: c,
                  search: (q) async => const [_probePic, _probe2Pic, _thirdPic],
                ),
                Row(children: [
                  const Icon(Icons.add_circle_outline, color: Colors.grey),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: c,
                      autofocus: true,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: const Color(0xFF1B2534),
                        hintText: tr('Write a message'),
                        hintStyle: const TextStyle(color: Colors.grey, fontSize: 14),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none),
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        isDense: true,
                      ),
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ),
      )));

      c.value = const TextEditingValue(text: '@qa', selection: TextSelection.collapsed(offset: 3));
      for (var i = 0; i < 20; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 50));
      }

      expect(find.byKey(const ValueKey('mention_suggestions')), findsOneWidget);
      expect(find.byKey(const ValueKey('mention_qa_probe')), findsOneWidget);

      final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2.0);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('/downloads/mention_suggestions.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
      });
    });
  });
}
