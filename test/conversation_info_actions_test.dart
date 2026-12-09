import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/screens/conversation_info/conversation_info_screen.dart';
import 'package:alsrori_app/screens/feed/profile_screen.dart'
    show profileBlockApi;
import 'package:alsrori_app/utilities/profile_about.dart';

final _group = <String, dynamic>{
  'conversation_id': '77',
  'name': 'Team chat',
  'multiple_recipients': '1',
  'picture': '',
  'user_id': '5',
};

final _direct = <String, dynamic>{
  'conversation_id': '88',
  'name': 'Sara',
  'multiple_recipients': '0',
  'picture': '',
  'user_id': '9',
};

class _R extends RootStackRouter {
  final Map<String, dynamic> conversation;
  _R(this.conversation);
  @override
  RouteType get defaultRouteType => const RouteType.material();
  @override
  List<AutoRoute> get routes => [
        AutoRoute(
            page: PageInfo('InfoRoute',
                builder: (_) =>
                    ConversationInfoScreen(conversation: conversation)),
            initial: true),
        AutoRoute(
            page: PageInfo('RootRoute',
                builder: (_) => const Scaffold(body: Text('root')))),
      ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Map<String, dynamic>> calls;

  setUp(() {
    calls = [];
    profileAboutApi = (path, {query}) async => {
          'statusCode': 200,
          'body': {'status': 'success', 'data': <String, dynamic>{}},
        };
    chatActionsApi = (endpoint, {method = 'GET', body}) async {
      calls.add({'endpoint': endpoint, 'method': method, 'body': body});
      return {
        'statusCode': 200,
        'body': {'status': 'success'},
      };
    };
  });

  tearDown(() {
    chatActionsApi = (e, {method = 'GET', body}) =>
        throw StateError('chatActionsApi must be stubbed in tests');
    profileBlockApi = (id) async => false;
    profileAboutApi = (path, {query}) async =>
        throw StateError('profileAboutApi must be stubbed in tests');
  });

  Future<void> open(WidgetTester t, Map<String, dynamic> conv) async {
    await mockNetworkImagesFor(() async {
      final r = _R(conv);
      await t.pumpWidget(
          ProviderScope(child: MaterialApp.router(routerConfig: r.config())));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    });
  }

  testWidgets('leaving a group posts the conversation id to the leave action',
      (t) async {
    await open(t, _group);
    await t.tap(find.text('Leave Group'));
    await t.pumpAndSettle();
    await t.tap(find.text('Leave'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));

    expect(calls.length, 1);
    expect(calls.single['endpoint'], 'chat/actions/leave');
    expect(calls.single['method'], 'POST');
    expect((calls.single['body'] as Map)['conversation_id'], '77');
  });

  testWidgets(
      'deleting a chat asks first and then calls the delete route with the id',
      (t) async {
    await open(t, _direct);
    await t.tap(find.text('Delete Chat'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));

    expect(calls.length, 1);
    expect('${calls.single['endpoint']}', 'chat/conversation/88');
    expect(calls.single['method'], 'DELETE');
  });

  testWidgets('cancelling the delete dialog sends nothing', (t) async {
    await open(t, _direct);
    await t.tap(find.text('Delete Chat'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(calls, isEmpty);
  });

  testWidgets('a direct chat offers block, not leave', (t) async {
    await open(t, _direct);
    expect(find.text('Block User'), findsOneWidget);
    expect(find.text('Leave Group'), findsNothing);
  });

  testWidgets('a refusal shows the site message', (t) async {
    chatActionsApi = (endpoint, {method = 'GET', body}) async => {
          'statusCode': 403,
          'body': {
            'status': 'error',
            'message': 'You are not allowed to leave'
          },
        };
    await open(t, _group);
    await t.tap(find.text('Leave Group'));
    await t.pumpAndSettle();
    await t.tap(find.text('Leave'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('You are not allowed to leave'), findsOneWidget);
  });

  testWidgets('cancelling the leave dialog sends nothing', (t) async {
    await open(t, _group);
    await t.tap(find.text('Leave Group'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel').last);
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(calls, isEmpty);
    expect(find.text('Leave Group'), findsOneWidget,
        reason: 'still on the info screen');
  });

  testWidgets('cancelling the block dialog sends nothing', (t) async {
    var blocked = 0;
    profileBlockApi = (id) async {
      blocked++;
      return true;
    };
    await open(t, _direct);
    await t.tap(find.text('Block User'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel').last);
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(blocked, 0);
    expect(calls, isEmpty);
  });

  testWidgets('groups do not offer delete, direct chats do', (t) async {
    await open(t, _group);
    expect(find.text('Delete Chat'), findsNothing,
        reason: 'delete is 1:1 only');
    await open(t, _direct);
    expect(find.text('Delete Chat'), findsOneWidget);
  });

  testWidgets('the delete confirm says it is permanent', (t) async {
    await open(t, _direct);
    await t.tap(find.text('Delete Chat'));
    await t.pumpAndSettle();
    expect(find.textContaining('cannot be undone'), findsOneWidget);
    await t.tap(find.text('Cancel').last);
    await t.pumpAndSettle();
    expect(calls, isEmpty);
  });

  testWidgets('choosing a colour posts it to the colour action', (t) async {
    await open(t, _group);
    await t.tap(find.text('Chat Colour'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey<String>('chat-color-#0e71ea')));
    await t.pumpAndSettle();
    expect(calls.length, 1);
    expect(calls.single['endpoint'], 'chat/actions/color');
    expect(calls.single['method'], 'POST');
    expect((calls.single['body'] as Map)['conversation_id'], '77');
    expect((calls.single['body'] as Map)['color'], '#0e71ea');
  });

  testWidgets('the colour picker only offers the 25 site colours', (t) async {
    await open(t, _direct);
    await t.tap(find.text('Chat Colour'));
    await t.pumpAndSettle();
    for (final color in conversationColors) {
      expect(find.byKey(ValueKey<String>('chat-color-$color')), findsOneWidget);
    }
    expect(conversationColors.length, 25);
  });

  testWidgets(
      'a colour refusal shows the site message and keeps the old colour',
      (t) async {
    chatActionsApi = (endpoint, {method = 'GET', body}) async => {
          'statusCode': 400,
          'body': {'status': 'error', 'message': 'Invalid color'},
        };
    await open(t, _direct);
    await t.tap(find.text('Chat Colour'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey<String>('chat-color-#f33d4c')));
    await t.pumpAndSettle();
    expect(find.text('Invalid color'), findsOneWidget);
  });

  testWidgets('the picked colour is shown on the screen', (t) async {
    await open(t, _direct);
    await t.tap(find.text('Chat Colour'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey<String>('chat-color-#aa2294')));
    await t.pumpAndSettle();
    final appBar = t.widget<AppBar>(find.byType(AppBar).first);
    expect(appBar.backgroundColor, const Color(0xFFAA2294));
  });
}
