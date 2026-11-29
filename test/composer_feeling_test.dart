import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/screens/feed/post_composer_screen.dart';

Map<String, dynamic> ok(Map data) => {'statusCode': 200, 'body': {'data': data}};

void main() {
  final published = <Map<String, dynamic>>[];
  void wire({bool options = true, bool location = true}) {
    published.clear();
    composerApi = (endpoint, {method, body}) async {
      switch (endpoint) {
        case 'feed/modules':
          return ok({'audience_choice': 0});
        case 'feed/composer/options':
          if (!options) return {'statusCode': 500, 'body': {}};
          return ok({
            'feelings': [
              {'action': 'Feeling', 'text': 'Feeling', 'placeholder': 'How are you feeling?'},
              {'action': 'Eating', 'text': 'Eating', 'placeholder': 'What are you eating?'}
            ],
            'feeling_values': [
              {'action': 'Happy', 'text': 'Happy'},
              {'action': 'Sad', 'text': 'Sad'}
            ],
            'can_add_location': location,
          });
        case 'feed/post/publish':
          published.add(Map<String, dynamic>.from(body!));
          return ok({'post_id': 1});
      }
      return {'statusCode': 404, 'body': {}};
    };
  }

  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const ProviderScope(child: MaterialApp(home: PostComposerScreen())));
    await t.pumpAndSettle();
  }

  testWidgets('feeling with a value and a location are sent with the post', (t) async {
    await mockNetworkImagesFor(() async {
      wire();
      await open(t);
      await t.enterText(find.byType(TextField).first, 'hello');
      await t.tap(find.byKey(const ValueKey('pick-feeling')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('feel-action-Feeling')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('feel-value-Happy')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('feeling-chip')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('pick-location')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('location-field')), ' Cairo ');
      await t.tap(find.text('Post'));
      await t.pumpAndSettle();
      expect(published.length, 1);
      expect(published.first['feeling_action'], 'Feeling');
      expect(published.first['feeling_value'], 'Happy');
      expect(published.first['location'], 'Cairo');
    });
  });

  testWidgets('free text activity, removable chip, nothing sent when removed', (t) async {
    await mockNetworkImagesFor(() async {
      wire();
      await open(t);
      await t.enterText(find.byType(TextField).first, 'hello');
      await t.tap(find.byKey(const ValueKey('pick-feeling')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('feel-action-Eating')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('feel-text')), 'Koshary');
      await t.tap(find.byKey(const ValueKey('feel-done')));
      await t.pumpAndSettle();
      expect(find.text('Eating: Koshary'), findsOneWidget);
      await t.tap(find.descendant(of: find.byKey(const ValueKey('feeling-chip')), matching: find.byType(Icon)));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('feeling-chip')), findsNothing);
      await t.tap(find.text('Post'));
      await t.pumpAndSettle();
      expect(published.first.containsKey('feeling_action'), false);
      expect(published.first.containsKey('location'), false);
    });
  });

  testWidgets('no location row without permission; no feeling or location rows when options fail', (t) async {
    await mockNetworkImagesFor(() async {
      wire(location: false);
      await open(t);
      expect(find.byKey(const ValueKey('pick-feeling')), findsOneWidget);
      expect(find.byKey(const ValueKey('pick-location')), findsNothing);
      wire(options: false);
      await t.pumpWidget(const SizedBox());
      await open(t);
      expect(find.byKey(const ValueKey('pick-feeling')), findsNothing);
      expect(find.byKey(const ValueKey('pick-location')), findsNothing);
    });
  });
}
