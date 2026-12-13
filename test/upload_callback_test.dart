import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/chunk_upload.dart';

/// The site's upload handler refuses with HTTP 200 and a modal callback in the body, not with an
/// error status. A piece refused that way must never count as uploaded.
void main() {
  test('the site\'s callback refusal is read as a refusal, with its own reason', () {
    final up = {
      'statusCode': 200,
      'body': {
        'callback':
            "modal('#modal-error', {title: 'Error', message: 'Something wrong with upload! Is &quot;upload_max_filesize&quot; set correctly?'})"
      }
    };
    final said = siteCallbackRefusal(up);
    expect(said, contains('upload_max_filesize'));
    expect(said, contains('Something wrong with upload!'));
  });

  test('a plain success answer is not mistaken for a refusal', () {
    expect(siteCallbackRefusal({'statusCode': 200, 'body': {'data': 'photos/x.jpg'}}), '');
    expect(siteCallbackRefusal({'statusCode': 200, 'body': {}}), '');
    expect(siteCallbackRefusal({'statusCode': 200}), '');
  });

  test('a refused piece stops the upload and surfaces the site\'s words', () async {
    final dir = Directory.systemTemp.createTempSync('chunk');
    final file = File('${dir.path}/clip.mp4')..writeAsBytesSync(List<int>.filled(3 * 1024 * 1024, 7));
    var sent = 0;
    Object? thrown;
    try {
      await uploadChunked(
        file: file,
        type: 'reel',
        chunkSize: 1024 * 1024,
        send: (body, path) async {
          sent++;
          if (sent == 2) {
            return {
              'statusCode': 200,
              'body': {
                'callback':
                    "modal('#modal-error', {title: 'Error', message: 'Something wrong with upload! Is &quot;upload_max_filesize&quot; set correctly?'})"
              }
            };
          }
          return {
            'statusCode': 200,
            'body': {'data': sent == 3 ? 'photos/clip.mp4' : ''}
          };
        },
      );
    } catch (e) {
      thrown = e;
    }
    expect(thrown, isNotNull, reason: 'a refused piece is a failed upload');
    expect('$thrown', contains('upload_max_filesize'));
    expect(sent, 2, reason: 'it stops at the refused piece instead of finishing the file');
    dir.deleteSync(recursive: true);
  });
}
