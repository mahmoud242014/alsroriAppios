import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/screens/feed/profile_basic_edit_screen.dart';

class _Disk extends AssetLoader {
  const _Disk();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => Map<String, dynamic>.from(
      jsonDecode(await File('$path/${locale.languageCode}-${locale.countryCode}.json').readAsString()) as Map);
}

Map<String, dynamic> _fields() => {
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'username': {'value': 'mahmoud', 'editable': false},
          'basic': {
            'firstname': {'value': 'Mahmoud', 'editable': true, 'min': 2, 'max': 30},
            'lastname': {'value': 'Ali', 'editable': true, 'min': 2, 'max': 30},
            'gender': {'value': '1', 'enabled': true, 'options': [{'id': 1, 'name': 'Male'}, {'id': 2, 'name': 'Female'}]},
            'country': {'value': '62', 'options_from': 'GET /app/countries'},
            'birthdate': {'year': 1999, 'month': 11, 'day': 21, 'year_min': 1905, 'year_max': 2015},
            'relationship': {'value': 'single', 'options': ['single', 'married']},
            'website': {'value': 'https://example.com'},
            'biography': {'value': 'hi', 'enabled': true},
          },
          'custom_fields': [
            {'field_id': 3, 'key': 'fld_3', 'label': 'Hobby', 'type': 'textbox', 'options': null, 'mandatory': 0, 'length': 60, 'value': 'chess'},
            {'field_id': 4, 'key': 'fld_4', 'label': 'Size', 'type': 'selectbox', 'options': ['S', 'M', 'L'], 'mandatory': 1, 'value': '1'},
            {'field_id': 5, 'key': 'fld_5', 'label': 'Tags', 'type': 'multipleselectbox', 'options': ['a', 'b'], 'mandatory': 0, 'value': ['0']},
          ],
        },
      },
    };

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });
  late List<Map<String, dynamic>> sent;
  setUp(() {
    sent = [];
    profileFieldsReader = () async => _fields();
    profileCountriesReader = () async => {
          'statusCode': 200,
          'body': {'status': 'success', 'data': [{'country_id': 62, 'country_name': 'Egypt'}, {'country_id': 1, 'country_name': 'US'}]},
        };
    profileFieldsWriter = (body) async {
      sent.add(body);
      return {'statusCode': 200, 'body': {'status': 'success', 'data': {}}};
    };
  });

  Future<void> vis(WidgetTester t, Finder f, {bool up = false}) async {
    for (var i = 0; i < 24 && f.evaluate().isEmpty; i++) {
      await t.drag(find.byType(ListView), Offset(0, up ? 240 : -240));
      await t.pump();
    }
    if (f.evaluate().isNotEmpty) {
      await t.ensureVisible(f.first);
      await t.pump();
    }
  }

  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('en', 'US')],
      path: 'assets/translations',
      assetLoader: const _Disk(),
      fallbackLocale: const Locale('en', 'US'),
      startLocale: const Locale('en', 'US'),
      child: Builder(
        builder: (context) => MaterialApp(
          locale: context.locale,
          supportedLocales: context.supportedLocales,
          localizationsDelegates: context.localizationDelegates,
          home: const ProfileBasicEditScreen(),
        ),
      ),
    ));
    for (var i = 0; i < 40 && find.byKey(const ValueKey('pf-username')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    /* the country dropdown arrives on a second read and shifts the layout: wait for it */
    for (var i = 0; i < 40 && find.byKey(const ValueKey('pf-country')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
  }

  testWidgets('loads basic + custom fields and saves partial bodies', (t) async {
    await open(t);
    expect(find.byKey(const ValueKey('pf-username')), findsOneWidget);
    expect(find.text('@mahmoud'), findsOneWidget);
    expect(find.byKey(const ValueKey('pf-firstname')), findsOneWidget);
    await vis(t, find.byKey(const ValueKey('pf-fld_3')));
    expect(find.byKey(const ValueKey('pf-fld_3')), findsOneWidget);
    await vis(t, find.byKey(const ValueKey('pf-firstname')), up: true);
    await t.enterText(find.byKey(const ValueKey('pf-firstname')), 'Mahmoud2');
    await vis(t, find.byKey(const ValueKey('pf-save-basic')));
    t.widget<FilledButton>(find.byKey(const ValueKey('pf-save-basic'))).onPressed!();
    await t.pump();
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(sent.single['section'], 'basic');
    final f = sent.single['fields'] as Map;
    expect(f['firstname'], 'Mahmoud2');
    expect(f['lastname'], 'Ali');
    expect(f['gender'], '1');
    expect(f['country'], '62');
    expect(f['birth_year'], '1999');
    expect(f['birth_month'], '11');
    expect(f['birth_day'], '21');
    expect(f['relationship'], 'single');
    expect(f['website'], 'https://example.com');
    expect(f.containsKey('biography'), isFalse); // stays in the existing bio section
    expect(f.keys.any((k) => '$k'.startsWith('fld_')), isFalse);
    expect(find.text('Saved'), findsOneWidget);

    await vis(t, find.byKey(const ValueKey('pf-save-other')));
    t.widget<FilledButton>(find.byKey(const ValueKey('pf-save-other'))).onPressed!();
    await t.pump();
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(sent.length, 2);
    expect(sent[1]['section'], 'other');
    final o = sent[1]['fields'] as Map;
    expect(o.keys.every((k) => '$k'.startsWith('fld_')), isTrue);
    expect(o['fld_3'], 'chess');
    expect(o['fld_4'], '1'); // selectbox sends the option index
    expect(o['fld_5'], ['0']); // multipleselectbox sends an array of indexes
  });

  testWidgets('server validation message keeps the edits', (t) async {
    await open(t);
    profileFieldsWriter = (body) async {
      sent.add(body);
      return {'statusCode': 400, 'body': {'status': 'error', 'message': 'First name is too short'}};
    };
    await t.enterText(find.byKey(const ValueKey('pf-firstname')), 'M');
    await vis(t, find.byKey(const ValueKey('pf-save-basic')));
    t.widget<FilledButton>(find.byKey(const ValueKey('pf-save-basic'))).onPressed!();
    await t.pump();
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('First name is too short'), findsOneWidget);
    expect(find.text('Saved'), findsNothing);
    await vis(t, find.byKey(const ValueKey('pf-firstname')), up: true);
    expect(t.widget<TextField>(find.byKey(const ValueKey('pf-firstname'))).controller!.text, 'M');
  });

  testWidgets('names hidden when not editable; load failure offers retry', (t) async {
    profileFieldsReader = () async {
      final r = _fields();
      (r['body']['data']['basic'] as Map).remove('firstname');
      (r['body']['data']['basic'] as Map).remove('lastname');
      return r;
    };
    await open(t);
    expect(find.byKey(const ValueKey('pf-firstname')), findsNothing);
    await vis(t, find.byKey(const ValueKey('pf-save-basic')));
    t.widget<FilledButton>(find.byKey(const ValueKey('pf-save-basic'))).onPressed!();
    await t.pump();
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    final f = sent.single['fields'] as Map;
    expect(f.containsKey('firstname'), isFalse);
    expect(f.containsKey('lastname'), isFalse);

    profileFieldsReader = () async => {'statusCode': 500, 'body': {}};
    await t.pumpWidget(const SizedBox());
    await open(t);
    expect(find.byKey(const ValueKey('pf-retry')), findsOneWidget);
    profileFieldsReader = () async => _fields();
    await t.tap(find.byKey(const ValueKey('pf-retry')));
    for (var i = 0; i < 40 && find.byKey(const ValueKey('pf-username')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    for (var i = 0; i < 40 && find.byKey(const ValueKey('pf-country')).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    await vis(t, find.byKey(const ValueKey('pf-save-basic')));
    expect(find.byKey(const ValueKey('pf-save-basic')), findsOneWidget);
  });
}
