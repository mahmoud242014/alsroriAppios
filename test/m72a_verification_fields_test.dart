import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart' show Localization;
import 'package:easy_localization/src/translations.dart' show Translations;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/settings/verification_screen.dart';

/* The site returns data.fields as objects ({name, required, kind}), not as names. The screen used
   to test fields.contains("message"), which never matched, so the form rendered with no message box
   and no document rows and the POST went out nearly empty. These tests feed the site's exact GET
   body and prove the form appears and the POST carries the uploaded strings. Nothing is uploaded
   and nothing is sent: the API and the picker are both stubbed here. */

void _load() {
  final map = jsonDecode(File('assets/translations/en-US.json').readAsStringSync())
      as Map<String, dynamic>;
  Localization.load(const Locale('en', 'US'), translations: Translations(map));
}

Map<String, dynamic> _get({
  bool docsRequired = true,
  String status = 'request',
  bool canSubmit = true,
  List<Map<String, dynamic>>? fields,
}) =>
    {
      'statusCode': 200,
      'body': {
        'status': 'success',
        'data': {
          'type': 'user',
          'status': status,
          'can_submit': canSubmit,
          'docs_required': docsRequired,
          'allowed_types': ['user', 'page'],
          'fields': fields ??
              [
                {'name': 'message', 'required': true, 'kind': 'text'},
                {'name': 'photo', 'required': true, 'kind': 'image'},
                {'name': 'passport', 'required': true, 'kind': 'image'},
              ],
          'last_request_time': null,
        },
      },
    };

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    _load();
  });

  testWidgets('the site field objects render the message box and both document rows', (t) async {
    verificationApi = (endpoint, {method = 'GET', body, query}) async => _get();
    verificationPickUpload = (context, setUploading) async =>
        'https://alsrori.com/content/uploads/photos/doc.jpg';
    await t.pumpWidget(const MaterialApp(home: VerificationScreen()));
    await t.pumpAndSettle();

    expect(find.byKey(const ValueKey('vf-msg')), findsOneWidget, reason: 'message box');
    expect(find.byKey(const ValueKey('vf-photo')), findsOneWidget, reason: 'photo row');
    expect(find.byKey(const ValueKey('vf-passport')), findsOneWidget, reason: 'passport row');
    expect(find.byKey(const ValueKey('vf-submit')), findsOneWidget, reason: 'submit');
  });

  testWidgets('with docs not required only the message box shows and the POST leaves the docs out',
      (t) async {
    Map<String, dynamic>? posted;
    verificationApi = (endpoint, {method = 'GET', body, query}) async {
      if (method == 'POST') {
        posted = body;
        return {
          'statusCode': 200,
          'body': {'status': 'success', 'data': {}}
        };
      }
      return _get(
        docsRequired: false,
        fields: [
          {'name': 'message', 'required': true, 'kind': 'text'}
        ],
      );
    };
    verificationPickUpload = (context, setUploading) async => null;
    await t.pumpWidget(const MaterialApp(home: VerificationScreen()));
    await t.pumpAndSettle();

    expect(find.byKey(const ValueKey('vf-photo')), findsNothing);
    expect(find.byKey(const ValueKey('vf-passport')), findsNothing);
    await t.enterText(find.byKey(const ValueKey('vf-msg')), 'please verify me');
    await t.tap(find.byKey(const ValueKey('vf-submit')));
    await t.pumpAndSettle();

    expect(posted, isNotNull);
    expect(posted!['message'], 'please verify me');
    expect(posted!.containsKey('photo'), isFalse, reason: 'docs not listed, so not sent');
    expect(posted!.containsKey('passport'), isFalse);
  });

  testWidgets('the POST carries the uploaded document strings and one reused event id', (t) async {
    final posts = <Map<String, dynamic>>[];
    verificationApi = (endpoint, {method = 'GET', body, query}) async {
      if (method == 'POST') {
        posts.add(Map<String, dynamic>.from(body!));
        return {
          'statusCode': 500,
          'body': {'message': 'boom'}
        };
      }
      return _get();
    };
    verificationPickUpload = (context, setUploading) async =>
        'https://alsrori.com/content/uploads/photos/doc.jpg';
    await t.pumpWidget(const MaterialApp(home: VerificationScreen()));
    await t.pumpAndSettle();

    await t.enterText(find.byKey(const ValueKey('vf-msg')), 'hello');
    await t.tap(find.byKey(const ValueKey('vf-photo')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('vf-passport')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('vf-submit')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('vf-submit')));
    await t.pumpAndSettle();

    expect(posts.length, 2, reason: 'an unknown answer is re-read, not re-sent blindly... this one retries by tap');
    expect(posts.first['photo'], 'https://alsrori.com/content/uploads/photos/doc.jpg');
    expect(posts.first['passport'], 'https://alsrori.com/content/uploads/photos/doc.jpg');
    expect(posts.first['event_id'], isNotNull);
    expect(posts.last['event_id'], posts.first['event_id'], reason: 'same id on retry');
  });
}
