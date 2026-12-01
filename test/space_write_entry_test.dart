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
  });

  Future<void> pumpSpace(WidgetTester t, String type, String iamIn) async {
    await t.pumpWidget(const SizedBox()); /* drop the previous screen and provider scope */
    await t.pump();
    t.view.physicalSize = const Size(900, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    debugSpaceLoader = (ty, id) async => space(ty, iamIn);
    await t.pumpWidget(ProviderScope(child: MaterialApp(home: SpaceScreen(type: type, id: '5'))));
    await t.pumpAndSettle();
  }

  testWidgets('write entry: approved group member and going event viewer see it, outsider and page do not', (t) async {
    await mockNetworkImagesFor(() async {
      await pumpSpace(t, 'group', 'approved');
      expect(find.byKey(const Key('space_write')), findsOneWidget);
      await pumpSpace(t, 'group', 'off');
      expect(find.byKey(const Key('space_write')), findsNothing);
      await pumpSpace(t, 'event', 'going');
      expect(find.byKey(const Key('space_write')), findsOneWidget);
      await pumpSpace(t, 'event', 'off');
      expect(find.byKey(const Key('space_write')), findsNothing);
      /* a liked page still cannot post: pages post as admins only and the read has no admin flag */
      await pumpSpace(t, 'page', 'on');
      expect(find.byKey(const Key('space_write')), findsNothing);
    });
  });

  testWidgets('tapping write opens the composer aimed at the space', (t) async {
    await mockNetworkImagesFor(() async {
      await pumpSpace(t, 'group', 'approved');
      await t.tap(find.byKey(const Key('space_write')));
      await t.pumpAndSettle();
      expect(find.byType(PostComposerScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('space-chip')), findsOneWidget);
      expect(find.textContaining('Cairo group'), findsWidgets);
    });
  });
}
