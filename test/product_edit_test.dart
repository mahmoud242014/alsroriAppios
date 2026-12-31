import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/feed/product_write_screen.dart';
import 'package:alsrori_app/widgets/post_card.dart';

/// Editing a product: the form opens on the product's own values and saves through
/// feed/product/edit with the post id. The site refuses photos and the digital-product fields from
/// the app, so the body carries the text fields only.
const _product = {
  'product_id': 568,
  'name': 'لابتوب ديل',
  'price': '30',
  'quantity': '4',
  'category': 2,
  'status': 'new',
  'location': 'القاهرة',
  'text': 'لابتوب بحالة ممتازة',
};

const _cats = [
  {'id': 1, 'name': 'إلكترونيات'},
  {'id': 2, 'name': 'كمبيوتر'},
];

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('the edit form is prefilled and saves to feed/product/edit with the id', (t) async {
    await t.binding.setSurfaceSize(const Size(400, 1800));
    final bodies = <String>[];
    final paths = <String>[];
    final client = MockClient((r) async {
      paths.add(r.url.path);
      bodies.add(r.body);
      return http.Response(jsonEncode({'status': 'success', 'message': 'Product updated'}), 200);
    });

    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(
        home: ProductWriteScreen(categories: _cats, existing: _product, postId: '568'),
      ));
      await t.pumpAndSettle();

      expect(t.widget<TextField>(find.byKey(const ValueKey('pw-name'))).controller!.text, 'لابتوب ديل');
      expect(t.widget<TextField>(find.byKey(const ValueKey('pw-price'))).controller!.text, '30');
      expect(t.widget<TextField>(find.byKey(const ValueKey('pw-quantity'))).controller!.text, '4');
      expect(t.widget<TextField>(find.byKey(const ValueKey('pw-location'))).controller!.text, 'القاهرة');
      expect(t.widget<TextField>(find.byKey(const ValueKey('pw-message'))).controller!.text, 'لابتوب بحالة ممتازة');

      /* the photos cannot be changed from the app, and the form says so instead of offering it */
      expect(find.byKey(const ValueKey('pw-photo')), findsNothing);
      /* nothing on the edit form points at the website */
      expect(find.byKey(const ValueKey('pw-photos-note')), findsNothing);

      await t.ensureVisible(find.byKey(const ValueKey('pw-submit')));
      await t.tap(find.byKey(const ValueKey('pw-submit')));
      await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    }, () => client);

    expect(paths.last, endsWith('feed/product/edit'));
    final body = bodies.last;
    expect(body, contains('"id":"568"'));
    expect(body, contains('"name":"لابتوب ديل"'));
    expect(body, contains('"price":"30"'));
    expect(body, contains('"quantity":"4"'));
    expect(body, contains('"category":"2"'));
    expect(body, contains('"status":"new"'));
    expect(body, contains('"location":"القاهرة"'));
    expect(body, contains('"message":"لابتوب بحالة ممتازة"'));
    expect(body.contains('photos'), isFalse, reason: 'the site refuses photos from the app');
    expect(body.contains('is_digital'), isFalse);
    expect(body.contains('product_url'), isFalse);
    expect(body.contains('product_file'), isFalse);
  });

  testWidgets('a refusal is shown in the site\'s own words and the form stays open', (t) async {
    await t.binding.setSurfaceSize(const Size(400, 1800));
    final client = MockClient((r) async => http.Response(
        jsonEncode({'status': 'error', 'message': 'Product not found'}), 404));

    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(
        home: ProductWriteScreen(categories: _cats, existing: _product, postId: '568'),
      ));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const ValueKey('pw-submit')));
      await t.tap(find.byKey(const ValueKey('pw-submit')));
      await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
      expect(find.text('Product not found'), findsOneWidget);
      expect(find.byKey(const ValueKey('pw-submit')), findsOneWidget);
    }, () => client);
  });

  testWidgets('a product post offers Edit product in the menu, and it opens on the product', (t) async {
    t.view.physicalSize = const Size(640, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    var asked = 0;
    PostCard.productCategoriesReader = () async {
      asked++;
      return const [
        {'id': 1, 'name': 'إلكترونيات'},
        {'id': 2, 'name': 'كمبيوتر'},
      ];
    };
    addTearDown(() => PostCard.productCategoriesReader = () async => const []);

    final post = <String, dynamic>{
      'post_id': '77',
      'post_type': 'product',
      'privacy': 'public',
      'text_plain': 'لابتوب',
      'post_author_name': 'محمود',
      'manage_post': '1',
      'product': Map<String, dynamic>.from(_product),
    };
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(home: Scaffold(body: ListView(children: [PostCard(post: post)])))));
    await t.pump();

    await t.tap(find.byKey(const Key('post_menu')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('post_edit_product')), findsOneWidget);
    await t.tap(find.byKey(const Key('post_edit_product')));
    await t.pumpAndSettle();

    expect(asked, 1);
    expect(find.byKey(const ValueKey('pw-name')), findsOneWidget);
    expect(t.widget<TextField>(find.byKey(const ValueKey('pw-name'))).controller!.text, 'لابتوب ديل');
  });

  testWidgets('a post that sells nothing has no Edit product entry', (t) async {
    t.view.physicalSize = const Size(640, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final post = <String, dynamic>{
      'post_id': '78',
      'post_type': 'text',
      'privacy': 'public',
      'text_plain': 'مرحبا',
      'post_author_name': 'محمود',
      'manage_post': '1',
    };
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(home: Scaffold(body: ListView(children: [PostCard(post: post)])))));
    await t.pump();
    await t.tap(find.byKey(const Key('post_menu')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('post_edit_product')), findsNothing);
  });
}
