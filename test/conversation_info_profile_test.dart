import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/screens/conversation_info/conversation_info_screen.dart';
import 'package:alsrori_app/screens/feed/profile_screen.dart'
    show profileBlockApi;
import 'package:alsrori_app/utilities/profile_about.dart';

final _direct = <String, dynamic>{
  'conversation_id': '88',
  'name': 'Sara',
  'multiple_recipients': '0',
  'picture': '',
  'user_id': '9',
};

final _group = <String, dynamic>{
  'conversation_id': '77',
  'name': 'Team chat',
  'multiple_recipients': '1',
  'picture': '',
  'user_id': '5',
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

  late List<String> asked;

  setUp(() {
    asked = [];
    chatActionsApi = (endpoint, {method = 'GET', body}) async => {
          'statusCode': 200,
          'body': {'status': 'success'},
        };
    profileBlockApi = (id) async => false;
    profileAboutApi = (path, {query}) async {
      asked.add('$path|${query?['user_id']}');
      return {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': {
            'user_id': 9,
            'user_name': 'sara_h',
            'user_fullname': 'Sara',
            'user_biography': 'Hello <b>there</b> &amp; welcome',
            'counts': {'posts': 3, 'friends': 2, 'followers': 5},
          },
        },
      };
    };
  });

  tearDown(() {
    profileAboutApi = (path, {query}) =>
        throw StateError('profileAboutApi must be stubbed in tests');
    chatActionsApi = (e, {method = 'GET', body}) =>
        throw StateError('chatActionsApi must be stubbed in tests');
    profileBlockApi = (id) async => false;
  });

  Future<void> open(WidgetTester t, Map<String, dynamic> conv) async {
    await mockNetworkImagesFor(() async {
      final r = _R(conv);
      await t.pumpWidget(
          ProviderScope(child: MaterialApp.router(routerConfig: r.config())));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
    });
  }

  testWidgets(
      'a direct chat shows the handle, the bio and the counts from the profile',
      (t) async {
    await open(t, _direct);
    expect(asked.single, 'feed/profile/about|9');
    expect(find.byKey(const ValueKey('chat_info_handle')), findsOneWidget);
    expect(find.text('@sara_h'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat_info_bio')), findsOneWidget);
    expect(find.textContaining('Hello there & welcome'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat_info_counts')), findsOneWidget);
    expect(find.textContaining('3'), findsWidgets);
  });

  testWidgets('a group chat asks for no profile and shows no handle',
      (t) async {
    await open(t, _group);
    expect(asked, isEmpty);
    expect(find.byKey(const ValueKey('chat_info_handle')), findsNothing);
    expect(find.byKey(const ValueKey('chat_info_bio')), findsNothing);
  });

  testWidgets('a profile that fails to load leaves the screen as it was',
      (t) async {
    profileAboutApi = (path, {query}) async => {
          'statusCode': 404,
          'body': {'status': 'error'},
        };
    await open(t, _direct);
    expect(find.byKey(const ValueKey('chat_info_handle')), findsNothing);
    expect(find.text('Block User'), findsOneWidget);
  });
}
