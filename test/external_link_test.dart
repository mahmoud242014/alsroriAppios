import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/external_link.dart';

void main() {
  test('only somebody else\'s plain web address leaves the app', () {
    expect(isExternalWebLink('https://example.com/about'), isTrue);
    expect(isExternalWebLink('http://blog.example.org'), isTrue);
    /* the site's own pages are the app's job, never the browser's */
    expect(isExternalWebLink('https://alsrori.com/mahmoudali'), isFalse);
    expect(isExternalWebLink('https://www.alsrori.com/packages'), isFalse);
    expect(isExternalWebLink('mailto:someone@example.com'), isFalse);
    expect(isExternalWebLink('tel:+201234567890'), isFalse);
    expect(isExternalWebLink('javascript:alert(1)'), isFalse);
    expect(isExternalWebLink(''), isFalse);
    expect(isExternalWebLink('not a url'), isFalse);
  });

  testWidgets('the person is told where it goes, and cancelling keeps them in the app', (t) async {
    final opened = <Uri>[];
    externalLauncher = (uri) async {
      opened.add(uri);
      return true;
    };
    var result = true;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await openExternalLink(context, 'https://example.com/about'),
            child: const Text('go'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('external-link-dialog')), findsOneWidget);
    expect(find.textContaining('example.com'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('external-link-cancel')));
    await t.pumpAndSettle();
    expect(result, isFalse);
    expect(opened, isEmpty);
    expect(find.byType(Scaffold), findsOneWidget, reason: 'the app is still there');

    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('external-link-open')));
    await t.pumpAndSettle();
    expect(result, isTrue);
    expect(opened.single.toString(), 'https://example.com/about');
  });

  testWidgets('a link the app will not hand over never shows the dialog', (t) async {
    var result = true;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await openExternalLink(context, 'https://alsrori.com/packages'),
            child: const Text('go'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(result, isFalse);
    expect(find.byKey(const ValueKey('external-link-dialog')), findsNothing);
  });
}
