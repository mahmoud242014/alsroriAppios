@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/utilities/functions.dart' show sendAPIRequest;
import 'package:alsrori_app/utilities/live_api.dart';

/// The guest half of the live room, against the real site: a closed room created by the host
/// account, a guest account asking to come up on the stage with a note, the host reading that note
/// and accepting, the guest's own state after the answer, a gift aimed at the host, a battle, and
/// the room ended. Two real accounts, the app's own client, and no fixtures standing in for either.
///
///   ALR_LIVE_HOST_COOKIE='c_user=194; xs=...' ALR_LIVE_GUEST_COOKIE='c_user=191; xs=...' \
///     flutter test test/live_guest_run_test.dart
void main() {
  final hostCookie = Platform.environment['ALR_LIVE_HOST_COOKIE'] ?? '';
  final guestCookie = Platform.environment['ALR_LIVE_GUEST_COOKIE'] ?? '';
  final ready = hostCookie.isNotEmpty && guestCookie.isNotEmpty;

  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'x-lang': 'ar'});
  });

  testWidgets('the live guest run', (t) async {
    if (!ready) {
      // ignore: avoid_print
      print('skipped: needs ALR_LIVE_HOST_COOKIE and ALR_LIVE_GUEST_COOKIE');
      return;
    }

    Future<Map<String, dynamic>> get(String cookie, String path, Map<String, String> q) =>
        sendAPIRequest(path, queryParameters: q, headers: {'Cookie': cookie});
    Future<Map<String, dynamic>> post(String cookie, String path, Map<String, dynamic> b) =>
        sendAPIRequest(path, method: 'POST', body: b, headers: {'Cookie': cookie});

    Map<String, dynamic> data(Map<String, dynamic> r) {
      final body = r['body'];
      final d = body is Map ? body['data'] : null;
      return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
    }

    void step(String label, Object? value) {
      // ignore: avoid_print
      print('$label: $value');
    }

    /* the app's layer pointed at the host first */
    void asHost() {
      liveGet = (path, q) async => get(hostCookie, path, q);
      livePost = (path, b) async => post(hostCookie, path, b);
    }

    void asGuest() {
      liveGet = (path, q) async => get(guestCookie, path, q);
      livePost = (path, b) async => post(guestCookie, path, b);
    }

    /* 1. the host opens a closed room, so entry is a decision rather than a door left open */
    asHost();
    final started = await t.runAsync(() => post(hostCookie, 'live/start', {
          'title': 'غرفة اختبار الضيف',
          'category_id': '1',
          'tips': '1',
          'privacy': 'closed',
        }));
    final startedData = data(started!);
    final postId = '${startedData['post_id'] ?? ''}';
    step('STEP 1 host start (closed)', 'status=${started['statusCode']} post_id=$postId '
        'privacy=${startedData['privacy']} audio_only=${startedData['audio_only']}');

    /* 2. the guest reads the room: it should say closed, and not let them in yet */
    asGuest();
    final guestView = await t.runAsync(() => LiveApi.room(postId));
    step('STEP 2 guest room', 'access=${guestView!.access} privacy=${guestView.privacy} '
        'queue=${guestView.queue}');

    /* 2b. the outsider's own join call: a closed room refuses it, and says why */
    final joinTry = await t.runAsync(() => post(guestCookie, 'live/join', {'post_id': postId}));
    step('STEP 2b guest join (closed)', 'status=${joinTry!['statusCode']} '
        'body=${jsonEncode(joinTry['body'])}');

    /* 3. the ask, with a note, as a guest */
    final asked = await t.runAsync(() => post(guestCookie, 'live/request-access', {
          'post_id': postId,
          'mode': 'guest',
          'note': 'ملاحظة الضيف من التطبيق',
        }));
    step('STEP 3 guest request-access', 'status=${asked!['statusCode']} body=${jsonEncode(asked['body'])}');

    /* 4. the guest's own state after asking: pending, and the queue block */
    final afterAsk = await t.runAsync(() => LiveApi.room(postId));
    step('STEP 4 guest room after ask', 'access=${afterAsk!.access} queue=${afterAsk.queue}');

    /* 5. the host's list, which is where the note has to appear */
    asHost();
    final list = await t.runAsync(() => get(hostCookie, 'live/requests', {'post_id': postId}));
    final rows = (data(list!)['requests'] as List?) ?? const [];
    step('STEP 5 host requests', 'status=${list['statusCode']} rows=${rows.length} '
        'row0=${rows.isEmpty ? "-" : jsonEncode(rows.first)}');

    final guestId = rows.isEmpty ? '' : '${(rows.first as Map)['user_id'] ?? ''}';

    /* 6. the host accepts them as a guest */
    final decide = await t.runAsync(() => post(hostCookie, 'live/decide-request', {
          'post_id': postId,
          'user_id': guestId,
          'accept': '1',
          'mode': 'guest',
        }));
    step('STEP 6 host accept', 'status=${decide!['statusCode']} body=${jsonEncode(decide['body'])}');

    /* 7. the guest's state after the answer */
    asGuest();
    final afterAccept = await t.runAsync(() => LiveApi.room(postId));
    step('STEP 7 guest room after accept', 'access=${afterAccept!.access} queue=${afterAccept.queue} '
        'members=${afterAccept.members.length}');

    /* 7b. the guest's own way in after the answer: the door that was shut before the acceptance
       has to open, or an accepted guest still cannot reach the room */
    final joinAfter = await t.runAsync(() => post(guestCookie, 'live/join', {'post_id': postId}));
    step('STEP 7b guest join after accept', 'status=${joinAfter!['statusCode']} '
        'body=${jsonEncode(joinAfter['body'])}');
    asHost();
    final hostView = await t.runAsync(() => LiveApi.room(postId));
    step('STEP 7c host room members', 'members=${hostView!.members.length} '
        'access=${hostView.access} privacy=${hostView.privacy}');

    /* 8. a battle: the host starts a round against the guest who is on the stage */
    asHost();
    final battle = await t.runAsync(() => post(hostCookie, 'live/battle-start', {
          'post_id': postId,
          'opponent_uid': guestId,
          'seconds': '60',
        }));
    step('STEP 8 battle-start', 'status=${battle!['statusCode']} body=${jsonEncode(battle['body'])}');

    /* 9. a gift during the round, aimed with the site's own field: it has to land, charge the
       wallet, and count in the score. Read as the guest, and take the cheapest gift in the site's
       own catalogue, because the first row is not the cheapest and a wallet is what pays. */
    asGuest();
    final gifts = await t.runAsync(() => LiveApi.gifts());
    final catalog = gifts!.$1;
    double priceOf(LiveGift g) => g.price.toDouble();
    final sorted = [...catalog]..sort((a, b) => priceOf(a).compareTo(priceOf(b)));
    final giftId = sorted.isEmpty ? '' : sorted.first.id;
    final walletBefore = gifts.$2;
    step('STEP 9a gift catalogue', sorted
        .take(4)
        .map((g) => 'id=${g.id} ${g.name} price=${g.price}')
        .join(' | '));
    final gift = await t.runAsync(() => post(guestCookie, 'live/gift', {
          'post_id': postId,
          'gift_id': giftId,
          'event_id': 'app-run-${DateTime.now().millisecondsSinceEpoch}',
          'target_uid': '194',
        }));
    step('STEP 9 guest gift at the host', 'gift_id=$giftId wallet_before=${jsonEncode(walletBefore)} '
        'status=${gift!['statusCode']} body=${jsonEncode(gift['body'])}');

    /* 10. the room after the gift: the event is there, and the battle carries the points */
    final battleState = await t.runAsync(() => LiveApi.room(postId));
    step('STEP 10 room after gift', 'battle=${battleState!.battle} gifts=${battleState.gifts.length}');
    final walletAfter = await t.runAsync(() => LiveApi.gifts());
    step('STEP 10b wallet after gift', '${jsonEncode(walletAfter!.$2)}');

    final battleEnd = await t.runAsync(() => post(hostCookie, 'live/battle-end', {'post_id': postId}));
    step('STEP 11 battle-end', 'status=${battleEnd!['statusCode']} body=${jsonEncode(battleEnd['body'])}');

    /* 12. end the room and read it back from both sides */
    final ended = await t.runAsync(() => post(hostCookie, 'live/end', {'post_id': postId}));
    step('STEP 12 end', 'status=${ended!['statusCode']} body=${jsonEncode(ended['body'])}');
    final afterEnd = await t.runAsync(() => LiveApi.room(postId));
    step('STEP 13 room after end', 'ended=${afterEnd!.ended}');
  });
}
