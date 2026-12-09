import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/conversation/chat_reaction_state.dart';
import 'package:alsrori_app/widgets/chat_reaction_face.dart';

void main() {
  group('the types offered on a chat message', () {
    test('the site map decides, in the standard order', () {
      final enabled = {
        'angry': {'image_url': 'a.png'},
        'like': {'image_url': 'l.png'},
        'love': {'image_url': 'v.png'},
      };
      expect(chatReactionTypes(enabled), ['like', 'love', 'angry']);
    });

    test('a type the app does not know is kept, after the standard ones', () {
      final enabled = {
        'love': {'image_url': 'v.png'},
        'care': {'image_url': 'c.png'},
      };
      expect(chatReactionTypes(enabled), ['love', 'care']);
    });

    test('no map at all offers the whole standard set, never an empty picker', () {
      expect(chatReactionTypes(null), kChatReactionTypes);
      expect(chatReactionTypes(const {}), kChatReactionTypes);
    });
  });

  group('counts', () {
    test('read from the map, then from the column, and zero when neither is there', () {
      final message = {
        'reactions': {'like': '2'},
        'reaction_love_count': '1',
      };
      expect(chatReactionCount(message, 'like'), 2);
      expect(chatReactionCount(message, 'love'), 1);
      expect(chatReactionCount(message, 'wow'), 0);
    });

    test('a null or unparsable column is zero, never a throw', () {
      final message = {'reaction_haha_count': null, 'reaction_sad_count': 'x'};
      expect(chatReactionCount(message, 'haha'), 0);
      expect(chatReactionCount(message, 'sad'), 0);
    });
  });

  group('a confirmed reaction', () {
    Map<String, dynamic> message() => {
          'message_id': '9',
          'reactions_total_count': 3,
          'reactions': {'like': '3'},
          'reaction_like_count': '3',
          'i_react': false,
          'i_reaction': null,
        };

    test('a new type counts once and becomes mine', () {
      final after = applyChatReaction(message(), 'love');
      expect(after['reactions_total_count'], 4);
      expect(chatReactionCount(after, 'love'), 1);
      expect(after['i_reaction'], 'love');
      expect(after['i_react'], true);
    });

    test('a type the payload never counted still works', () {
      final after = applyChatReaction(message(), 'yay');
      expect(chatReactionCount(after, 'yay'), 1);
      expect(after['reaction_yay_count'], '1');
      expect(after['i_reaction'], 'yay');
    });

    test('changing my reaction moves the count and keeps the total', () {
      final mine = applyChatReaction(message(), 'love');
      final changed = applyChatReaction(mine, 'haha');
      expect(changed['reactions_total_count'], 4);
      expect(chatReactionCount(changed, 'love'), 0);
      expect(chatReactionCount(changed, 'haha'), 1);
      expect(changed['i_reaction'], 'haha');
    });

    test('tapping my own reaction again removes it and takes the total down', () {
      final mine = applyChatReaction(message(), 'love');
      final removed = applyChatReaction(mine, 'love');
      expect(removed['reactions_total_count'], 3);
      expect(chatReactionCount(removed, 'love'), 0);
      expect(removed['i_reaction'], null);
      expect(removed['i_react'], false);
    });

    test('a total that is already zero never goes negative', () {
      final empty = {
        'reactions_total_count': 0,
        'reactions': const {},
        'i_react': true,
        'i_reaction': 'like',
      };
      final removed = applyChatReaction(empty, 'like');
      expect(removed['reactions_total_count'], 0);
      expect(removed['i_react'], false);
    });
  });

  testWidgets('a face with no site image still draws the app icon', (t) async {
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: Center(child: Icon(Icons.favorite)))));
    final face = chatReactionFace(null, 'love', 20);
    expect(face, isA<Icon>());
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: Center(child: face))));
    expect(find.byIcon(Icons.favorite), findsWidgets);
  });
}
