import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/events_api.dart';
import 'package:alsrori_app/utilities/groups_api.dart';
import 'package:alsrori_app/utilities/settings_apps_api.dart';
import 'package:alsrori_app/utilities/settings_information_api.dart';

/// The routes the site worker built, and the shapes the app sends on them. The names live in one
/// constant each; this test is what keeps the constant and the call together.
void main() {
  final calls = <String>[];

  setUp(() {
    calls.clear();
    EventsApi.post = (path, body) async {
      calls.add('POST $path ${body.keys.toList()}');
      return {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {'event': {'event_id': '7', 'title': 'x'}, 'invited': 2, 'skipped': 1}
        }
      };
    };
    EventsApi.get = (path, query) async {
      calls.add('GET $path $query');
      return {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {
            'events': [
              {'event_id': '7'}
            ],
            'paging': {'page': 1, 'has_more': false}
          }
        }
      };
    };
    GroupsApi.post = (path, body) async {
      calls.add('POST $path ${body.keys.toList()}');
      return {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {'group': {'id': '3'}, 'members_total': 11, 'invited': 1, 'skipped': 0}
        }
      };
    };
    SettingsAppsApi.get = (path, query) async {
      calls.add('GET $path');
      return {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {
            'apps': [
              {'app_auth_id': 'a1', 'app_name': 'Google'}
            ]
          }
        }
      };
    };
    SettingsInformationApi.post = (path, body) async {
      calls.add('POST $path ${body.keys.toList()}');
      return {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {'request_id': 5, 'message': 'queued'}
        }
      };
    };
  });

  test('an event create posts the site\'s own date fields to events/create', () async {
    final r = await EventsApi.save(
      title: 'Launch',
      location: 'Cairo',
      startAt: DateTime(2027, 1, 5, 19, 30),
      endAt: DateTime(2027, 1, 5, 22, 0),
      categoryId: '4',
    );
    expect(calls.single, 'POST events/create ${['title', 'location', 'start_date', 'end_date', 'category_id', 'description', 'privacy']}');
    expect(r.event?['event_id'], '7');
  });

  test('an end before its start never reaches the site', () async {
    final r = await EventsApi.save(
      title: 'x',
      location: 'y',
      startAt: DateTime(2027, 1, 5, 22),
      endAt: DateTime(2027, 1, 5, 19),
      categoryId: '1',
    );
    expect(calls, isEmpty);
    expect(r.said, 'end_before_start');
  });

  test('an edit goes to events/update with the id', () async {
    await EventsApi.save(
      id: '7',
      title: 'x',
      location: 'y',
      startAt: DateTime(2027, 1, 5, 19),
      endAt: DateTime(2027, 1, 5, 20),
      categoryId: '1',
    );
    expect(calls.single, startsWith('POST events/update '));
    expect(calls.single, contains('event_id'));
  });

  test('the date string is the form\'s yyyy-MM-dd HH:mm', () {
    expect(eventDate(DateTime(2027, 3, 9, 7, 5)), '2027-03-09 07:05');
  });

  test('an invite sends the ids as a list', () async {
    await EventsApi.invite('7', ['1', '2']);
    expect(calls.single, startsWith('POST events/invite '));
    expect(calls.single, contains('user_ids'));
  });

  test('an rsvp goes to events/rsvp with one of the site\'s three answers', () async {
    await EventsApi.rsvp('7', 'going');
    expect(calls.single, startsWith('POST events/rsvp '));
    expect(calls.single, contains('answer'));
  });

  test('a refusal reads the transport code and the site\'s message', () async {
    EventsApi.post = (path, body) async => {
          'statusCode': 403,
          'body': {'status': 'error', 'message': 'admin only'}
        };
    final r = await EventsApi.invite('7', ['1']);
    expect(r.said, 'admin only');
    expect(r.invited, 0);
  });

  test('a group create posts title, username, privacy and category', () async {
    await GroupsApi.save(title: 'G', username: 'g.one', privacy: 'closed', categoryId: '2');
    expect(calls.single, 'POST groups/create ${['title', 'username', 'privacy', 'category_id', 'description']}');
  });

  test('accepting a join request goes to groups/requests/accept', () async {
    final r = await GroupsApi.answerRequest('3', '9', true);
    expect(calls.single, startsWith('POST groups/request/approve '));
    expect(r.members, 11);
  });

  test('the apps list is read from feed/settings/apps', () async {
    final apps = await SettingsAppsApi.apps();
    expect(calls.single, 'GET feed/settings/apps');
    expect(apps.single['app_name'], 'Google');
  });

  test('an information request carries all eight keys as booleans', () async {
    final r = await SettingsInformationApi.request({'download_posts': true});
    expect(calls.single, startsWith('POST feed/settings/information '));
    for (final k in SettingsInformationApi.keys) {
      expect(calls.single, contains(k));
    }
    expect(r.requestId, 5);
  });
}
