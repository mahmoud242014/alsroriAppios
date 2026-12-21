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
import 'package:alsrori_app/utilities/call_message.dart';

import 'support/app_fonts.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      Map<String, dynamic>.from(jsonDecode(
          await File('$path/${locale.languageCode}-${locale.countryCode}.json')
              .readAsString()) as Map);
}

Map<String, dynamic> _call({
  required String id,
  required String uid,
  required String kind,
  required String state,
  String? seconds,
  String text = '',
}) =>
    {
      'message_id': id,
      'user_id': uid,
      'user_name': 'fixture$uid',
      'user_fullname': 'مستخدم',
      'user_picture': '',
      'user_verified': '0',
      'message_decoded': text,
      'message_orginal_decoded': text,
      'call_kind': kind,
      'call_state': state,
      'call_duration': seconds,
      'image': '',
      'video': '',
      'voice_note': '',
      'time': '2026-12-20 09:00:00',
      'reactions': <String, dynamic>{},
      'reactions_total_count': 0,
      'post': null,
    };

void main() {
  const me = '194';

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

  test('an ordinary message is not a call row', () {
    expect(CallLog.from({'message_decoded': 'أهلاً', 'call_kind': '0'}, outgoing: false), isNull);
    expect(CallLog.from({'message_decoded': 'أهلاً'}, outgoing: false), isNull);
  });

  test('the four states the server stores read as four different outcomes', () {
    /* the shape of a real row: call_kind "1" voice "2" video, user_id the caller, call_state one of
       answered/missed/declined/cancelled, call_duration a string only when answered */
    CallLog read(String kind, String? state, Object? seconds, {bool mine = true}) => CallLog.from({
          'call_kind': kind,
          'call_state': state,
          'call_duration': seconds,
          'user_id': mine ? me : '203',
        }, outgoing: mine)!;

    final answered = read('1', 'answered', '39');
    expect(answered.outcome, CallOutcome.answered);
    expect(answered.duration, const Duration(seconds: 39));
    expect(answered.kind, CallKind.audio);

    final missed = read('2', 'missed', null);
    expect(missed.outcome, CallOutcome.unanswered);
    expect(missed.duration, Duration.zero);

    expect(read('1', 'declined', null).outcome, CallOutcome.declined);
    expect(read('1', 'cancelled', null).outcome, CallOutcome.cancelled);

    // a state the server has not shipped yet still reads as a call that was not answered
    expect(read('1', null, null).outcome, CallOutcome.unanswered);
  });

  testWidgets('call rows read in Arabic, say which way the call went, and call back on tap',
      (t) async {
    t.view.physicalSize = const Size(393 * 3, 620 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    final tapped = <bool>[];
    Widget row(Map<String, dynamic> m, {required bool mine}) => ChatMessage(
          message: m,
          isCurrentUser: mine,
          isMultipleRecipients: false,
          onReact: () {},
          onCall: (video) => tapped.add(video),
        );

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
                  // he rang, nobody answered
                  row(_call(id: '1', uid: me, kind: '1', state: 'missed'), mine: true),
                  // he rang and the other side refused it
                  row(_call(id: '2', uid: '203', kind: '1', state: 'declined'), mine: false),
                  // he hung up before an answer (the server still stores this as missed)
                  row(_call(id: '3', uid: me, kind: '2', state: 'cancelled'), mine: true),
                  // answered
                  row(_call(id: '4', uid: me, kind: '1', state: 'answered', seconds: '18'),
                      mine: true),
                  // somebody rang him and he did not pick up
                  row(_call(id: '5', uid: '203', kind: '1', state: 'missed'), mine: false),
                  // an answered video call that came to him
                  row(_call(id: '6', uid: '203', kind: '2', state: 'answered', seconds: '39'),
                      mine: false),
                ]),
              ),
            ),
          ),
        )),
      ),
    ));
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }

    expect(find.byKey(const Key('chat_call_row')), findsNWidgets(6));
    final labels = t
        .widgetList<Text>(find.byKey(const Key('chat_call_label')))
        .map((w) => w.data!)
        .toList();
    expect(labels[0], 'مكالمة صوتية · لم يتم الرد');
    expect(labels[1], 'مكالمة صوتية · مرفوضة');
    expect(labels[2], 'مكالمة فيديو · لم يتم الرد',
        reason: 'the server stores a caller who hung up as missed, so it reads like one');
    expect(labels[3], 'مكالمة صوتية · \u20660:18\u2069');
    expect(labels[4], 'مكالمة صوتية · فائتة');
    expect(labels[5], 'مكالمة فيديو · \u20660:39\u2069');

    // tapping a row calls back the same way the row was made
    await t.tap(find.byKey(const Key('chat_call_row')).at(5));
    await t.pump();
    expect(tapped, [true]);

    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('frame')));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/downloads/chat_call_rows.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
    await t.pump(const Duration(seconds: 1));
  });
}
