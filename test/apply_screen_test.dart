import 'package:alsrori_app/screens/feed/apply_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _open(WidgetTester t, Map<String, dynamic> job, {bool isJob = true}) async {
  await t.binding.setSurfaceSize(const Size(400, 1400));
  await t.pumpWidget(MaterialApp(home: ApplyScreen(job: isJob, post: {'post_id': '1', 'job': job})));
  await t.pumpAndSettle();
}

void main() {
  /* a question the app cannot draw as a choice is answered in words, and the form still submits:
     blocking it sent the person to the website to finish applying */
  testWidgets('a question type the app does not draw is answered in words', (t) async {
    await _open(t, {'question_1_title': 'Q?', 'question_1_type': 'weird'});
    expect(find.text('Q?'), findsOneWidget);
    final b = t.widget<FilledButton>(find.byKey(const ValueKey('ap-submit')));
    expect(b.onPressed, isNotNull, reason: 'the form is answerable in the app');
  });
  testWidgets('multiple choice without options is answered in words, not blocked', (t) async {
    await _open(t, {'question_1_title': 'Q?', 'question_1_type': 'multiple_choice'});
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('ap-submit'))).onPressed, isNotNull);
  });
  testWidgets('multiple choice from serializer options renders and enables', (t) async {
    await _open(t, {'question_1_title': 'Q?', 'question_1_type': 'multiple_choice', 'question_1_options': ['A', 'B']});
    expect(find.text('A'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('ap-submit'))).onPressed, isNotNull);
  });
  testWidgets('multiple choice from raw choices string renders', (t) async {
    await _open(t, {'question_1_title': 'Q?', 'question_1_type': 'multiple_choice', 'question_1_choices': 'X\nY'});
    expect(find.text('X'), findsOneWidget);
  });
  testWidgets('course form has no job questions and is enabled', (t) async {
    await _open(t, {}, isJob: false);
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('ap-submit'))).onPressed, isNotNull);
  });
}
