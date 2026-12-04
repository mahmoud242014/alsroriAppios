import 'package:alsrori_app/screens/feed/apply_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('CV: type and size checked, upload result goes into job/apply, errors shown, course has no CV', (t) async {
    await t.binding.setSurfaceSize(const Size(400, 2000));
    final uploads = <String>[];
    final applies = <Map<String, dynamic>>[];
    var pick = (path: '/x/cv.exe', name: 'cv.exe');
    var size = 100;
    var upMode = 'ok';
    cvPicker = () async => pick;
    cvSize = (p) async => size;
    cvUploader = (p, n) async {
      uploads.add(n);
      if (upMode == '400') return {'statusCode': 400, 'body': {'message': 'The file type is not valid or not supported'}};
      return {'statusCode': 200, 'body': {'data': {'cv': 'files/2026/12/a.pdf', 'size': 100}}};
    };
    applyApi = (e, b) async {
      applies.add({'endpoint': e, ...b});
      return {'statusCode': 200, 'body': {'data': {'done': true}}};
    };
    await t.pumpWidget(const MaterialApp(home: ApplyScreen(job: true, post: {'post_id': '5', 'job': {'question_1_title': 'Q', 'question_1_type': 'multiple_choice', 'question_1_options': ['A', 'B']}})));
    await t.pumpAndSettle();
    /* wrong type: not uploaded */
    await t.tap(find.byKey(const ValueKey('ap-cv')));
    await t.pumpAndSettle();
    expect(uploads, isEmpty);
    expect(find.text('The file type is not valid or not supported'), findsOneWidget);
    /* too big: not uploaded */
    pick = (path: '/x/cv.pdf', name: 'cv.pdf');
    size = 6 * 1024 * 1024;
    await t.tap(find.byKey(const ValueKey('ap-cv')));
    await t.pumpAndSettle();
    expect(uploads, isEmpty);
    /* server 400 shown, no cv attached */
    size = 100;
    upMode = '400';
    await t.tap(find.byKey(const ValueKey('ap-cv')));
    await t.pumpAndSettle();
    expect(uploads.length, 1);
    expect(find.byKey(const ValueKey('ap-cv-name')), findsNothing);
    /* success */
    upMode = 'ok';
    await t.tap(find.byKey(const ValueKey('ap-cv')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('ap-cv-name')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('ap-q1-1')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const ValueKey('ap-submit')));
    await t.tap(find.byKey(const ValueKey('ap-submit')));
    await t.pumpAndSettle();
    expect(applies.length, 1);
    expect(applies[0]['endpoint'], 'feed/job/apply');
    expect(applies[0]['cv'], 'files/2026/12/a.pdf');
    expect(applies[0]['question_1_answer'], '1');
    expect(applies[0]['post_id'], '5');
    /* course form: no CV button */
    await t.pumpWidget(const MaterialApp(home: ApplyScreen(job: false, post: {'post_id': '6'})));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('ap-cv')), findsNothing);
  });
}
