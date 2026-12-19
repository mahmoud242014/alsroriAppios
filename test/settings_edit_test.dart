import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/screens/settings/settings_edit_screens.dart';

Map<String, dynamic> settingsFixture() => {
      'privacy': {for (final k in kPrivacySelectKeys) k: 'public'},
      'privacy_toggles': {for (final k in kPrivacyToggleKeys) k: false},
      'notifications': {for (final k in kNotificationKeys) k: false, 'email_collaborative_posts': true},
    };

void main() {
  late List<List> writes;
  setUp(() {
    writes = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
    debugSettingsReader = () async => settingsFixture();
    debugSettingsWriter = (e, b) async {
      writes.add([e, b]);
      return {'statusCode': 200, 'body': {'status': 'success', 'data': <String, dynamic>{}}};
    };
  });
  tearDown(() {
    debugSettingsReader = _origReader;
    debugSettingsWriter = _origWriter;
  });

  Future<void> pumpPrivacy(WidgetTester t) async {
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: PrivacySettingsScreen())));
    await t.pumpAndSettle();
  }

  testWidgets('privacy: save sends only the changed keys and the returned state replaces ours', (t) async {
    await pumpPrivacy(t);
    expect(find.byKey(const Key('privacy_save')), findsOneWidget);
    /* change one select and one toggle */
    await t.tap(find.byKey(const Key('psel_dd_user_privacy_chat')));
    await t.pumpAndSettle();
    await t.tap(find.text('Only me').last);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byKey(const Key('ptog_user_chat_enabled')), 200, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('ptog_user_chat_enabled')));
    await t.pumpAndSettle();
    debugSettingsWriter = (e, b) async {
      writes.add([e, b]);
      /* the server answers the full final state, including a correction */
      return {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {'user_privacy_chat': 'friends', 'user_chat_enabled': true}
        }
      };
    };
    await t.tap(find.byKey(const Key('privacy_save')));
    await t.pumpAndSettle();
    expect(writes.length, 1);
    expect(writes[0][0], 'feed/settings/privacy');
    expect(writes[0][1], {'user_privacy_chat': 'me', 'user_chat_enabled': true});
    /* the server-corrected value (friends, not the me we sent) is what the UI keeps */
    await t.scrollUntilVisible(find.byKey(const Key('psel_user_privacy_chat')), -200, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    final dd = t.widget<DropdownButton<String>>(find.byKey(const Key('psel_dd_user_privacy_chat')));
    expect(dd.value, 'friends');
    /* save disabled again once clean */
    expect(t.widget<FilledButton>(find.byKey(const Key('privacy_save'))).onPressed, isNull);
  });

  testWidgets('privacy: a refused save keeps the edits and sends nothing again by itself', (t) async {
    await pumpPrivacy(t);
    await t.scrollUntilVisible(find.byKey(const Key('ptog_user_incognito_enabled')), 200, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('ptog_user_incognito_enabled')));
    await t.pumpAndSettle();
    debugSettingsWriter = (e, b) async {
      writes.add([e, b]);
      return {'statusCode': 403, 'body': {'status': 'error', 'message': 'demo account'}};
    };
    await t.tap(find.byKey(const Key('privacy_save')));
    await t.pumpAndSettle();
    expect(find.text('demo account'), findsOneWidget);
    expect(writes.length, 1);
    await t.pump(const Duration(seconds: 2));
    expect(writes.length, 1); /* never auto-resent */
    expect(t.widget<Switch>(find.descendant(of: find.byKey(const Key('ptog_user_incognito_enabled')), matching: find.byType(Switch))).value, isTrue);
  });

  testWidgets('privacy: an unknown outcome says not confirmed with a manual retry', (t) async {
    await pumpPrivacy(t);
    await t.scrollUntilVisible(find.byKey(const Key('ptog_user_tips_enabled')), 200, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('ptog_user_tips_enabled')));
    await t.pumpAndSettle();
    debugSettingsWriter = (e, b) async {
      writes.add([e, b]);
      return {'statusCode': 500, 'body': {}};
    };
    await t.tap(find.byKey(const Key('privacy_save')));
    await t.pumpAndSettle();
    expect(find.text('Not confirmed. Check before trying again.'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(writes.length, 1);
    await t.tap(find.text('Retry'));
    await t.pumpAndSettle();
    expect(writes.length, 2);
  });

  testWidgets('privacy: HTTP 200 without a success status is not treated as saved', (t) async {
    await pumpPrivacy(t);
    await t.scrollUntilVisible(find.byKey(const Key('ptog_user_tips_enabled')), 200, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('ptog_user_tips_enabled')));
    await t.pumpAndSettle();
    debugSettingsWriter = (e, b) async {
      writes.add([e, b]);
      /* a 200 whose body never confirms the write */
      return {'statusCode': 200, 'body': {'status': 'error'}};
    };
    await t.tap(find.byKey(const Key('privacy_save')));
    await t.pumpAndSettle();
    expect(find.text('Saved'), findsNothing);
    expect(find.text('Not confirmed. Check before trying again.'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(writes.length, 1); /* never auto-resent */
    /* the edit is still dirty: the save button stays enabled */
    expect(t.widget<FilledButton>(find.byKey(const Key('privacy_save'))).onPressed, isNotNull);
  });

  testWidgets('privacy: load refusal and load failure states', (t) async {
    debugSettingsReader = () async => {'_unavailable': 403};
    await pumpPrivacy(t);
    expect(find.text('Not available for this account'), findsOneWidget);
    debugSettingsReader = () async => null;
    await t.pumpWidget(const SizedBox());
    await pumpPrivacy(t);
    expect(find.text('Could not load'), findsOneWidget);
    debugSettingsReader = () async => settingsFixture();
    await t.tap(find.byKey(const Key('privacy_load_retry')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('psel_user_privacy_chat')), findsOneWidget);
  });

  testWidgets('notifications: writes only dirty keys, and the collaborative switch is writable', (t) async {
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: NotificationsSettingsScreen())));
    await t.pumpAndSettle();
    /* the site's route takes this key (proven live with a no-op POST), so it is not read-only */
    final col = t.widget<SwitchListTile>(find.byKey(const Key('ntog_email_collaborative_posts')));
    expect(col.onChanged, isNotNull);
    expect(col.value, isTrue);
    await t.tap(find.byKey(const Key('ntog_email_post_likes')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('notif_save')));
    await t.pumpAndSettle();
    expect(writes.length, 1);
    expect(writes[0][0], 'feed/settings/notifications');
    expect(writes[0][1], {'email_post_likes': true});
  });

  testWidgets('notifications: the collaborative switch saves its own key', (t) async {
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: NotificationsSettingsScreen())));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('ntog_email_collaborative_posts')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('notif_save')));
    await t.pumpAndSettle();
    expect(writes.length, 1);
    expect(writes[0][1], {'email_collaborative_posts': false});
  });

  testWidgets('my settings: a newsletter change saves and survives a reopen', (t) async {
    var state = settingsFixture();
    debugSettingsReader = () async => state;
    debugSettingsWriter = (e, b) async {
      writes.add([e, b]);
      state = <String, dynamic>{
        'privacy': state['privacy'],
        'privacy_toggles': {...(state['privacy_toggles'] as Map), ...b},
        'notifications': state['notifications'],
      };
      return {'statusCode': 200, 'body': {'status': 'success', 'data': b}};
    };
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: AccountSettingsScreen()));
    await t.pumpAndSettle();
    final toggle = find.byKey(const Key('mtog_user_newsletter_enabled'));
    await t.scrollUntilVisible(toggle, 300, scrollable: find.byType(Scrollable).first);
    await t.tap(toggle);
    await t.pumpAndSettle();
    final saveBtn = find.byKey(const Key('my_settings_save'));
    await t.tap(saveBtn);
    await t.pumpAndSettle();
    expect(writes.length, 1);
    expect(writes.first[0], 'feed/settings/privacy');
    expect((writes.first[1] as Map)['user_newsletter_enabled'], true);
    /* closing and reopening the screen shows the saved value, not the one it opened with */
    await t.pumpWidget(const MaterialApp(home: SizedBox()));
    await t.pumpAndSettle();
    await t.pumpWidget(const MaterialApp(home: AccountSettingsScreen()));
    await t.pumpAndSettle();
    final again = find.byKey(const Key('mtog_user_newsletter_enabled'));
    await t.scrollUntilVisible(again, 300, scrollable: find.byType(Scrollable).first);
    expect(t.widget<SwitchListTile>(again).value, true);
  });
}

final _origReader = debugSettingsReader;
final _origWriter = debugSettingsWriter;
