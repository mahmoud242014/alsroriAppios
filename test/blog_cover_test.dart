import 'package:alsrori_app/screens/feed/blog_write_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('blog: cover path goes with the body only when picked; site 400 shown', (t) async {
    await t.binding.setSurfaceSize(const Size(400, 1400));
    final sent = <Map<String, dynamic>>[];
    var cover = 'files/2026/12/c.jpg';
    blogCoverPicker = (ctx) async => cover;
    var reject = true;
    blogPublishApi = (b) async {
      sent.add(Map<String, dynamic>.from(b));
      return reject ? {'statusCode': 403, 'body': {'message': 'Blogs are paid'}} : {'statusCode': 200, 'body': {'data': {'post_id': 3}}};
    };
    await t.pumpWidget(const MaterialApp(home: BlogWriteScreen(categories: [{'id': 4, 'name': 'News'}])));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('bw-title')), 'My title');
    await t.enterText(find.byKey(const ValueKey('bw-text')), 'Body text');
    await t.tap(find.byKey(const ValueKey('bw-cat')));
    await t.pumpAndSettle();
    await t.tap(find.text('News').last);
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const ValueKey('bw-submit')));
    await t.tap(find.byKey(const ValueKey('bw-submit')));
    await t.pumpAndSettle();
    expect(sent.length, 1);
    expect(sent[0].containsKey('cover'), isFalse);
    expect(find.text('Blogs are paid'), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('bw-cover')));
    await t.tap(find.byKey(const ValueKey('bw-cover')));
    await t.pumpAndSettle();
    reject = false;
    await t.ensureVisible(find.byKey(const ValueKey('bw-submit')));
    await t.tap(find.byKey(const ValueKey('bw-submit')));
    await t.pumpAndSettle();
    expect(sent.length, 2);
    expect(sent[1]['cover'], 'files/2026/12/c.jpg');
    expect(sent[1]['category'], '4');
  });
}
