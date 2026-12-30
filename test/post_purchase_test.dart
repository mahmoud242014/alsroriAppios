import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/utilities/purchases_api.dart';
import 'package:alsrori_app/widgets/post_card.dart';

/// A post whose content is behind a payment, and the wallet purchase that opens it. The site hands
/// the content back in the purchase answer, so the card must show it without refetching the post.
void main() {
  setUp(() {
    purchasesLive = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  tearDown(() => purchasesLive = false);

  Map<String, dynamic> paidPost() => {
        'post_id': '560',
        'post_type': 'text',
        'privacy': 'public',
        'time': DateTime.now().toUtc().subtract(const Duration(hours: 1)).toString().split('.').first,
        'text_plain': 'النص المخفي',
        'is_paid_locked': true,
        'price': '25.00',
        'post_author_id': '12',
        'post_author_name': 'Baleegh Alsrori',
        'post_author_picture': 'https://example.com/avatar.jpg',
        'reactions_total_count': 0,
        'comments': '0',
        'shares': '0',
        'photos': const [],
      };

  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(1080, 2220);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(ProviderScope(
        child: MaterialApp(home: Scaffold(body: ListView(children: [PostCard(post: paidPost())]))),
      ));
      await t.pump(const Duration(milliseconds: 50));
    });
  }

  testWidgets('with buying switched off the unlock button is there, disabled, and says why', (t) async {
    purchasesLive = false;
    var asked = false;
    postPurchaseRequest = (body) async {
      asked = true;
      return {'statusCode': 200, 'body': {}};
    };
    await pump(t);

    expect(find.byKey(const Key('post_paid_locked')), findsOneWidget);
    final soon = find.byKey(const Key('post_unlock_soon'));
    expect(soon, findsOneWidget, reason: 'the button stays on screen so the post does not read as empty');
    expect(t.widget<FilledButton>(soon).onPressed, isNull, reason: 'a live button that does nothing is worse');
    expect(find.byKey(const ValueKey('purchase_soon_note')), findsOneWidget);
    expect(find.text('Buying from the app is coming soon.'), findsOneWidget);
    expect(find.byKey(const Key('post_unlock')), findsNothing);

    await t.tap(soon, warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 50));
    expect(asked, isFalse, reason: 'a disabled button never reaches the money route');
  });

  testWidgets('a locked post takes the PIN and shows the content the site hands back', (t) async {
    final bodies = <Map<String, dynamic>>[];
    postPurchaseRequest = (body) async {
      bodies.add(body);
      return {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'message': 'Post unlocked',
          'data': {
            'post_id': '560',
            'is_paid_locked': false,
            'already_purchased': false,
            'paid_text': 'المحتوى المدفوع',
            'paid_image': '',
            'price': '25.00',
            'wallet_balance': '75.00',
          }
        }
      };
    };

    await pump(t);
    expect(find.byKey(const Key('post_paid_locked')), findsOneWidget);
    expect(find.text('النص المخفي'), findsNothing, reason: 'a locked post does not draw its text');

    await t.tap(find.byKey(const Key('post_unlock')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('gift_pin_field')), '12345678');
    await t.tap(find.byKey(const ValueKey('gift_pin_submit')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('purchase_confirm')), findsOneWidget);
    expect(find.textContaining('25.00'), findsWidgets);
    await t.tap(find.byKey(const ValueKey('purchase_confirm_yes')));
    await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 5));

    expect(bodies.length, 1);
    expect(bodies.single['post_id'], '560');
    expect(bodies.single['wallet_pin'], '12345678');
    expect('${bodies.single['event_id']}', matches(RegExp(r'^[A-Za-z0-9_-]{8,64}$')));

    expect(find.byKey(const Key('post_paid_locked')), findsNothing);
    expect(find.text('المحتوى المدفوع'), findsOneWidget, reason: 'the answer carries the content');
  });

  testWidgets('while the route is not live a locked post offers no button', (t) async {
    purchasesLive = false;
    await pump(t);
    expect(find.byKey(const Key('post_paid_locked')), findsOneWidget);
    expect(find.byKey(const Key('post_unlock')), findsNothing);
    expect(find.text('النص المخفي'), findsNothing);
  });
}
