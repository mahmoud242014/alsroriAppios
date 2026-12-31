import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/providers/identity_provider.dart';
import 'package:alsrori_app/utilities/managed_pages.dart';

/// The identity the app speaks as, stored where a restart cannot lose it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  const page = ManagedPage(id: '41', name: 'Alsrori', picture: 'https://example.com/p.jpg');

  test('the app starts as the person and a page choice survives a restart', () async {
    final first = ProviderContainer();
    addTearDown(first.dispose);
    expect(first.read(activeIdentityProvider), isNull, reason: 'no stored identity is the person');

    await first.read(activeIdentityProvider.notifier).use(page);
    expect(first.read(activeIdentityProvider)?.id, '41');

    /* a new container is what a restart looks like: the value comes back from storage */
    final second = ProviderContainer();
    addTearDown(second.dispose);
    second.read(activeIdentityProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(second.read(activeIdentityProvider)?.name, 'Alsrori');
    expect(second.read(activeIdentityProvider)?.picture, 'https://example.com/p.jpg');
  });

  test('back to the person clears the stored page, so nothing restores it', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(activeIdentityProvider.notifier).use(page);
    await c.read(activeIdentityProvider.notifier).clear();
    expect(c.read(activeIdentityProvider), isNull);

    final again = ProviderContainer();
    addTearDown(again.dispose);
    again.read(activeIdentityProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(again.read(activeIdentityProvider), isNull, reason: 'the switch back is not undone by a restart');
  });

  test('an unreadable stored value is the person, never half a page', () async {
    SharedPreferences.setMockInitialValues({IdentityNotifier.storageKey: 'not json'});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(activeIdentityProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(c.read(activeIdentityProvider), isNull);
  });
}
