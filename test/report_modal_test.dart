import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:alsrori_app/modals/report_modal.dart';

class _Calls {
  final List<Map<String, dynamic>> all = [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => reportApi = (e, {method = 'GET', body, queryParameters}) =>
      throw StateError('reportApi must be stubbed in tests'));

  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              key: const ValueKey('open'),
              onPressed: () => showModalBottomSheet(
                context: ctx,
                isScrollControlled: true,
                builder: (_) =>
                    const ReportContentModal(id: '2', handle: 'user'),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('open')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  Future<void> pickAndSubmit(WidgetTester t) async {
    await t.tap(find.byWidgetPredicate((w) => w is DropdownButtonFormField));
    await t.pumpAndSettle();
    await t.tap(find.text('Spam').last);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), 'fake account');
    await t.tap(find.byType(ElevatedButton));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
  }

  Map<String, dynamic> cats() => {
        'statusCode': 200,
        'body': {
          'data': [
            {'category_id': '7', 'category_name': 'Spam'},
            {'category_id': '9', 'category_name': 'Abuse'},
          ]
        }
      };

  testWidgets('loads reports_categories, submits the real id/handle/category/reason', (t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final c = _Calls();
    reportApi = (e, {method = 'GET', body, queryParameters}) async {
      c.all.add({'e': e, 'm': method, 'b': body, 'q': queryParameters});
      if (e == 'app/categories') return cats();
      return {'statusCode': 200, 'body': {'message': 'Your report has been submitted'}};
    };
    await open(t);
    expect(c.all.first['e'], 'app/categories');
    expect(c.all.first['q'], {'get': 'reports_categories'});
    await pickAndSubmit(t);
    final post = c.all.last;
    expect(post['e'], 'data/report');
    expect(post['m'], 'POST');
    expect(post['b'], {'id': '2', 'handle': 'user', 'category': '7', 'reason': 'fake account'});
    expect(c.all.where((x) => x['e'] == 'data/report').length, 1, reason: 'exactly one submit');
    expect(find.byType(ReportContentModal), findsNothing, reason: 'sheet closes on success');
    expect(find.text('Your report has been submitted'), findsOneWidget);
  });

  testWidgets('server error with message: sheet stays open, message shown, no crash', (t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    reportApi = (e, {method = 'GET', body, queryParameters}) async {
      if (e == 'app/categories') return cats();
      return {'statusCode': 400, 'body': {'message': 'You have already reported this'}};
    };
    await open(t);
    await pickAndSubmit(t);
    expect(find.byType(ReportContentModal), findsOneWidget);
    expect(find.text('You have already reported this'), findsWidgets);
  });

  testWidgets('error without a message body falls back and does not throw', (t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    reportApi = (e, {method = 'GET', body, queryParameters}) async {
      if (e == 'app/categories') return cats();
      return {'statusCode': 500, 'body': null};
    };
    await open(t);
    await pickAndSubmit(t);
    expect(tester(t), isNull);
    expect(find.byType(ReportContentModal), findsOneWidget);
    expect(find.text('There is something that went wrong!'), findsWidgets);
  });

  testWidgets('categories failure: nothing can be submitted', (t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    var posts = 0;
    reportApi = (e, {method = 'GET', body, queryParameters}) async {
      if (e == 'app/categories') return {'statusCode': 500, 'body': null};
      posts++;
      return {'statusCode': 200, 'body': {}};
    };
    await open(t);
    await t.enterText(find.byType(TextFormField), 'x');
    await t.tap(find.byType(ElevatedButton));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(posts, 0, reason: 'no category selected: validator blocks the submit');
  });
}

dynamic tester(WidgetTester t) => t.takeException();
