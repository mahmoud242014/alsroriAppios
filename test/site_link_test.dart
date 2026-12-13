import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/site_link_unavailable_screen.dart';
import 'package:alsrori_app/utilities/external_link.dart';
import 'package:alsrori_app/utilities/notification_target.dart';
import 'package:alsrori_app/utilities/site_link.dart';

/// A link to the site's own pages never leaves the app and never opens a web view. It lands on the
/// screen the app has for it, and when there is no such screen it says so with the address.
void main() {
  test('the site\'s own addresses are recognised, and nobody else\'s', () {
    expect(isSiteLink('https://alsrori.com/posts/12'), isTrue);
    expect(isSiteLink('https://www.alsrori.com'), isTrue);
    expect(isSiteLink('http://alsrori.com'), isTrue);
    expect(isSiteLink('https://example.com/posts/12'), isFalse);
    expect(isSiteLink('https://alsrori.com.evil.test/posts/12'), isFalse);
    expect(isSiteLink('https://evil.test/alsrori.com'), isFalse);
    expect(isSiteLink('mailto:someone@alsrori.com'), isFalse);
    expect(isSiteLink(''), isFalse);
    expect(isSiteLink('not a link'), isFalse);
  });

  test('the shapes the app has screens for resolve to those screens', () {
    expect(resolveSiteLink('https://alsrori.com/posts/12')!.kind, NotifTarget.post);
    expect(resolveSiteLink('https://alsrori.com/posts/12')!.id, '12');
    expect(resolveSiteLink('https://alsrori.com/photos/34')!.kind, NotifTarget.photo);
    expect(resolveSiteLink('https://alsrori.com/photos/34')!.id, '34');
    expect(resolveSiteLink('https://alsrori.com/forums/thread/7')!.kind, NotifTarget.forumThread);
    expect(resolveSiteLink('https://alsrori.com/forums/thread/7')!.id, '7');
    expect(resolveSiteLink('https://alsrori.com/messages/42')!.kind, NotifTarget.conversation);
    expect(resolveSiteLink('https://alsrori.com/messages/42')!.id, '42');
    expect(resolveSiteLink('https://alsrori.com/events/9')!.kind, NotifTarget.space);
    expect(resolveSiteLink('https://alsrori.com/events/9')!.spaceType, 'event');
    expect(resolveSiteLink('https://alsrori.com/events/9')!.id, '9');
  });

  test('a page and a group link keep their name until the site answers with an id', () {
    final page = resolveSiteLink('https://alsrori.com/pages/alsrori')!;
    expect(page.kind, NotifTarget.spaceByName);
    expect(page.spaceType, 'page');
    expect(page.id, 'alsrori');
    final group = resolveSiteLink('https://alsrori.com/groups/team')!;
    expect(group.kind, NotifTarget.spaceByName);
    expect(group.spaceType, 'group');
    expect(group.id, 'team');
  });

  test('a bare path is a profile, the way the site writes one', () {
    final t = resolveSiteLink('https://alsrori.com/mahmoudali')!;
    expect(t.kind, NotifTarget.profile);
    expect(t.id, 'mahmoudali');
  });

  test('a path the app has no screen for says so instead of guessing', () {
    expect(resolveSiteLink('https://alsrori.com/somewhere/new')!.kind, NotifTarget.unsupported);
    expect(resolveSiteLink('https://alsrori.com/settings/market')!.kind, NotifTarget.unsupported);
    /* the path is kept, so the card can show it */
    expect(resolveSiteLink('https://alsrori.com/somewhere/new')!.id, 'somewhere/new');
  });

  test('somebody else\'s link is not a site link at all', () {
    expect(resolveSiteLink('https://example.com/posts/12'), isNull);
    expect(resolveSiteLink('https://alsrori.com.evil.test/posts/12'), isNull);
  });

  testWidgets('an address the app cannot open shows the address, not a page of the site', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => openAnyLink(context, 'https://alsrori.com/somewhere/new'),
            child: const Text('go'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.byType(SiteLinkUnavailableScreen), findsOneWidget);
    expect(find.text('https://alsrori.com/somewhere/new'), findsOneWidget,
        reason: 'the address is on screen, so the missing screen stays visible');
  });

  testWidgets('somebody else\'s link asks before it leaves the app', (t) async {
    final opened = <Uri>[];
    externalLauncher = (uri) async {
      opened.add(uri);
      return true;
    };
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => openAnyLink(context, 'https://example.com/about'),
            child: const Text('go'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('external-link-dialog')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('external-link-cancel')));
    await t.pumpAndSettle();
    expect(opened, isEmpty);
  });
}
