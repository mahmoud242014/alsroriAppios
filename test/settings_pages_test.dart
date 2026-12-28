import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/settings_pages_api.dart';

/// The three settings pages the app had no screen for.
///
/// The app reads each page's own fields rather than guessing a shape per page, so what matters here
/// is that a real answer turns into rows, a refusal keeps the site's words, and an unreadable answer
/// is never drawn as an empty success.

Map<String, dynamic> wrap(Object? data) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': data}
    };

void main() {
  tearDown(() {
    settingsPageGet = (path, query) =>
        Future.value({'statusCode': 500, 'body': <String, dynamic>{}});
  });

  test('the three routes are the site\'s own', () {
    expect(SettingsPage.membership.route, 'feed/settings/membership');
    expect(SettingsPage.market.route, 'feed/settings/market');
    expect(SettingsPage.funding.route, 'feed/settings/funding');
  });

  test('a page of key/value fields becomes titled rows', () async {
    settingsPageGet = (path, query) async {
      expect(path, 'feed/settings/membership');
      return wrap({
        'plan': {'name': 'Gold', 'expires': '2027-01-01'},
        'auto_renew': 1,
        'price': 'EGP 250',
      });
    };
    final answer = await loadSettingsPage(SettingsPage.membership);
    expect(answer.said, isNull);
    final flat = answer.sections.expand((s) => s.rows).map((r) => '${r.label}=${r.value}').toList();
    expect(flat, contains('Name=Gold'));
    expect(flat, contains('Expires=2027-01-01'));
    expect(flat, contains('Auto renew=1'));
    expect(flat, contains('Price=EGP 250'));
  });

  test('a refusal keeps the site\'s own sentence', () async {
    settingsPageGet = (path, query) async =>
        {'statusCode': 200, 'body': {'status': 'error', 'message': 'This page is turned off.'}};
    final answer = await loadSettingsPage(SettingsPage.funding);
    expect(answer.sections, isEmpty);
    expect(answer.said, 'This page is turned off.');
  });

  test('an http failure is not an empty page', () async {
    settingsPageGet = (path, query) async => {'statusCode': 500, 'body': <String, dynamic>{}};
    final answer = await loadSettingsPage(SettingsPage.market);
    expect(answer.said, isNull);
    expect(answer.sections, isEmpty);
    expect(settingsPageData({'statusCode': 500, 'body': {}}), isNull);
  });

  test('a list of rows becomes a section, not a single broken line', () {
    final sections = settingsPageSections({
      'orders': [
        {'name': 'Order 1', 'total': '100'},
        {'name': 'Order 2', 'total': '250'},
      ],
    });
    final rows = sections.expand((s) => s.rows).toList();
    expect(rows.length, 2);
    expect(rows.first.label, 'Order 1');
    expect(rows.first.value, '100');
    expect(rows.last.label, 'Order 2');
    expect(rows.last.value, '250');
  });

  group('membership writes', membershipWrites);
}

/// The membership page is the one of the three the site lets a member change, and these are the
/// two writes it proved: cancelling the package, and setting the categories it covers. A refusal
/// keeps the site's own sentence, and an empty selection is never sent as a body the site would
/// answer "Nothing to update" to.
void membershipWrites() {
  test('cancelling the package posts the site\'s own action', () async {
    final sent = <Map<String, dynamic>>[];
    MembershipSettings.post = (path, body) async {
      expect(path, 'feed/settings/membership');
      sent.add(body);
      return wrap({'status': 'unsubscribed'});
    };
    final answer = await MembershipSettings.unsubscribe();
    expect(answer.ok, isTrue);
    expect(sent.single, {'action': 'unsubscribe'});
  });

  test('the category write carries both lists', () async {
    final sent = <Map<String, dynamic>>[];
    MembershipSettings.post = (path, body) async {
      sent.add(body);
      return wrap({'saved': true});
    };
    final answer = await MembershipSettings.saveCategories(videos: ['3', '7'], blogs: ['1']);
    expect(answer.ok, isTrue);
    expect(sent.single['package_videos_categories'], ['3', '7']);
    expect(sent.single['package_blogs_categories'], ['1']);
  });

  test('an empty selection is not sent at all', () async {
    var calls = 0;
    MembershipSettings.post = (path, body) async {
      calls++;
      return wrap({});
    };
    final answer = await MembershipSettings.saveCategories(videos: const [], blogs: const []);
    expect(answer.ok, isFalse);
    expect(calls, 0);
  });

  test('a refusal keeps the site\'s sentence', () async {
    MembershipSettings.post = (path, body) async =>
        {'statusCode': 400, 'body': {'status': 'error', 'message': 'You are not subscribed to a package'}};
    final answer = await MembershipSettings.unsubscribe();
    expect(answer.ok, isFalse);
    expect(answer.said, 'You are not subscribed to a package');
  });
}
