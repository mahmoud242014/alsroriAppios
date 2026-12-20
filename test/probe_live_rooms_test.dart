@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;

/// Whether a live room exists right now, and what the room route answers for it.
void main() {
  final cookie = Platform.environment['ALR_COOKIE'] ?? '';
  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });
  testWidgets('live rooms', (t) async {
    if (cookie.isEmpty) return;
    final rooms = await t.runAsync(() => sendAPIRequest('live/rooms',
        queryParameters: {'limit': '5'}, headers: {'Cookie': cookie}));
    // ignore: avoid_print
    print('ROOMS ${rooms?['statusCode']} ${jsonEncode(rooms?['body']).length > 500 ? jsonEncode(rooms?['body']).substring(0, 500) : jsonEncode(rooms?['body'])}');
    final list = (rooms?['body']?['data']?['rooms'] as List?) ?? const [];
    if (list.isEmpty) return;
    final id = '${(list.first as Map)['post_id']}';
    final room = await t.runAsync(() => sendAPIRequest('live/room',
        queryParameters: {'post_id': id}, headers: {'Cookie': cookie}));
    File('/downloads/live_room_live.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(room?['body']));
    // ignore: avoid_print
    print('ROOM $id ${room?['statusCode']} ${jsonEncode(room?['body']).length > 600 ? jsonEncode(room?['body']).substring(0, 600) : jsonEncode(room?['body'])}');
  });
}
