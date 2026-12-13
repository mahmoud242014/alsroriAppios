import 'dart:async';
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

  test('a failure carries the answer itself, cut to 500 characters on one line', () {
    final body = {'error': 'chunk rejected: max_upload_size', 'detail': 'x' * 900};
    final up = {'statusCode': 500, 'body': body};
    final raw = rawAnswer(up);
    expect(raw.startsWith('HTTP 500: '), true);
    expect(raw, contains('chunk rejected'));
    expect(raw.contains('\n'), false, reason: 'one line, so it reads in a row');
    expect(raw.length <= rawAnswerLimit + 20, true, reason: 'cut, not the whole answer');

    expect(rawAnswer({'statusCode': 500, 'body': 'Internal Server Error'}), 'HTTP 500: Internal Server Error');
    expect(rawAnswer({'statusCode': 500}), 'HTTP 500');
    expect(rawAnswer({}), '');
  });

  test('a refusal that came back as an answer shows that answer under the site\'s words', () {
    final e = const UploadRejected('the site refused this piece',
        raw: 'HTTP 200: {"callback":"modal(...)"}');
    final text = describeUploadError(e);
    expect(text.startsWith('the site refused this piece'), true);
    expect(text, contains('{"callback"'));
  });

  test('an answer that repeats the message adds nothing, so the row stays one line', () {
    expect(withAnswer('The file is too large, the limit is 8 MB',
            'HTTP 400: The file is too large, the limit is 8 MB'),
        'The file is too large, the limit is 8 MB');
    expect(withAnswer('upload failed', 'HTTP 500: <html>boom</html>'),
        'upload failed\n\nHTTP 500: <html>boom</html>');
    /* nothing to add when the answer is empty or the message inside a JSON wrapper */
    expect(withAnswer('the site did not finish the file', 'HTTP 200: {}'),
        'the site did not finish the file');
    expect(withAnswer('The file type is not valid', 'HTTP 400: {"message":"The file type is not valid"}'),
        'The file type is not valid');
  });

  test('a dropped connection has no answer to show and stays a single line', () {
    expect(describeUploadError(const UploadRejected('the connection dropped')), 'the connection dropped');
    expect(describeUploadError(TimeoutException('t', Duration(seconds: 150))), contains('150s'));
  });

  test('a 500 with a body says what the body said, in the thrown message', () async {
    final dir = Directory.systemTemp.createTempSync('chunkraw');
    final file = File('${dir.path}/clip.mp4')
      ..writeAsBytesSync(List<int>.filled(2048, 3));
    Object? thrown;
    try {
      await uploadChunked(
        file: file,
        type: 'reel',
        chunkSize: 1024,
        attempts: 1,
        /* a body the app has no key for: the words are the site's own, and the whole answer
           travels under them */
        send: (b, p) async => {
          'statusCode': 500,
          'body': {'weird': 'chunk_upload_size mismatch: expected 100'}
        },
      );
    } catch (e) {
      thrown = e;
    }
    expect(thrown, isNotNull);
    expect('$thrown', contains('HTTP 500'));
    expect('$thrown', contains('chunk_upload_size mismatch'));
    dir.deleteSync(recursive: true);
  });
}
