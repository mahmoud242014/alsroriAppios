import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/story_cards.dart';

/// The four states a story card can be in, and what tells them apart before it is opened.
///
/// The site marks a sponsored story twice: the amber ring and the badge on the card, so a person can
/// tell an ad from a story before tapping it, and a seen story drops to the grey ring with a grey
/// author. These tests pin that reading, and that the bar draws the badge and the frame.
void main() {
  group('the ring a card wears', () {
    test('a story not seen is blue', () {
      expect(storyRingColor(const {'id': 'user_192', 'seen': false}), kStoryRingNew);
    });

    test('a story seen is grey', () {
      expect(storyRingColor(const {'id': 'user_192', 'seen': true}), kStoryRingSeen);
    });

    test('an ad not seen is amber, and a seen ad falls back to grey', () {
      expect(storyRingColor(const {'id': 'ad_12', 'is_ad': true, 'seen': false}), kStoryRingAd);
      expect(storyRingColor(const {'id': 'ad_12', 'is_ad': true, 'seen': true}), kStoryRingSeen);
    });

    test('the ad flag is read from is_ad, is_ads, or an ad_ id', () {
      expect(isAdStoryGroup(const {'id': 'ad_12'}), isTrue);
      expect(isAdStoryGroup(const {'id': 'x', 'is_ad': true}), isTrue);
      expect(isAdStoryGroup(const {'id': 'x', 'is_ads': true}), isTrue);
      expect(isAdStoryGroup(const {'id': 'user_192'}), isFalse);
      /* the site sends a real story with no is_ad key at all, so a falsy test would be wrong */
      expect(isAdStoryGroup(const {'id': 'user_192', 'seen': false}), isFalse);
    });
  });

  testWidgets('the bar draws the sponsored badge and the amber frame on an ad', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StoryCardsRow(
          groups: const [
            {'id': 'ad_12', 'is_ad': true, 'seen': false, 'name': 'Advertiser', 'photo': 'https://example.com/a.png', 'items': []},
            {'id': 'user_192', 'seen': true, 'name': 'Someone', 'photo': 'https://example.com/b.png', 'items': []},
          ],
          userPicture: '',
          onCreate: () {},
          onOpen: (_) {},
          imageBuilder: (_) => const ColoredBox(color: Color(0xFF222222)),
        ),
      ),
    ));

    expect(find.byKey(const ValueKey('story-ad-badge-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('story-ad-badge-1')), findsNothing);

    final adRing = t.widget<Container>(find.byKey(const ValueKey('story-ring-0')));
    final adBorder = (adRing.decoration as BoxDecoration).border as Border;
    expect(adBorder.top.color, kStoryRingAd);

    final seenRing = t.widget<Container>(find.byKey(const ValueKey('story-ring-1')));
    final seenBorder = (seenRing.decoration as BoxDecoration).border as Border;
    expect(seenBorder.top.color, kStoryRingSeen);

    /* the seen author is drawn through a greyscale filter, the unseen one is not */
    expect(
      find.descendant(of: find.byKey(const ValueKey('story-ring-1')), matching: find.byType(ColorFiltered)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byKey(const ValueKey('story-ring-0')), matching: find.byType(ColorFiltered)),
      findsNothing,
    );
  });
}
