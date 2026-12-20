import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/live_api.dart';

Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data, 'timestamp': 1}
    };

void main() {
  tearDown(() {
    liveGet = (p, q) => throw StateError('no request expected');
    livePost = (p, b) => throw StateError('no request expected');
  });

  test('the live RTC response only accepts the production socket origin', () async {
    final body = <String, dynamic>{
      'uid': 12, 'token': 'fixture', 'expires_in': 3600,
      'url': 'wss://live.alsrori.com/', 'ice': [{'urls': ['stun:fixture.invalid:3478']}],
    };
    liveGet = (path, query) async {
      expect(path, 'live/rtc');
      expect(query, {'post_id': '7'});
      return wrap(body);
    };
    final credentials = await LiveApi.rtc('7');
    expect(credentials.socketToken.uid, '12');
    expect(credentials.socketToken.expiresIn, 3600);
    expect(credentials.iceServers.single['urls'], ['stun:fixture.invalid:3478']);
    for (final address in ['ws://live.alsrori.com/', 'wss://elsewhere.invalid/']) {
      body['url'] = address;
      await expectLater(LiveApi.rtc('7'), throwsFormatException);
    }
  });

  test('room follow state is the host-only flag and writes use post_id', () async {
    final current = LiveRoomState.from({'follow': {'following': false, 'followers': 12}});
    expect(current.followsHost, isFalse);
    expect(LiveRoomState.from({}).followsHost, isNull);
    livePost = (path, body) async {
      expect(path, 'live/follow');
      expect(body, {'post_id': '7'});
      return wrap({'following': true, 'followers': 13});
    };
    expect(await LiveApi.followHost('7'), isTrue);
    livePost = (_, __) async => wrap({'self': true, 'following': true});
    expect(await LiveApi.followHost('7'), isFalse);
  });

  test('the sections answer reads the three rails, the categories and the total', () async {
    liveGet = (path, query) async {
      expect(path, 'live/sections');
      return wrap({
        'live_now': [
          {'post_id': '7', 'title': 'ليلة', 'host_name': 'Mahmoud', 'viewers': '42', 'host_verified': 1},
        ],
        'top': [
          {'post_id': '8', 'title': 'Top', 'viewers': 5}
        ],
        'following': [],
        'categories': [
          {'category_id': '3', 'name': 'ألعاب'}
        ],
        'total': '1',
      });
    };
    final s = await LiveApi.sections();
    expect(s.liveNow.single.postId, '7');
    expect(s.liveNow.single.viewers, 42);
    expect(s.liveNow.single.hostVerified, isTrue);
    expect(s.top.single.postId, '8');
    expect(s.following, isEmpty);
    expect(s.categories.single.name, 'ألعاب');
    expect(s.total, 1);
    expect(s.isEmpty, isFalse);
  });

  test('the rooms request carries its filters and pages by offset', () async {
    liveGet = (path, query) async {
      expect(path, 'live/rooms');
      expect(query['category_id'], '3');
      expect(query['sort'], 'top');
      expect(query['limit'], '10');
      expect(query['offset'], '20');
      return wrap({'rooms': [], 'categories': []});
    };
    final (rooms, cats) = await LiveApi.rooms(categoryId: '3', sort: 'top', limit: 10, offset: 20);
    expect(rooms, isEmpty);
    expect(cats, isEmpty);
  });

  test('a room answer carries its counters, comments, gifts and wallet', () async {
    liveGet = (path, query) async {
      expect(path, 'live/room');
      expect(query['post_id'], '7');
      expect(query['last_comment_id'], '55');
      return wrap({
        'room': {'post_id': '7', 'title': 'ليلة', 'ended': 0},
        'viewers': 12,
        'likes': '90',
        'ended': 0,
        'comments': [
          {'id': '56', 'name': 'Sara', 'text': 'أهلاً'}
        ],
        'gifts': [
          {'gift_id': '1', 'name': 'وردة', 'price': '5'}
        ],
        'gifts_catalog': [
          {'gift_id': '1', 'name': 'وردة', 'price': 5},
          {'gift_id': '2', 'name': 'تاج', 'price': 100},
        ],
        'wallet': {'balance': '250'},
      });
    };
    final r = await LiveApi.room('7', lastCommentId: '55');
    expect(r.room.postId, '7');
    expect(r.viewers, 12);
    expect(r.likes, 90);
    expect(r.ended, isFalse);
    expect(r.comments.single.text, 'أهلاً');
    expect(r.catalog.length, 2);
    expect(r.catalog.last.price, 100);
    expect(r.wallet['balance'], '250');
  });

  test('start sends the title, the category and the tips flag as form fields', () async {
    livePost = (path, body) async {
      expect(path, 'live/start');
      expect(body['title'], 'ليلة');
      expect(body['category_id'], '3');
      expect(body['tips'], '1');
      expect(body.containsKey('cover'), isFalse);
      return wrap({'post_id': '9', 'channel': 'ch1', 'uid': '12', 'token': 't', 'app_id': 'a', 'title': 'ليلة'});
    };
    final c = await LiveApi.start(title: 'ليلة', categoryId: '3', tips: true);
    expect(c.isUsable, isTrue);
    expect(c.channel, 'ch1');
  });

  test('a like is clamped to the 1..20 the site accepts', () async {
    final seen = <String>[];
    livePost = (path, body) async {
      seen.add(body['count'] as String);
      return wrap({'likes': 99});
    };
    await LiveApi.like('7', count: 0);
    await LiveApi.like('7', count: 50);
    expect(seen, ['1', '20']);
  });

  test('a refused answer never looks like success', () async {
    livePost = (path, body) async => {'statusCode': 403, 'body': {'status': 'error'}};
    expect(await LiveApi.end('7'), isFalse);
    expect(await LiveApi.leave('7'), isFalse);
  });

  test('a refused read throws instead of looking like an empty list', () async {
    liveGet = (path, query) async => {'statusCode': 500, 'body': {'status': 'error'}};
    expect(LiveApi.sections(), throwsA(isA<LiveRefused>()));
    expect(LiveApi.room('7'), throwsA(isA<LiveRefused>()));
  });

  test('the gift answer keeps the split and the new balance', () async {
    livePost = (path, body) async {
      expect(path, 'live/gift');
      expect(body['gift_id'], '2');
      return wrap({'gift': {'gift_id': '2'}, 'amount': '100', 'host_share': '70', 'platform_share': '30', 'balance': '150'});
    };
    final r = await LiveApi.sendGift('7', '2');
    expect(r['host_share'], '70');
    expect(r['balance'], '150');
  });

  test('the cover is base64 without a data prefix', () {
    final s = LiveApi.coverFromJpegBytes([1, 2, 3, 4]);
    expect(s, 'AQIDBA==');
    expect(s.startsWith('data:'), isFalse);
  });
}
