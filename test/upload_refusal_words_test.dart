import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/chunk_upload.dart';

/// The handler answers "Invalid file name" when a field of the upload contract is missing. The app
/// sends all five, so that answer is the site's, not a missing field in the request: the row has to
/// say so instead of leaving the person thinking their file is bad.
void main() {
  test('the misleading refusal is spelled out', () {
    final said = clarifyUploadRefusal('Invalid file name');
    expect(said, contains('upload contract'));
    expect(said, contains('guid'));
  });

  test('any other refusal is passed through untouched', () {
    expect(clarifyUploadRefusal('The file type is not valid or not supported'),
        'The file type is not valid or not supported');
  });
}
