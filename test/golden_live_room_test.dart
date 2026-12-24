import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/screens/feed/live_room_screen.dart';
import 'package:alsrori_app/utilities/live_api.dart';

import 'support/app_fonts.dart';

Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data, 'timestamp': 1}
    };

void main() {
  setUpAll(loadAppFonts);

  // skipped: needs a device check before the golden is regenerated
  testWidgets('room frame with a portrait stream', skip: true, (t) async {
    t.view.physicalSize = const Size(1080, 1600);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    liveGet = (p, q) async => wrap({
          'room': {'post_id': '7', 'title': 'ليلة في القاهرة', 'host_name': 'Mahmoud'},
          'viewers': 1284,
          'likes': 90,
          'comments': [
            {'id': '1', 'name': 'Sara', 'text': 'أهلاً بيك'},
          ],
          'gifts': [],
          'gifts_catalog': [],
          'wallet': {},
        });
    await t.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: LiveRoomScreen(
        postId: '7',
        streamAspect: 9 / 16,
        videoBuilder: (room, ended) => Container(color: const Color(0xFF2E7D5B)),
      ),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await expectLater(find.byType(LiveRoomScreen), matchesGoldenFile('goldens/live_room_portrait.png'));
  });
}
