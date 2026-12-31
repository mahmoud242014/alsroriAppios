import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/identity_provider.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/utilities/managed_pages.dart';
import 'package:alsrori_app/utilities/speaking_identity.dart';

/// The identity switch is a switch of the whole app, not of one sheet: the greeting, the composer's
/// face and the bar's face all read the same value, so none of them can be left speaking as the
/// person while the others speak as the page.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [userProvider.overrideWith(_Me.new)]);
    addTearDown(c.dispose);
    return c;
  }

  const page = ManagedPage(id: '1', name: 'Alsrori', picture: 'https://example.com/page.png');

  test('the person when no page is active', () {
    final c = container();
    final who = c.read(speakingIdentityProvider);
    expect(who.isPage, isFalse);
    expect(who.name, 'محمود علي');
    expect(who.username, 'mahmoud');
    expect(who.picture, 'https://example.com/me.jpg');
    expect(who.pageId, isEmpty);
  });

  test('the page once it is the active identity', () async {
    final c = container();
    await c.read(activeIdentityProvider.notifier).use(page);
    final who = c.read(speakingIdentityProvider);
    expect(who.isPage, isTrue);
    expect(who.name, 'Alsrori');
    expect(who.picture, 'https://example.com/page.png');
    expect(who.pageId, '1');
    /* a page has no @handle of its own on this app */
    expect(who.username, isEmpty);
  });

  test('back to the person clears the page', () async {
    final c = container();
    await c.read(activeIdentityProvider.notifier).use(page);
    await c.read(activeIdentityProvider.notifier).use(null);
    final who = c.read(speakingIdentityProvider);
    expect(who.isPage, isFalse);
    expect(who.name, 'محمود علي');
    expect(who.picture, 'https://example.com/me.jpg');
  });
}

class _Me extends UserNotifier {
  @override
  Map<String, dynamic> build() => {
        'user_id': 7,
        'user_fullname': 'محمود علي',
        'user_name': 'mahmoud',
        'user_picture': 'https://example.com/me.jpg',
      };
}
