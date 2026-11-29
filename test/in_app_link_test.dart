import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/widgets/in_app_link.dart';

void main() {
  test('only http(s) links with a host load in the in-app viewer', () {
    expect(isWebTarget('https://example.com/a'), true);
    expect(isWebTarget('http://example.com'), true);
    expect(isWebTarget('javascript:alert(1)'), false);
    expect(isWebTarget('intent://x'), false);
    expect(isWebTarget('file:///etc/passwd'), false);
    expect(isWebTarget('https://'), false);
    expect(isWebTarget(''), false);
  });
  test('no context or bad target returns false without navigating', () async {
    expect(await openInApp(null, 'https://example.com'), false);
  });
}
