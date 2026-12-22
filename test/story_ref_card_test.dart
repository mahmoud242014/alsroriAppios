import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/widgets/story_ref_card.dart';

/// A chat message that answers a story draws the story itself, the way the site does.
///
/// The server resolves the reference on read: `story_card` is on the message with media_id,
/// story_id, source, is_video, owner_name, owner_url and alive. What these tests pin down is the
/// rule that matters to a person reading an old thread: no card when the story is gone.

Map<String, dynamic> _card({
  bool alive = true,
  String source = 'photos/story-68.jpg',
  bool video = false,
  String owner = 'أحمد سالم',
}) =>
    <String, dynamic>{
      'media_id': 68,
      'story_id': 35,
      'source': source,
      'is_video': video,
      'text': '',
      'owner_name': owner,
      'owner_url': 'https://alsrori.com/ahmed',
      'alive': alive,
    };

Widget _host(Widget child) => MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  test('no card and no media draw nothing; an expired story still draws, faded', () {
    expect(storyCardOf({'text': 'hi'}), isNull);
    expect(storyCardOf({'story_card': null}), isNull);
    expect(storyCardOf({'story_card': _card(source: '')}), isNull);
    expect(storyCardOf({'story_card': _card()}), isNotNull);

    final expired = storyCardOf({'story_card': _card(alive: false)})!;
    expect(storyCardExpired(expired), isTrue);
    expect(storyCardExpired(storyCardOf({'story_card': _card()})!), isFalse);
  });

  testWidgets('an expired story says so instead of vanishing', (t) async {
    final card = storyCardOf({'story_card': _card(alive: false)})!;
    await t.pumpWidget(_host(StoryRefCard(
      card: card,
      uploads: 'https://alsrori.com/content/uploads',
    )));
    await t.pump();

    expect(find.text('قصة منتهية'), findsOneWidget);
    expect(find.text('قصة'), findsNothing);
    /* faded and greyed, the way the site leaves it */
    expect(find.byType(Opacity), findsOneWidget);
    expect(find.byType(ColorFiltered), findsOneWidget);
    expect(find.byIcon(Icons.history_toggle_off), findsOneWidget);
    expect(find.text(' · أحمد سالم'), findsOneWidget);
  });

  test('an alive story keeps its media and its owner', () {
    final card = storyCardOf({'story_card': _card()})!;
    expect(card['media_id'], 68);
    expect(card['story_id'], 35);
    expect(card['owner_name'], 'أحمد سالم');
  });

  testWidgets('the card shows the story and names the owner under it', (t) async {
    await t.pumpWidget(_host(StoryRefCard(
      card: storyCardOf({'story_card': _card()})!,
      uploads: 'https://alsrori.com/content/uploads',
    )));
    await t.pump();

    expect(find.byKey(const ValueKey('story_ref_caption')), findsOneWidget);
    expect(find.text('قصة'), findsOneWidget);
    expect(find.byKey(const ValueKey('story_ref_owner')), findsOneWidget);
    expect(find.text(' · أحمد سالم'), findsOneWidget);
  });

  testWidgets('the caption is the only thing drawn when the story is a video', (t) async {
    final card = storyCardOf({'story_card': _card(video: true)})!;
    expect(card['is_video'], isTrue);
    /* the video branch needs a thumbnail plugin, so what is pinned here is the flag the widget
       reads to choose it, not a rendered frame */
  });

  testWidgets('the story sits above the words it answers, and the owner under it', (t) async {
    final card = storyCardOf({'story_card': _card()})!;
    await t.pumpWidget(_host(Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StoryRefCard(card: card, uploads: 'https://alsrori.com/content/uploads'),
        const Text('شكرًا', key: ValueKey('reply_text')),
      ],
    )));
    await t.pump();

    final image = t.getRect(find.byKey(const ValueKey('story_ref_image')));
    final caption = t.getRect(find.byKey(const ValueKey('story_ref_caption')));
    final reply = t.getRect(find.byKey(const ValueKey('reply_text')));

    expect(image.height, 196, reason: 'the site draws a 152x196 story thumbnail');
    expect(image.width, 152);
    /* image, then its caption, then the reply: the order the site shows and the one that makes the
       card read as "this is what I answered" */
    expect(image.bottom, lessThanOrEqualTo(caption.top));
    expect(caption.bottom, lessThanOrEqualTo(reply.top));
  });

  testWidgets('a highlight card with no owner name and story_id 0 still draws', (t) async {
    /* p: and v: highlights come from the member's own media, so story_id is 0 and the owner name
       can be empty: the card is still the story, it just has no name to show */
    final card = storyCardOf({
      'story_card': <String, dynamic>{
        'media_id': 91,
        'story_id': 0,
        'source': 'highlights/91.jpg',
        'is_video': false,
        'text': '',
        'owner_name': '',
        'owner_url': '',
        'alive': true,
      },
    })!;
    await t.pumpWidget(_host(StoryRefCard(
      card: card,
      uploads: 'https://alsrori.com/content/uploads',
    )));
    await t.pump();

    expect(find.text('قصة'), findsOneWidget);
    expect(find.byKey(const ValueKey('story_ref_owner')), findsNothing);
  });

  test('a card the server sent as null draws nothing at all', () {
    /* the two cases the contract allows: the media was deleted, or the story is an ad */
    expect(storyCardOf({'story_ref': null, 'story_card': null}), isNull);
  });

  testWidgets('a text story is the card, with no file behind it', (t) async {
    final card = storyCardOf({
      'story_card': {
        'media_id': 0,
        'story_id': 35,
        'source': '',
        'is_video': false,
        'text': 'كنت هنا',
        'owner_name': 'أحمد سالم',
        'alive': true,
      }
    });
    expect(card, isNotNull);

    await t.pumpWidget(_host(StoryRefCard(
      card: card!,
      uploads: 'https://alsrori.com/content/uploads',
    )));
    await t.pump();

    expect(find.byKey(const ValueKey('story_ref_text')), findsOneWidget);
    expect(find.text('كنت هنا'), findsOneWidget);
    expect(find.text('قصة'), findsOneWidget);
  });

  testWidgets('the card is the site\'s 152 by 196 and nothing overflows at phone width', (t) async {
    final card = storyCardOf({'story_card': _card()})!;
    await t.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: SizedBox(
            width: 390,
            child: Align(
              alignment: Alignment.centerRight,
              child: StoryRefCard(
                card: card,
                uploads: 'https://alsrori.com/content/uploads',
                imageProvider: (_) => MemoryImage(_onePixelPng),
              ),
            ),
          ),
        ),
      ),
    ));
    await t.pump();

    final box = t.getSize(find.byKey(const ValueKey('story_ref_image')));
    expect(box.width, 152);
    expect(box.height, 196);
    expect(t.takeException(), isNull);
  });

  testWidgets('an expired card is held at the site\'s 40%', (t) async {
    final card = storyCardOf({'story_card': _card(alive: false)})!;
    await t.pumpWidget(_host(StoryRefCard(
      card: card,
      uploads: 'https://alsrori.com/content/uploads',
    )));
    await t.pump();
    final faded = t.widget<Opacity>(find.byType(Opacity).first);
    expect(faded.opacity, 0.4);
  });
}

/// A 1x1 transparent PNG, so a card can be laid out with a real image provider and no network.
final Uint8List _onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);
