import 'dart:convert';

import 'package:alsrori_app/screens/feed/job_write_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Editing a job from the listing: the form opens prefilled from the row's own `job` object and
/// saves through feed/job/edit with the post id. Publishing still goes to feed/job/publish.
const _job = {
  'title': 'مهندس شبكات',
  'location': 'القاهرة',
  'category': 7,
  'type': 'full_time',
  'pay_salary_per': 'per_month',
  'salary_minimum': '9000',
  'salary_maximum': '15000',
  'salary_minimum_currency': {'id': 2, 'code': 'EGP'},
  'description': 'مطلوب مهندس شبكات بخبرة سنتين على الأقل للعمل في القاهرة.',
  'cover_image': 'files/2026/12/cover.jpg',
};

void main() {
  testWidgets('the edit form is prefilled and saves to feed/job/edit with the id',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.binding.setSurfaceSize(const Size(400, 1600));
    final calls = <String>[];
    final client = MockClient((r) async {
      calls.add('${r.method} ${r.url.path} ${r.body}');
      return http.Response(jsonEncode({'status': 'success', 'data': {'post_id': 55}}), 200);
    });

    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(
        home: JobWriteScreen(
          categories: const [
            {'id': 7, 'name': 'Engineering'}
          ],
          currencies: const [
            {'id': 2, 'code': 'EGP'}
          ],
          existing: _job,
          postId: '55',
        ),
      ));
      await t.pumpAndSettle();

      /* prefilled from the row, not empty */
      final title = t.widget<TextField>(find.byKey(const ValueKey('jw-title')));
      expect(title.controller!.text, 'مهندس شبكات');
      final min = t.widget<TextField>(find.byKey(const ValueKey('jw-min')));
      expect(min.controller!.text, '9000');

      await t.ensureVisible(find.byKey(const ValueKey('jw-submit')));
      await t.tap(find.byKey(const ValueKey('jw-submit')));
      await t.pumpAndSettle(const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    }, () => client);

    expect(calls.length, 1, reason: 'one save call');
    expect(calls.single.contains('feed/job/edit'), isTrue,
        reason: 'an edit must not create a second job');
    expect(calls.single.contains('"id":"55"'), isTrue,
        reason: 'the post id says which job is being changed');
    expect(calls.single.contains('"title":"مهندس شبكات"'), isTrue);
  });

  testWidgets('publishing a new job still goes to feed/job/publish without an id',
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
        home: JobWriteScreen(
          categories: const [
            {'id': 7, 'name': 'Engineering'}
          ],
          currencies: const [
            {'id': 2, 'code': 'EGP'}
          ],
          existing: _job,
        ),
      ));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const ValueKey('jw-submit')));
      await t.tap(find.byKey(const ValueKey('jw-submit')));
      await t.pumpAndSettle(const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    }, () => client);

    expect(calls.single.contains('feed/job/publish'), isTrue);
    expect(calls.single.contains('"id"'), isFalse,
        reason: 'a new job carries no id');
  });

  testWidgets('the edit body carries exactly the fields the route documents', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.binding.setSurfaceSize(const Size(400, 1600));
    final bodies = <String>[];
    final client = MockClient((r) async {
      bodies.add(r.body);
      return http.Response(jsonEncode({'status': 'success', 'message': 'Job updated', 'data': {'post_id': '55'}}), 200);
    });

    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(
        home: JobWriteScreen(
          categories: const [
            {'id': 7, 'name': 'Engineering'}
          ],
          currencies: const [
            {'id': 2, 'code': 'EGP'}
          ],
          existing: _job,
          postId: '55',
        ),
      ));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const ValueKey('jw-submit')));
      await t.tap(find.byKey(const ValueKey('jw-submit')));
      await t.pumpAndSettle(const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    }, () => client);

    final body = Map<String, dynamic>.from(jsonDecode(bodies.single) as Map);
    expect(body.keys.toSet(), {
      'id',
      'title',
      'location',
      'salary_minimum',
      'salary_minimum_currency',
      'salary_maximum',
      'salary_maximum_currency',
      'pay_salary_per',
      'type',
      'category',
      'description',
      'cover_image',
    }, reason: 'the route refuses nothing here and ignores nothing: an extra key is drift');
  });

  testWidgets('the applicant questions the row carries are shown and sent back', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.binding.setSurfaceSize(const Size(400, 1600));
    final bodies = <String>[];
    final client = MockClient((r) async {
      bodies.add(r.body);
      return http.Response(jsonEncode({'status': 'success'}), 200);
    });

    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(
        home: JobWriteScreen(
          categories: const [
            {'id': 7, 'name': 'Engineering'}
          ],
          currencies: const [
            {'id': 2, 'code': 'EGP'}
          ],
          existing: {
            ..._job,
            'question_1_title': 'كم سنة خبرة؟',
            'question_1_type': 'free_text',
          },
          postId: '55',
        ),
      ));
      await t.pumpAndSettle();
      final q = t.widget<TextField>(find.byKey(const ValueKey('jw-q1')));
      expect(q.controller!.text, 'كم سنة خبرة؟',
          reason: 'an edit shows the question instead of a blank box');

      await t.ensureVisible(find.byKey(const ValueKey('jw-submit')));
      await t.tap(find.byKey(const ValueKey('jw-submit')));
      await t.pumpAndSettle(const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    }, () => client);

    final body = Map<String, dynamic>.from(jsonDecode(bodies.single) as Map);
    expect(body['question_1_title'], 'كم سنة خبرة؟');
    expect(body['question_1_type'], 'free_text');
    expect(body.containsKey('question_2_title'), isFalse,
        reason: 'a question that is not there is not sent as empty');
  });
}
