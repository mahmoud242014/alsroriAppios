import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/developer_api.dart';

/// The developer portal speaks the site's JSON now, so what is proven here is the reading of its
/// answers: the envelope, a 404 drawn as "not there", an empty list, and a key that arrives once.
void main() {
  Map<String, dynamic> ok(Object? data) =>
      {'statusCode': 200, 'body': {'status': 'success', 'message': '', 'data': data}};
  Map<String, dynamic> notFound() =>
      {'statusCode': 404, 'body': {'status': 'error', 'message': 'App not found'}};

  tearDown(() => developerCall = (endpoint, body) async => ok(const []));

  test('the app list reads the site fields and survives one that is missing', () async {
    developerCall = (endpoint, body) async => ok([
          {
            'id': 7,
            'name': 'Alsrori Bot',
            'description': 'Posts to the wall',
            'domain': 'example.test',
            'category_name': 'Messaging',
            'key_last4': '9f2c',
          },
          {'id': 8},
        ]);
    final apps = await const DeveloperApi().apps();
    expect(apps, hasLength(2));
    expect(apps.first.id, '7');
    expect(apps.first.name, 'Alsrori Bot');
    expect(apps.first.keyLast4, '9f2c');
    expect(apps.first.category, 'Messaging');
    expect(apps.first.domain, 'example.test');
    expect(apps.last.name, isEmpty, reason: 'a row without a name is drawn as untitled, not dropped');
  });

  test('an empty list is an answer, not an error', () async {
    developerCall = (endpoint, body) async => ok(const []);
    expect(await const DeveloperApi().apps(), isEmpty);
  });

  test('a 404 is "not there", and the site words come with it', () async {
    developerCall = (endpoint, body) async => notFound();
    try {
      await const DeveloperApi().app('99');
      fail('a missing app must not come back as an app');
    } on DeveloperError catch (e) {
      expect(e.notFound, isTrue);
      expect(e.message, 'App not found');
    }
  });

  test('creating an app answers the app and the key, once', () async {
    Map<String, dynamic>? sent;
    developerCall = (endpoint, body) async {
      sent = body;
      return ok({'id': 12, 'name': 'New one', 'key': 'k' * 32, 'shown_once': true});
    };
    final made = await const DeveloperApi().create(developerAppFields(
      name: 'New one',
      description: '',
      domain: 'alsrori.com',
      redirectUrl: 'https://alsrori.com/oauth',
      icon: 'logo.webp',
      categoryId: '3',
    ));
    expect(made.app.id, '12');
    expect(made.key?.key, 'k' * 32);
    expect(sent?['name'], 'New one');
    expect(sent?['domain'], 'alsrori.com');
    expect(sent?['icon'], 'logo.webp');
    expect(sent?['category'], '3');
  });

  test('a new key is refused rather than drawn empty', () async {
    developerCall = (endpoint, body) async => ok({'id': 12});
    expect(() => const DeveloperApi().newKey('12'), throwsA(isA<DeveloperError>()));
  });

  test('an edit sends only the fields it was given', () {
    final fields = developerAppFields(
      name: 'Only the name',
      description: '',
      domain: '',
      redirectUrl: '',
      icon: '',
      categoryId: '',
      forCreate: false,
    );
    expect(fields.keys, ['name']);
  });
}
