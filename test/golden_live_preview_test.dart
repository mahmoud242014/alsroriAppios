import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_tab.dart';
import 'package:alsrori_app/utilities/live_api.dart';

import 'support/app_fonts.dart';

Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data, 'timestamp': 1}
    };

void main() {
  setUpAll(loadAppFonts);

  // skipped: needs a device check before the golden is regenerated
  testWidgets('live tab render', skip: true, (t) async {
    t.view.physicalSize = const Size(1080, 1500);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    liveGet = (p, q) async => wrap({
          'live_now': [
            {'post_id': '1', 'title': 'ليلة في القاهرة', 'host_name': 'Mahmoud Ali', 'viewers': 1284, 'category_id': '3', 'host_verified': 1, 'cover': ''},
            {'post_id': '2', 'title': 'جلسة موسيقى', 'host_name': 'Sara', 'viewers': 87, 'category_id': '4', 'cover': ''},
          ],
          'top': [
            {'post_id': '3', 'title': 'أكثر بث مشاهدة', 'host_name': 'Ali', 'viewers': 9821, 'category_id': '3', 'cover': ''},
          ],
          'following': [
            {'post_id': '4', 'title': 'صديقي يبث', 'host_name': 'Nour', 'viewers': 42, 'cover': ''},
          ],
          'categories': [
            {'category_id': '3', 'name': 'ألعاب'},
            {'category_id': '4', 'name': 'موسيقى'},
          ],
          'total': 4,
        });
    await t.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: const Scaffold(body: LiveTab()),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await expectLater(find.byType(LiveTab), matchesGoldenFile('goldens/live_tab_preview.png'));
  });
}
