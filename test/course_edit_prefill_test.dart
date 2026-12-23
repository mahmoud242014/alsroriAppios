import 'dart:convert';

import 'package:alsrori_app/screens/feed/course_write_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Editing a course from the listing: prefilled from the row's own `course` object, saved through
/// feed/course/edit with the post id.
const _course = {
  'title': 'دورة شبكات',
  'location': 'أونلاين',
  'fees': '750',
  'fees_currency': {'id': 2, 'code': 'EGP'},
  'start_date': '2027-01-05 10:00:00',
  'end_date': '2027-02-05 10:00:00',
  'category': 7,
  'description': 'دورة شبكات من الصفر للاحتراف، عشر محاضرات وتمارين عملية كل أسبوع.',
  'cover_image': 'files/2026/12/cover.jpg',
};

void main() {
  testWidgets('the course edit form is prefilled and saves to feed/course/edit',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.binding.setSurfaceSize(const Size(400, 1600));
    final calls = <String>[];
    final client = MockClient((r) async {
      calls.add('${r.method} ${r.url.path} ${r.body}');
      return http.Response(jsonEncode({'status': 'success'}), 200);
    });

    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(
        home: CourseWriteScreen(
          categories: const [
            {'id': 7, 'name': 'Tech'}
          ],
          currencies: const [
            {'id': 2, 'code': 'EGP'}
          ],
          existing: _course,
          postId: '88',
        ),
      ));
      await t.pumpAndSettle();

      final title = t.widget<TextField>(find.byKey(const ValueKey('cw-title')));
      expect(title.controller!.text, 'دورة شبكات');
      final fees = t.widget<TextField>(find.byKey(const ValueKey('cw-fees')));
      expect(fees.controller!.text, '750');
      /* the dates come back as the site's own calendar days */
      expect(find.text('2027-01-05'), findsOneWidget);
      expect(find.text('2027-02-05'), findsOneWidget);

      await t.ensureVisible(find.byKey(const ValueKey('cw-submit')));
      await t.tap(find.byKey(const ValueKey('cw-submit')));
      await t.pumpAndSettle(const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    }, () => client);

    expect(calls.length, 1);
    expect(calls.single.contains('feed/course/edit'), isTrue);
    expect(calls.single.contains('"id":"88"'), isTrue);
    expect(calls.single.contains('"start_date":"2027-01-05"'), isTrue,
        reason: 'the day is sent back the way the site stores it');
  });
}
