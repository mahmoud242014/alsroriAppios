import 'package:alsrori_app/utilities/converting_posts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A converting post answers 404 exactly like a deleted one, so the app has to remember the ids it
/// published itself. These tests pin that memory: what it keeps, what it drops, and that it
/// survives a restart.
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ConvertingPosts.clear();
  });

  test('a published id is remembered and a missing one changes nothing', () async {
    await ConvertingPosts.add('59');
    await ConvertingPosts.add('59');
    await ConvertingPosts.add(null);
    await ConvertingPosts.add('');
    expect(ConvertingPosts.ids, {'59'});
    expect(ConvertingPosts.contains('59'), isTrue);
    expect(ConvertingPosts.contains('60'), isFalse);
    expect(ConvertingPosts.contains(null), isFalse);
  });

  test('a ready or named post leaves the set', () async {
    await ConvertingPosts.add('59');
    await ConvertingPosts.add('60');
    await ConvertingPosts.remove('59');
    await ConvertingPosts.remove('nope');
    expect(ConvertingPosts.ids, {'60'});
  });

  test('the set survives a restart', () async {
    await ConvertingPosts.add('59');
    await ConvertingPosts.add('60');
    /* a fresh launch reads what the last one saved */
    SharedPreferences.setMockInitialValues(
        {'converting_post_ids': ['59', '60']});
    await ConvertingPosts.clear();
    await ConvertingPosts.load();
    expect(ConvertingPosts.ids, isEmpty);
    await ConvertingPosts.add('59');
    SharedPreferences.setMockInitialValues(
        {'converting_post_ids': ['59']});
    await ConvertingPosts.load();
    expect(ConvertingPosts.contains('59'), isTrue);
  });
}
