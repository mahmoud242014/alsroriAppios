@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;
import 'package:alsrori_app/utilities/live_api.dart';

/// The live room's data path, run against the real site through the app's own client.
///
/// The host half is what one account can prove on its own: create a room, read it back through the
/// same parser the screen uses, read the host's request list, and end it. The guest half needs a
/// second account (a room cannot be asked for entry by its own host), so it is reported as the step
/// that a second session would prove rather than faked here.
///
///   ALR_LIVE_COOKIE='c_user=194; xs=...' flutter test test/live_room_run_test.dart
void main() {
  final cookie = Platform.environment['ALR_LIVE_COOKIE'] ?? '';
  final live = cookie.isNotEmpty;

  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });

  testWidgets('the live room run', (t) async {
    if (!live) {
      // ignore: avoid_print
      print('skipped: no ALR_LIVE_COOKIE');
      return;
    }
    final headers = {'Cookie': cookie};

    Future<Map<String, dynamic>> get(String path, Map<String, String> q) =>
        sendAPIRequest(path, queryParameters: q, headers: headers);
    Future<Map<String, dynamic>> post(String path, Map<String, dynamic> b) =>
        sendAPIRequest(path, method: 'POST', body: b, headers: headers);

    /* the app's own layer, pointed at the same client with the session's cookie */
    liveGet = (path, q) async => get(path, q);
    livePost = (path, b) async => post(path, b);

    Map<String, dynamic> data(Map<String, dynamic> r) {
      final body = r['body'];
      final d = body is Map ? body['data'] : null;
      return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
    }

    /* 1. the categories the studio offers, so a room can be created with a real one */
    final cats = await t.runAsync(() => get('live/sections', const {}));
    final catRows = data(cats!)['categories'];
    final categoryId = (catRows is List && catRows.isNotEmpty)
        ? '${(catRows.first as Map)['category_id'] ?? (catRows.first as Map)['id'] ?? ''}'
        : '';
    // ignore: avoid_print
    print('STEP 1 categories: ${catRows is List ? catRows.length : 0} first=$categoryId');

    /* 2. create the room as 194 */
    final started = await t.runAsync(() => post('live/start', {
          'title': 'غرفة اختبار التطبيق',
          'category_id': categoryId,
          'tips': '1',
        }));
    final creds = data(started!);
    final postId = '${creds['post_id'] ?? ''}';
    // ignore: avoid_print
    print('STEP 2 start: status=${started['statusCode']} post_id=$postId channel=${creds['channel']} token=${(creds['token'] as String? ?? '').isNotEmpty}');

    /* 3. the room through the app's own parser: the same call the screen makes */
    final state = await t.runAsync(() => LiveApi.room(postId));
    // ignore: avoid_print
    print('STEP 3 room: access=${state!.access} privacy=${state.privacy} viewers=${state.viewers} '
        'members=${state.members.length} requests=${state.requests.length} '
        'levels=${state.levels.length} queue=${state.queue} battle=${state.battle} '
        'guest_slots=${state.guestSlots} joins=${state.joins.length} hearts=${state.hearts.length}');

    /* 4. the host's request list, which is where a note would arrive */
    final requests = await t.runAsync(() => get('live/requests', {'post_id': postId}));
    final reqData = data(requests!);
    // ignore: avoid_print
    print('STEP 4 requests: status=${requests['statusCode']} keys=${reqData.keys.toList()} '
        'rows=${(reqData['requests'] as List?)?.length ?? 0} invites_left=${reqData['invites_left']}');

    /* 5. what a guest would send, from the host's own account: the site must refuse it, and the
       refusal is the evidence that the route is live and gated */
    final self = await t.runAsync(() => post('live/request-access', {
          'post_id': postId,
          'mode': 'guest',
          'note': 'ملاحظة من صاحب البث نفسه',
        }));
    // ignore: avoid_print
    print('STEP 5 request-access from the host: status=${self!['statusCode']} body=${jsonEncode(self['body'])}');

    /* 6. cancel: the route that did not exist this morning */
    final cancel = await t.runAsync(() => post('live/cancel-request', {'post_id': postId}));
    // ignore: avoid_print
    print('STEP 6 cancel-request: status=${cancel!['statusCode']} body=${jsonEncode(cancel['body'])}');

    /* 7. end the room, so nothing is left running on the site */
    final ended = await t.runAsync(() => post('live/end', {'post_id': postId}));
    // ignore: avoid_print
    print('STEP 7 end: status=${ended!['statusCode']} body=${jsonEncode(ended['body'])}');

    final after = await t.runAsync(() => LiveApi.room(postId));
    // ignore: avoid_print
    print('STEP 8 room after end: ended=${after!.ended}');
  });
}
