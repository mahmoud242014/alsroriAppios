import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/screens/feed/reels_screen.dart';
import 'package:alsrori_app/widgets/reels_strip.dart';

Map<String, dynamic> reel(String id,
        {String views = '12',
        String viewsF = '12K',
        String thumb = 'https://x.test/t.jpg'}) =>
    {
      'post_id': id,
      'post_type': 'reel',
      'text_plain': 'caption $id',
      'post_author_name': 'A$id',
      'views': views,
      'views_formatted': viewsF,
      'reel': {'source': 'https://x.test/$id.mp4', 'thumbnail': thumb},
    };

void main() {
  setUp(() {
    reelsStripFetcher = () async => {
          'statusCode': 200,
          'body': {
            'data': [
              reel('1'),
              reel('2'),
              {'post_id': '3', 'post_type': 'photo'}
            ],
            'has_more': false,
          },
        };
  });

  testWidgets(
      'the section shows the header and one tall card per reel, never the non-reels',
      (t) async {
    await mockNetworkImagesFor(() async {
      t.view.physicalSize = const Size(900, 3200);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        child: const MaterialApp(home: Scaffold(body: ReelsStrip())),
      ));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('reels_strip')), findsOneWidget);
      expect(find.text('Reels'), findsOneWidget);
      expect(find.byKey(const ValueKey('reel_card-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('reel_card-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('reel_card-3')), findsNothing);
      expect(find.text('12K'), findsWidgets);
      /* tall, not a wide strip: the card is narrower than it is tall */
      final card = t.getSize(find.byKey(const ValueKey('reel_card-1')));
      expect(card.height, greaterThan(card.width));
    });
  });

  testWidgets('tapping a card opens the reels player on that reel', (t) async {
    await mockNetworkImagesFor(() async {
      t.view.physicalSize = const Size(900, 3200);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        child: const MaterialApp(home: Scaffold(body: ReelsStrip())),
      ));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const ValueKey('reel_card-2')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('reel_card-2')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      final screen = t.widget<ReelsScreen>(find.byType(ReelsScreen));
      expect(screen.startPostId, '2');
    });
  });

  testWidgets('no reels and a failed fetch both draw nothing at all',
      (t) async {
    await mockNetworkImagesFor(() async {
      reelsStripFetcher = () async => {
            'statusCode': 200,
            'body': {'data': [], 'has_more': false}
          };
      await t.pumpWidget(ProviderScope(
        child: const MaterialApp(home: Scaffold(body: ReelsStrip())),
      ));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('reels_strip')), findsNothing);

      reelsStripFetcher = () async => {'statusCode': 500, 'body': {}};
      await t.pumpWidget(ProviderScope(
        key: UniqueKey(),
        child: const MaterialApp(home: Scaffold(body: ReelsStrip())),
      ));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('reels_strip')), findsNothing);
    });
  });

  test(
      'the badge uses the formatted count, then the raw one, and never invents a length',
      () {
    expect(reelCardBadge({'views_formatted': '12K', 'views': '12000'}), '12K');
    expect(reelCardBadge({'views': '45'}), '45');
    expect(reelCardBadge({}), '');
  });
}
