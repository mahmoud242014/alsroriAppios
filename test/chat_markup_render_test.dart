import 'support/material_font.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/conversation/components/message/message_bubble.dart';
import 'package:alsrori_app/utilities/functions.dart';

/// The client's message, drawn by the app's own bubble, as pixels.
///
/// The site stores a message's newlines as `<br>`, and the app used to draw the tags: the bubble
/// on his phone read "استني </br> بقى عشان حوار الـ call". This renders the same body through the
/// same reader the bubble uses and saves the frame, so the fix is checked as a picture and not
/// only as a string.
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

Widget _row(Widget bubble, {required bool mine}) => Row(
      mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
      children: [Flexible(child: bubble)],
    );

Widget _bubble(String body, {required bool mine}) => MessageBubble(
      message: {'message_id': 'm-${mine ? 'mine' : 'theirs'}', 'time': '2026-12-28 21:40:00'},
      isCurrentUser: mine,
      child: Text(
        chatMessageText({'message_decoded': body}),
        key: ValueKey('body-${mine ? 'mine' : 'theirs'}'),
        textDirection: ui.TextDirection.rtl,
        style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.45),
      ),
      reactions: const {},
      hasReactions: false,
      onReact: () {},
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

  testWidgets('the stored message draws as two lines with no tags in sight', (t) async {
    t.view.physicalSize = const Size(360, 700);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);

    /* the exact body the site handed the app */
    const stored = 'استني </br> بقى عشان حوار الـ call <br/> </br>';

    await t.pumpWidget(EasyLocalization(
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
          home: Scaffold(
            backgroundColor: const Color(0xFF0E1621),
            body: Center(
              child: RepaintBoundary(
                key: const ValueKey('frame'),
                child: Container(
                  width: 340,
                  padding: const EdgeInsets.all(12),
                  color: const Color(0xFF0E1621),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      /* the message that started it: one line, sent as a question */
                      _row(_bubble('استني <br/> بقى عشان حوار الـ call', mine: false), mine: false),
                      const SizedBox(height: 10),
                      /* and a real two-line message, to prove a break stays a break */
                      _row(_bubble('السطر الأول<br>السطر التاني', mine: true), mine: true),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ));

    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 50));
    }

    final drawn = t
        .widgetList<Text>(find.byType(Text))
        .map((w) => w.data ?? '')
        .where((s) => s.contains('استني') || s.contains('السطر'))
        .toList();
    expect(drawn, isNotEmpty, reason: 'the bubble has to be on screen to be photographed');
    for (final text in drawn) {
      expect(text.contains('<br'), isFalse, reason: 'no tag may reach the bubble: $text');
      expect(text.contains('</br>'), isFalse);
    }
    /* the message the client saw now reads as one sentence on its own line, then the rest */
    expect(chatMessageText({'message_decoded': stored}),
        'استني\nبقى عشان حوار الـ call');

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/chat_no_html.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
