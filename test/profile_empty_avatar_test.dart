import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:alsrori_app/providers/feed_provider.dart';
import 'package:alsrori_app/screens/feed/profile_screen.dart';
import 'support/highlights_stub.dart';

void main() {
  setUp(() => stubHighlights());
  for (final pic in ['', null]) {
    testWidgets('profile with ${pic == null ? 'missing' : 'empty'} avatar and cover renders without error', (t) async {
      await t.pumpWidget(ProviderScope(
        overrides: [
          profileProvider.overrideWith((ref, u) async => {
                'profile': {'user_id': 9, 'user_name': 'x', 'user_fullname': 'X Y', 'user_picture': pic, 'user_cover': null, 'friends_count': 0, 'friendship': 'add', 'following': 'follow'},
                'posts': [],
                'has_more': false,
              })
        ],
        child: const MaterialApp(home: ProfileScreen(username: 'x')),
      ));
      await t.pumpAndSettle();
      expect(find.text('X Y'), findsOneWidget);
      expect(find.byKey(const ValueKey('profile-tabs')), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
