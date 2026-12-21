import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/system_provider.dart';
import 'package:alsrori_app/screens/conversation/components/chat_message.dart';
import 'package:alsrori_app/utilities/voice_clips.dart';
import 'package:alsrori_app/utilities/voice_playback.dart';

import 'support/app_fonts.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

/// A backend that answers with the clip's length, so a frame can carry a real time line.
class _FakeVoice implements VoiceAudio {
  @override
  void Function(Duration duration)? onDuration;
  @override
  void Function(Duration position)? onPosition;
  @override
  void Function(bool playing)? onPlaying;
  @override
  void Function()? onComplete;
  @override
  Future<void> open(String url) async => onDuration?.call(const Duration(seconds: 18));
  @override
  Future<void> play() async => onPlaying?.call(true);
  @override
  Future<void> pause() async => onPlaying?.call(false);
  @override
  Future<void> seek(Duration at) async => onPosition?.call(at);
  @override
  Future<void> dispose() async {}
}

Map<String, dynamic> _message({
  required String id,
  required String uid,
  required String name,
  String text = '',
  String voice = '',
  bool verified = false,
}) =>
    {
      'message_id': id,
      'user_id': uid,
      'user_name': 'fixture$uid',
      'user_fullname': name,
      'user_picture': '',
      'user_verified': verified ? '1' : '0',
      'message_decoded': text,
      'message_orginal_decoded': text,
      'image': '',
      'video': '',
      'voice_note': voice,
      'time': '2026-12-20 09:00:00',
      'reactions': <String, dynamic>{},
      'reactions_total_count': 0,
      'post': null,
    };

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIconFont();
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
    await EasyLocalization.ensureInitialized();
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  setUp(() {
    createVoiceAudio = () => _FakeVoice();
    VoiceClips.disposeAll();
  });

  tearDown(() => VoiceClips.disposeAll());

  testWidgets('a group chat row: the sender keeps his blue check, and the voice note plays in place',
      (t) async {
    t.view.physicalSize = const Size(393 * 3, 560 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    final incoming = _message(
        id: '1', uid: '2', name: 'محمود علي', voice: 'note-1.m4a', verified: true);
    final incomingPlain = _message(
        id: '2', uid: '3', name: 'سارة أحمد', text: 'أهلاً بيك، وصلت الرسالة الصوتية');

    await t.pumpWidget(ProviderScope(
      overrides: [
        systemProvider.overrideWithValue({
          'system_uploads': 'https://example.invalid/uploads',
          'reactions_enabled': <String, dynamic>{},
        }),
      ],
      child: EasyLocalization(
        supportedLocales: const [Locale('ar', 'SA')],
        path: 'assets/translations',
        assetLoader: const _Disk(),
        fallbackLocale: const Locale('ar', 'SA'),
        startLocale: const Locale('ar', 'SA'),
        child: Builder(builder: (context) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData.light(),
          locale: context.locale,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          home: RepaintBoundary(
            key: const ValueKey('frame'),
            child: Directionality(
              textDirection: ui.TextDirection.rtl,
              child: Scaffold(
                backgroundColor: Colors.white,
                body: ListView(children: [
                  ChatMessage(
                    message: incoming,
                    isCurrentUser: false,
                    isMultipleRecipients: true,
                    onReact: () {},
                  ),
                  ChatMessage(
                    message: incomingPlain,
                    isCurrentUser: false,
                    isMultipleRecipients: true,
                    onReact: () {},
                  ),
                ]),
              ),
            ),
          ),
        )),
      ),
    ));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }

    // the sender's name carries the blue check, and only the verified sender's row does
    expect(find.byKey(const Key('chat_sender_name')), findsNWidgets(2));
    expect(find.byIcon(Icons.verified), findsOneWidget);
    final name = t.getRect(find.byKey(const Key('chat_sender_name')).first);
    final tick = t.getRect(find.byIcon(Icons.verified));
    expect(tick.center.dy, closeTo(name.center.dy, 4), reason: 'the check sits on the name line');

    // the voice note is one player with its own length, not a bare bar
    expect(find.byKey(const Key('voice_note_player')), findsOneWidget);
    expect(find.text('\u20660:00 / 0:18\u2069'), findsOneWidget);

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/chat_voice_verified.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    await t.pump(const Duration(seconds: 1));
  });
}
