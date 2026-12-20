import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:alsrori_app/screens/feed/live_gift_sheet.dart';
import 'package:alsrori_app/utilities/gift_attempt_store.dart';
import 'package:alsrori_app/utilities/gift_pin.dart';
import 'package:alsrori_app/utilities/live_gift_send.dart';
import 'package:alsrori_app/utilities/live_api.dart';
import 'package:easy_localization/src/localization.dart' show Localization;
import 'package:easy_localization/src/translations.dart' show Translations;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/app_fonts.dart';

Map<String, dynamic> _ok(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data},
    };

/// The site's own shape, from the staged contract: a code beside a sentence that still carries the
/// `||CODE` suffix.
Map<String, dynamic> _asked(String code,
        {int attempts = 3, String said = ''}) =>
    {
      'statusCode': 400,
      'body': {
        'status': 'error',
        'code': code,
        'message': '$said||$code',
        'data': {'attempts_left': attempts},
      },
    };

Map<String, dynamic> _refused(String said) => {
      'statusCode': 400,
      'body': {'status': 'error', 'message': said},
    };

const _gift = LiveGift(
    id: '2', name: 'Crown', image: '', price: 12, priceFormatted: '12 ج.م');

void _loadArabic() {
  Localization.load(const Locale('ar', 'SA'),
      translations: Translations(
          jsonDecode(File('assets/translations/ar-SA.json').readAsStringSync())
              as Map<String, dynamic>));
}

void main() {
  group('reading the site answer', () {
    test('a PIN refusal is a question, not a refusal', () {
      final c = giftPinChallengeOf(
          _asked('GIFT_PIN_REQUIRED', attempts: 2, said: 'ادخل رمز المحفظة '));
      expect(c, isNotNull);
      expect(c!.kind, GiftPinKind.required);
      expect(c.attemptsLeft, 2);
      expect(c.message, 'ادخل رمز المحفظة',
          reason: 'the ||CODE suffix is not for the person');
    });

    test('a wrong PIN is its own kind, and no PIN is not a retry sheet', () {
      expect(giftPinChallengeOf(_asked('GIFT_PIN_INVALID'))!.kind,
          GiftPinKind.invalid);
      expect(giftPinChallengeOf(_asked('NO_PIN'))!.kind, GiftPinKind.noPin);
    });

    test('a plain refusal and a success are never a PIN prompt', () {
      expect(giftPinChallengeOf(_refused('الرصيد لا يكفي')), isNull);
      expect(giftPinChallengeOf(_ok({'balance': 10})), isNull);
      expect(giftPinChallengeOf(const {'statusCode': 500}), isNull);
      expect(giftPinChallengeOf(const {'statusCode': 200, 'body': 'not json'}),
          isNull);
    });

    test('the flag alone is enough when the site does not use a code', () {
      final c = giftPinChallengeOf({
        'statusCode': 400,
        'body': {'status': 'error', 'wallet_pin_required': true},
      });
      expect(c, isNotNull);
      expect(c!.kind, GiftPinKind.required);
    });
  });

  testWidgets(
      'the first gift asks once, the retry carries the PIN, the next gift does not',
      (t) async {
    await loadAppFonts();
    SharedPreferences.setMockInitialValues({});
    _loadArabic();
    final requests = <Map<String, dynamic>>[];
    var granted = false;
    Future<Map<String, dynamic>> transport(
        String path, Map<String, dynamic> body) async {
      requests.add(Map<String, dynamic>.from(body));
      if (!granted) {
        if (body['wallet_pin'] == '12345678') {
          granted = true;
          return _ok(
              {'balance_formatted': '58.00', 'charged_formatted': '-12.00'});
        }
        return _asked('GIFT_PIN_REQUIRED',
            said: 'ادخل رمز المحفظة لأول هدية في البث ');
      }
      return _ok({'balance_formatted': '46.00'});
    }

    final sent = <String>[];
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final capture = GlobalKey();
    await t.pumpWidget(RepaintBoundary(
      key: capture,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(),
        builder: (_, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        home: Scaffold(
          body: LiveGiftSheet(
            postId: '42',
            attemptStore: MemoryGiftAttemptStore(),
            accountMarker: () async => 'acct',
            gifts: const [_gift],
            balanceText: '70.00',
            balanceRaw: 70,
            onSent: (g) => sent.add(g.id),
            walletRefresh: () async => (raw: 58.0, text: '58.00'),
            senderFor: (gift, eventId, pin) => LiveGiftSender(
              postId: '42',
              giftId: gift.id,
              eventId: eventId,
              walletPin: pin,
              transport: transport,
              wallet: () async => (raw: 58.0, text: '58.00'),
            ),
          ),
        ),
      ),
    ));
    await t.pump();
    for (var i = 0;
        i < 20 && find.byKey(const ValueKey('live_gift_2')).evaluate().isEmpty;
        i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const ValueKey('live_gift_2')), findsOneWidget);

    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    await t.tap(find.byKey(const ValueKey('live_gift_2')));

    await t.pump();

    await t.tap(find.byKey(const ValueKey('live_gift_send')));
    await settle();
    expect(requests, hasLength(1));
    expect(requests.single.containsKey('wallet_pin'), isFalse,
        reason: 'the app sends bare first and lets the site ask');
    expect(find.byKey(const ValueKey('gift_pin_field')), findsOneWidget);
    expect(find.textContaining('||'), findsNothing,
        reason: 'the machine code never reaches the person');

    final path = Platform.environment['GIFT_PIN_RENDER'];
    if (path != null && path.isNotEmpty) {
      final boundary =
          t.renderObject<RenderRepaintBoundary>(find.byKey(capture));
      await t.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          File(path).writeAsBytesSync(
              png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes));
        } finally {
          image.dispose();
        }
      });
    }

    await t.enterText(find.byKey(const ValueKey('gift_pin_field')), '12345678');
    await t.tap(find.byKey(const ValueKey('gift_pin_submit')));
    await settle();
    expect(requests, hasLength(2));
    expect(requests.last['wallet_pin'], '12345678');
    expect(requests.last['event_id'], requests.first['event_id'],
        reason:
            'the retry is the same attempt, so the room cannot charge it twice');
    expect(sent, ['2']);

    await t.tap(find.byKey(const ValueKey('live_gift_2')));

    await t.pump();

    await t.tap(find.byKey(const ValueKey('live_gift_send')));
    await settle();
    expect(find.byKey(const ValueKey('gift_pin_field')), findsNothing);
    expect(requests, hasLength(3));
    expect(requests.last.containsKey('wallet_pin'), isFalse);
    expect(requests.last['event_id'], requests.first['event_id'],
        reason:
            'the same gift pressed again is the same attempt, so a replay cannot charge twice');
    expect(sent, ['2', '2']);

    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys()) {
      expect('${prefs.get(key)}'.contains('12345678'), isFalse,
          reason: 'PIN stored under $key');
    }
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  });

  testWidgets(
      'a wrong PIN keeps the site words, and cancelling sends nothing more',
      (t) async {
    await loadAppFonts();
    _loadArabic();
    var calls = 0;
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      builder: (_, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: Scaffold(
        body: LiveGiftSheet(
          postId: '42',
          attemptStore: MemoryGiftAttemptStore(),
          accountMarker: () async => 'acct',
          gifts: const [_gift],
          balanceText: '70.00',
          balanceRaw: 70,
          senderFor: (gift, eventId, pin) => LiveGiftSender(
            postId: '42',
            giftId: gift.id,
            eventId: eventId,
            walletPin: pin,
            transport: (p, b) async {
              calls++;
              return calls == 1
                  ? _asked('GIFT_PIN_REQUIRED', said: 'ادخل رمز المحفظة ')
                  : _asked('GIFT_PIN_INVALID',
                      attempts: 2, said: 'رمز المحفظة غير صحيح ');
            },
            wallet: () async => (raw: 70.0, text: '70.00'),
          ),
        ),
      ),
    ));
    await t.pump();
    for (var i = 0;
        i < 20 && find.byKey(const ValueKey('live_gift_2')).evaluate().isEmpty;
        i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.tap(find.byKey(const ValueKey('live_gift_2')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('live_gift_send')));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.enterText(find.byKey(const ValueKey('gift_pin_field')), '99999999');
    await t.tap(find.byKey(const ValueKey('gift_pin_submit')));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(calls, 2);
    expect(find.text('رمز المحفظة غير صحيح'), findsOneWidget);
    expect(find.byKey(const ValueKey('gift_pin_attempts')), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('gift_pin_cancel')));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(calls, 2, reason: 'cancelling the PIN sends nothing');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  });

  testWidgets(
      'an account with no PIN is sent to wallet settings, not to a retry sheet',
      (t) async {
    await loadAppFonts();
    _loadArabic();
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      builder: (_, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: Scaffold(
        body: LiveGiftSheet(
          postId: '42',
          attemptStore: MemoryGiftAttemptStore(),
          accountMarker: () async => 'acct',
          gifts: const [_gift],
          balanceText: '70.00',
          balanceRaw: 70,
          senderFor: (gift, eventId, pin) => LiveGiftSender(
            postId: '42',
            giftId: gift.id,
            eventId: eventId,
            walletPin: pin,
            transport: (p, b) async =>
                _asked('NO_PIN', said: 'محتاج تحدد رمز للمحفظة الأول '),
            wallet: () async => (raw: 70.0, text: '70.00'),
          ),
        ),
      ),
    ));
    await t.pump();
    for (var i = 0;
        i < 20 && find.byKey(const ValueKey('live_gift_2')).evaluate().isEmpty;
        i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.tap(find.byKey(const ValueKey('live_gift_2')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('live_gift_send')));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.byKey(const ValueKey('gift_pin_field')), findsNothing);
    expect(find.text('محتاج تحدد رمز للمحفظة الأول'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  });
}
