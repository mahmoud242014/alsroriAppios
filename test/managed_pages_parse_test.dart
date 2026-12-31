import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/managed_pages.dart';

/// What the site actually answers for a page, and how the app reads it into an identity.
void main() {
  tearDown(() {
    managedPagesRequest = () => throw StateError('no request expected');
  });

  test('the page picture is the site\'s own URL, taken as it comes', () async {
    /* the shape GET feed/directory?type=pages answered on 2026-12-31 for the Alsrori page */
    const url =
        'https://pub-f9bde456413e4ec4b6452a31dbb0f952.r2.dev/uploads/photos/2026/09/sngine_9eeee6fa8cafe21c2486a26752ee2f82.webp';
    managedPagesRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': [
              {'page_id': '1', 'page_name': 'Alsrori', 'page_picture': url, 'page_verified': '1'}
            ]
          }
        };
    final pages = await loadManagedPages();
    expect(pages, hasLength(1));
    expect(pages.single.id, '1');
    expect(pages.single.name, 'Alsrori');
    expect(pages.single.picture, url, reason: 'a full URL is passed through untouched');
  });

  test('a bare path becomes an address, so an avatar never gets a hostless string', () async {
    managedPagesRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': [
              {'page_id': '2', 'page_name': 'Store', 'picture': 'photos/2026/12/logo.jpg'}
            ]
          }
        };
    final pages = await loadManagedPages();
    expect(pages.single.picture, startsWith('http'), reason: 'resolved against the site');
    expect(pages.single.picture, endsWith('photos/2026/12/logo.jpg'));
  });

  test('the manage view naming the picture differently is still read', () async {
    managedPagesRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': [
              {'page_id': '3', 'page_title': 'Title only', 'page_picture_thumb': 'https://cdn.example/x.jpg'}
            ]
          }
        };
    final pages = await loadManagedPages();
    expect(pages.single.name, 'Title only');
    expect(pages.single.picture, 'https://cdn.example/x.jpg');
  });

  test('no page and page zero are never an identity', () async {
    managedPagesRequest = () async => {
          'statusCode': 200,
          'body': {
            'status': 'success',
            'data': [
              {'page_id': '0', 'page_name': 'None'},
              {'page_name': 'No id'},
            ]
          }
        };
    expect(await loadManagedPages(), isEmpty);
  });
}
