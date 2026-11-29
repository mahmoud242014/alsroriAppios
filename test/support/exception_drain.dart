import 'package:flutter_test/flutter_test.dart';

/// Exceptions the widget tests knowingly tolerate: the avatar network image and
/// plugin channels cannot work inside flutter test. Anything else, any layout
/// overflow, and any golden mismatch must fail the test instead of being drained.
const _harmless = [
  'Future<HttpClientRequest>',
  'MissingPluginException',
  'NetworkImageLoadException',
  'HTTP request failed',
];

void drainExceptions(WidgetTester t) {
  dynamic ex;
  while ((ex = t.takeException()) != null) {
    final m = ex.toString();
    final lower = m.toLowerCase();
    if (lower.contains('overflow') || m.contains('Pixel test failed') || lower.contains('golden')) {
      fail('layout or golden failure must not be drained: $m');
    }
    if (!_harmless.any(m.contains)) {
      fail('unexpected exception drained by the test: $m');
    }
  }
}
