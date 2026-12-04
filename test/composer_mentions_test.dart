import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/screens/feed/post_composer_screen.dart';

Map<String, dynamic> _ok(Map d) => {
      'statusCode': 200,
      'body': {'status': 'success', 'data': d},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Map<String, dynamic>> asked;

  setUp(() {
    asked = [];
    composerApi = (endpoint, {method, body}) async {
      if (endpoint == 'feed/modules') {
        return _ok({
          'audience_choice': 1,
          'can_add_polls_posts': 1,
          'can_upload_videos': 0,
          'can_add_reels': 0,
          'video_categories': [],
        });
      }
      return _ok({'feelings': [], 'feeling_values': []});
    };
    composerMentions = (endpoint, query) async {
      asked.add({'endpoint': endpoint, ...query});
      return {
        'statusCode': 200,
        'body': {
          'status': 'success',
          'data': [
            {'user_id': '5', 'user_name': 'omar.k', 'user_firstname': 'Omar', 'user_lastname': 'Khaled', 'user_picture': '', 'user_verified': '1'},
            {'user_id': '6', 'user_name': 'omar.z', 'user_firstname': 'Omar', 'user_lastname': 'Zaki', 'user_picture': '', 'user_verified': '0'},
          ],
        },
      };
    };
  });

  tearDown(() {
    composerMentions = (e, q) async => throw StateError('composerMentions must be stubbed in tests');
  });

  Future<void> openSheet(WidgetTester t) async {
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(const ProviderScope(
        child: MaterialApp(home: Scaffold(body: PostComposerScreen())),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));

      final tag = find.byKey(const ValueKey('pick-mention'));
      await t.ensureVisible(tag);
      await t.pump();
      await t.tap(tag);
      await t.pumpAndSettle();
    });
  }

  testWidgets('tag friends searches the site by the typed term', (t) async {
    await openSheet(t);
    expect(find.byKey(const ValueKey('mention-search')), findsOneWidget);

    await t.enterText(find.byKey(const ValueKey('mention-search')), 'om');
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));

    expect(asked.length, 1);
    expect(asked.first['endpoint'], 'users/mentions');
    expect(asked.first['term'], 'om');

    expect(find.byKey(const ValueKey('mention-user-5')), findsOneWidget);
    expect(find.byKey(const ValueKey('mention-user-6')), findsOneWidget);
    expect(find.text('omar.k'), findsOneWidget);
  });

  testWidgets('an empty term asks the site nothing', (t) async {
    await openSheet(t);
    await t.enterText(find.byKey(const ValueKey('mention-search')), '   ');
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(asked, isEmpty);
    expect(find.byKey(const ValueKey('mention-user-5')), findsNothing);
  });

  testWidgets('picking a person inserts the [user_name] tag at the caret', (t) async {
    await openSheet(t);

    final box = find.byKey(const ValueKey('composer-text-box'));
    await t.enterText(box, 'hello ');
    await t.pump();

    await t.enterText(find.byKey(const ValueKey('mention-search')), 'om');
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));

    await t.tap(find.byKey(const ValueKey('mention-user-5')));
    await t.pumpAndSettle();

    final field = t.widget<TextField>(find.descendant(of: box, matching: find.byType(TextField)));
    expect(field.controller!.text, 'hello [omar.k] ');
    expect(find.byKey(const ValueKey('mention-search')), findsNothing);
  });

  testWidgets('a failed search says so and lists nothing', (t) async {
    composerMentions = (e, q) async => {'statusCode': 500, 'body': {'status': 'error'}};
    await openSheet(t);
    await t.enterText(find.byKey(const ValueKey('mention-search')), 'zz');
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('Could not load'), findsOneWidget);
    expect(find.byKey(const ValueKey('mention-user-5')), findsNothing);
  });
}
