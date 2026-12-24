import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/screens/feed/review_sheet.dart';

/// A review with photos, the way the site's own route takes them: `photos: [{source}]`.
/// The sheet uploads the picture first and sends its stored source with the review.
void main() {
  setUp(() => reviewPhotoPicker = (ctx) async => 'files/2026/12/review.jpg');
  tearDown(() => reviewPhotoPicker = (ctx) async => null);

  Map<String, dynamic> state() => {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {'enabled': 1, 'can_review': 1, 'is_author': 0, 'reviews_count': 0, 'rate': 0}
        }
      };

  testWidgets('a review carries the photo it attached', (t) async {
    final bodies = <Map<String, dynamic>>[];
    reviewApi = (endpoint, {method = 'GET', body, query}) async {
      if (method == 'POST') {
        bodies.add(Map<String, dynamic>.from(body ?? const {}));
        return {
          'statusCode': 200,
          'body': {'status': 'success', 'data': {'reviews_count': 1, 'rate': 5}}
        };
      }
      return state();
    };

    await t.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: ReviewSheet(nodeId: '77', nodeTitle: 'منشور')),
      ));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const Key('review_star_5')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('review_add_photo')));
      await t.pumpAndSettle();

      await t.ensureVisible(find.byKey(const Key('review_submit')));
      await t.tap(find.byKey(const Key('review_submit')));
      await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 5));
    });

    expect(bodies.length, 1);
    expect(bodies.single['rating'], '5');
    expect(bodies.single['node_id'], '77');
    expect(bodies.single['photos'], [
      {'source': 'files/2026/12/review.jpg'}
    ]);
  });

  testWidgets('a removed photo is not sent', (t) async {
    final bodies = <Map<String, dynamic>>[];
    reviewApi = (endpoint, {method = 'GET', body, query}) async {
      if (method == 'POST') {
        bodies.add(Map<String, dynamic>.from(body ?? const {}));
        return {
          'statusCode': 200,
          'body': {'status': 'success', 'data': {}}
        };
      }
      return state();
    };

    await t.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: ReviewSheet(nodeId: '77')),
      ));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('review_star_4')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('review_add_photo')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('review_photo_remove_0')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('review_submit')));
      await t.tap(find.byKey(const Key('review_submit')));
      await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 5));
    });

    expect(bodies.single['photos'], isEmpty);
  });
}
