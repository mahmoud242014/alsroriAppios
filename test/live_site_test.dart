import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_site.dart';

/// The site's room reporting, tested without a session and without a network.
///
/// The rule these tests exist for: these endpoints answer 200 even when they refuse, so a caller
/// that reads the HTTP code thinks a refused room was announced. Every case below goes through the
/// status field.
void main() {
  final calls = <Map<String, Object?>>[];
  Map<String, dynamic> nextBody = <String, dynamic>{'status': 'success', 'data': <String, dynamic>{}};
  int nextCode = 200;

  setUp(() {
    calls.clear();
    nextBody = <String, dynamic>{'status': 'success', 'data': <String, dynamic>{}};
    nextCode = 200;
    resetLiveNonceForTest();
    liveSiteSend = (path, {required method, form = const <String, String>{}, headers = const <String, String>{}}) async {
      calls.add(<String, Object?>{'path': path, 'method': method, 'form': form, 'headers': headers});
      if (path == 'live?do=nonce') {
        return LiveSiteAnswer(200, <String, dynamic>{
          'status': 'success',
          'data': <String, dynamic>{'nonce': 'c38283598c58c6290151ba018f61d84c'},
        });
      }
      return LiveSiteAnswer(nextCode, nextBody);
    };
  });

  test('the nonce is fetched once and kept for the session', () async {
    final a = await liveNonce();
    final b = await liveNonce();
    expect(a, 'c38283598c58c6290151ba018f61d84c');
    expect(b, a);
    expect(calls.where((c) => c['path'] == 'live?do=nonce').length, 1);
  });

  test('ready posts the post id with the nonce header', () async {
    nextBody = <String, dynamic>{
      'status': 'success',
      'data': <String, dynamic>{'post_id': 278, 'ready': true},
    };
    expect(await liveReady('278'), isTrue);
    final call = calls.last;
    expect(call['path'], 'live?do=ready');
    expect(call['method'], 'POST');
    expect((call['form']! as Map)['post_id'], '278');
    expect((call['headers']! as Map)['X-Alrlive-Nonce'], 'c38283598c58c6290151ba018f61d84c');
  });

  test('a refusal that arrives as HTTP 200 is a refusal', () async {
    /* the gotcha: same status code, different answer */
    nextCode = 200;
    nextBody = <String, dynamic>{'status': 'error', 'message': 'not your room'};
    expect(await liveReady('278'), isFalse);
  });

  test('ready is not reported when the site says ready false', () async {
    nextBody = <String, dynamic>{'status': 'success', 'data': <String, dynamic>{'ready': false}};
    expect(await liveReady('278'), isFalse);
  });

  test('ping claims a frame by default and can hold back', () async {
    await livePing('278');
    expect((calls.last['form']! as Map)['frames'], '1');
    await livePing('278', frames: false);
    expect((calls.last['form']! as Map).containsKey('frames'), isFalse);
  });

  test('end posts the post id', () async {
    expect(await liveEnd('278'), isTrue);
    expect(calls.last['path'], 'live?do=end');
    expect((calls.last['form']! as Map)['post_id'], '278');
  });

  test('with no nonce nothing is written', () async {
    liveSiteSend = (path, {required method, form = const <String, String>{}, headers = const <String, String>{}}) async {
      calls.add(<String, Object?>{'path': path});
      return const LiveSiteAnswer(200, <String, dynamic>{'status': 'error', 'message': 'no session'});
    };
    expect(await liveReady('278'), isFalse);
    expect(await livePing('278'), isFalse);
    expect(await liveEnd('278'), isFalse);
    /* a nonce is tried again on each call, because a session can arrive later, and not one write
       goes out without one */
    expect(calls.where((c) => c['path'] != 'live?do=nonce'), isEmpty);
    expect(calls.length, 3, reason: 'three calls, three nonce attempts, no writes');
  });

  test('the reporter goes ready, pings on its cadence, and ends once', () async {
    final failures = <String>[];
    final reporter = LiveReporter(
      postId: '278',
      interval: const Duration(milliseconds: 30),
      onFailure: (what, message) => failures.add(what),
    );
    await reporter.start();
    expect(reporter.isReporting, isTrue);
    expect(calls.map((c) => c['path']).toList(), <String>[
      'live?do=nonce',
      'live?do=ready',
      'live?do=ping',
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 75));
    final pings = calls.where((c) => c['path'] == 'live?do=ping').length;
    expect(pings, greaterThanOrEqualTo(2), reason: 'the cadence keeps last_seen moving');
    await reporter.end();
    await reporter.end();
    expect(calls.where((c) => c['path'] == 'live?do=end').length, 1);
    expect(failures, isEmpty);
  });

  test('a refused ready is reported to the caller, not swallowed', () async {
    final failures = <String>[];
    liveSiteSend = (path, {required method, form = const <String, String>{}, headers = const <String, String>{}}) async {
      if (path == 'live?do=nonce') {
        return const LiveSiteAnswer(200, <String, dynamic>{
          'status': 'success',
          'data': <String, dynamic>{'nonce': 'n'},
        });
      }
      return const LiveSiteAnswer(200, <String, dynamic>{'status': 'error', 'message': 'refused'});
    };
    final reporter = LiveReporter(postId: '278', onFailure: (what, message) => failures.add(what));
    await reporter.start();
    expect(failures, contains('ready'));
    expect(failures, contains('ping'));
    reporter.stop();
  });
}
