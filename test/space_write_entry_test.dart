import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/screens/feed/space_screen.dart';
import 'package:alsrori_app/screens/feed/post_composer_screen.dart';

Map<String, dynamic> ok(dynamic data) => {'statusCode': 200, 'body': {'status': 'success', 'data': data}};
Map<String, dynamic> space(String type, String iamIn) => ok({
      'info': {'id': 5, 'title': 'Cairo $type', 'description': '', 'picture': '', 'cover': null, 'count': 12, 'privacy': 'public', 'i_am_in': iamIn},
      'locked': false,
      'posts': const [],
      'has_more': false,
    });

Map<String, dynamic> info(int canPost) => ok({'type': 'group', 'id': 5, 'title': 'Cairo group', 'can_post': canPost, 'i_admin': 0, 'i_member': 1, 'membership': 'approved', 'publish_enabled': 1});

void main() {
  setUp(() {
    composerApi = (endpoint, {method, body}) async {
      if (endpoint == 'feed/modules') return ok({'audience_choice': 0});
      if (endpoint == 'feed/composer/options') return ok({'feelings': [], 'feeling_values': [], 'can_add_location': false});
      return {'statusCode': 404, 'body': {}};
    };
  });
  tearDown(() {
    debugSpaceLoader = null;
    debugSpaceInfoLoader = null;
  });

  Future<void> pumpSpace(WidgetTester t, String type, Future<Map<String, dynamic>> Function() infoAnswer) async {
    await t.pumpWidget(const SizedBox()); /* drop the previous screen and provider scope */
    await t.pump();
    t.view.physicalSize = const Size(900, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    debugSpaceLoader = (ty, id) async => space(ty, 'approved');
    debugSpaceInfoLoader = (ty, id) async => infoAnswer();
    await t.pumpWidget(ProviderScope(child: MaterialApp(home: SpaceScreen(type: type, id: '5'))));
    await t.pumpAndSettle();
  }

  testWidgets('write entry follows feed/space/info can_post only', (t) async {
    await mockNetworkImagesFor(() async {
      await pumpSpace(t, 'group', () async => info(1));
      expect(find.byKey(const Key('space_write')), findsOneWidget);
      await pumpSpace(t, 'group', () async => info(0));
      expect(find.byKey(const Key('space_write')), findsNothing);
      /* a page admin finally gets the page posting entry: the answer, not a client guess */
      await pumpSpace(t, 'page', () async => ok({'type': 'page', 'id': 5, 'can_post': 1, 'i_admin': 1, 'i_member': 1}));
      expect(find.byKey(const Key('space_write')), findsOneWidget);
      await pumpSpace(t, 'page', () async => ok({'type': 'page', 'id': 5, 'can_post': 0, 'i_admin': 0, 'i_member': 1}));
      expect(find.byKey(const Key('space_write')), findsNothing);
    });
  });

  testWidgets('no answer, a missing data map or a 404 means no write entry', (t) async {
    await mockNetworkImagesFor(() async {
      await pumpSpace(t, 'group', () async => {'statusCode': 404, 'body': {'status': 'error', 'message': 'Group not found'}});
      expect(find.byKey(const Key('space_write')), findsNothing);
      await pumpSpace(t, 'group', () async => {'statusCode': 200, 'body': {'status': 'success'}});
      expect(find.byKey(const Key('space_write')), findsNothing);
      await pumpSpace(t, 'group', () async => ok({'type': 'group', 'id': 5}));
      expect(find.byKey(const Key('space_write')), findsNothing);
      /* a truthy string is not the site's 1: fail closed */
      await pumpSpace(t, 'group', () async => ok({'type': 'group', 'id': 5, 'can_post': 'yes'}));
      expect(find.byKey(const Key('space_write')), findsNothing);
    });
  });

  testWidgets('tapping write opens the composer aimed at the space', (t) async {
    await mockNetworkImagesFor(() async {
      await pumpSpace(t, 'group', () async => info(1));
      await t.tap(find.byKey(const Key('space_write')));
      await t.pumpAndSettle();
      expect(find.byType(PostComposerScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('space-chip')), findsOneWidget);
      expect(find.textContaining('Cairo group'), findsWidgets);
    });
  });
}
