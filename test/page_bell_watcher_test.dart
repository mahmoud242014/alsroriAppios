import 'package:alsrori_app/utilities/page_unread.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the page bell reads again only while a page speaks', (tester) async {
    var reads = 0;
    var asPage = true;
    final watcher = PageBellWatcher(
      speakingAsPage: () => asPage,
      readAgain: () => reads++,
    );

    await tester.pump(kPageBellEvery);
    expect(reads, 1, reason: 'the first tick reads the page count again');

    await tester.pump(kPageBellEvery);
    expect(reads, 2, reason: 'and keeps reading while the page speaks');

    asPage = false;
    await tester.pump(kPageBellEvery * 2);
    expect(reads, 2,
        reason: 'the person badge rides on the user payload the heartbeat already refreshes');

    asPage = true;
    await tester.pump(kPageBellEvery);
    expect(reads, 3, reason: 'switching back to the page reads it again');

    watcher.dispose();
    await tester.pump(kPageBellEvery * 3);
    expect(reads, 3, reason: 'a disposed watcher asks nothing');
  });

  test('the page bell is read often enough to ring, and not on every frame', () {
    expect(kPageBellEvery.inSeconds, greaterThanOrEqualTo(5));
    expect(kPageBellEvery.inSeconds, lessThanOrEqualTo(30));
  });
}
