import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_api.dart';
import 'package:alsrori_app/utilities/live_engine.dart';
import 'package:alsrori_app/widgets/live_preview_tile.dart';

/// The owner's rule for the reels: a real picture on the live tile, but the free Agora minutes go
/// on one watching connection only, the tile the person is actually on. A tile off screen holds
/// nothing, and leaving the tile gives the connection back at once.
void main() {
  late List<FakeLiveEngine> made;
  late int joins;

  setUp(() {
    made = [];
    joins = 0;
    livePost = (path, body) async {
      if (path == 'live/join') {
        joins++;
        return {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': {
              'post_id': '${body['post_id']}',
              'channel': 'room-${body['post_id']}',
              'uid': '227',
              'token': 'tok',
              'app_id': 'd866048fc9284e769c34cdd70d66585b',
            }
          }
        };
      }
      return {'statusCode': 200, 'body': {'status': 'success', 'data': {}}};
    };
    createLiveEngine = () async {
      final e = FakeLiveEngine();
      made.add(e);
      return e;
    };
  });

  Widget host(bool a, bool b) => MaterialApp(
        home: Column(children: [
          SizedBox(height: 100, child: LivePreviewTile(postId: '1', active: a)),
          SizedBox(height: 100, child: LivePreviewTile(postId: '2', active: b)),
        ]),
      );

  testWidgets('only the tile on screen opens a connection', (t) async {
    await t.pumpWidget(host(true, false));
    await t.pumpAndSettle();

    expect(joins, 1, reason: 'one watching connection, for the tile the person is on');
    expect(made.length, 1);
    expect(made.first.calls, contains('join:viewer:room-1'));
    expect(made.first.calls, contains('muted:true'), reason: 'a preview never takes the sound');

    /* the person scrolls on: the first tile gives its connection back and the next one takes it */
    await t.pumpWidget(host(false, true));
    await t.pumpAndSettle();

    expect(made.first.calls, contains('leave'), reason: 'a tile off screen holds nothing');
    expect(joins, 2);
    expect(made.last.calls, contains('join:viewer:room-2'));

    /* the whole pager closes: no connection is left behind */
    await t.pumpWidget(const MaterialApp(home: SizedBox()));
    await t.pumpAndSettle();
    expect(made.last.calls, contains('leave'));
  });

  testWidgets('a tile that is never on screen never joins', (t) async {
    await t.pumpWidget(host(false, false));
    await t.pumpAndSettle();
    expect(joins, 0);
    expect(made, isEmpty);
  });
}
