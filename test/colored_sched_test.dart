import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/screens/feed/post_composer_screen.dart';

Map<String, dynamic> ok(Map data) => {'statusCode': 200, 'body': {'data': data}};

void main() {
  final sent = <Map<String, dynamic>>[];
  void wire(Map opts) {
    sent.clear();
    composerApi = (endpoint, {method, body}) async {
      switch (endpoint) {
        case 'feed/modules':
          return ok({'audience_choice': 0});
        case 'feed/composer/options':
          return ok({'feelings': [], 'feeling_values': [], 'can_add_location': false, ...opts});
        case 'feed/post/publish':
          sent.add(Map<String, dynamic>.from(body!));
          return ok({'post_id': 1, 'scheduled': body.containsKey('is_schedule')});
      }
      return {'statusCode': 404, 'body': {}};
    };
  }

  final on = {
    'ext_enabled': true,
    'colored_posts_enabled': true,
    'schedule_enabled': true,
    'colored_patterns': [
      {'pattern_id': 1, 'type': 'image', 'background_image': 'https://x.test/p1.png', 'background_color_1': '#112233', 'background_color_2': '#445566', 'text_color': '#ffffff'},
      {'pattern_id': 6, 'type': 'color', 'background_image': null, 'background_color_1': '#ff0000', 'background_color_2': '#0000ff', 'text_color': '#ffffff'},
    ],
  };

  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(800, 2000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const ProviderScope(child: MaterialApp(home: PostComposerScreen())));
    await t.pumpAndSettle();
  }

  testWidgets('flags on: pattern 6 is sent as colored_pattern', (t) async {
    await mockNetworkImagesFor(() async {
      wire(on);
      await pump(t);
      expect(find.byKey(const ValueKey('pattern-row')), findsOneWidget);
      expect(find.byKey(const ValueKey('schedule-btn')), findsOneWidget);
      await t.enterText(find.byType(TextField).first, 'hello');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('pattern-6')));
      await t.pumpAndSettle();
      await t.tap(find.text('Post'));
      await t.pumpAndSettle();
      expect(sent.length, 1);
      expect(sent[0]['colored_pattern'], 6);
      expect(sent[0].containsKey('is_schedule'), isFalse);
    });
  });

  testWidgets('plain choice: no colored_pattern key', (t) async {
    await mockNetworkImagesFor(() async {
      wire(on);
      await pump(t);
      await t.enterText(find.byType(TextField).first, 'hello');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('pattern-6')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('pattern-0')));
      await t.pumpAndSettle();
      await t.tap(find.text('Post'));
      await t.pumpAndSettle();
      expect(sent[0].containsKey('colored_pattern'), isFalse);
    });
  });

  testWidgets('flags off or read fails: no pattern row, no schedule button', (t) async {
    await mockNetworkImagesFor(() async {
      wire({'ext_enabled': false, 'colored_posts_enabled': true, 'schedule_enabled': true, 'colored_patterns': on['colored_patterns']});
      await pump(t);
      expect(find.byKey(const ValueKey('pattern-row')), findsNothing);
      expect(find.byKey(const ValueKey('schedule-btn')), findsNothing);
      wire({'ext_enabled': true, 'colored_posts_enabled': true, 'colored_patterns': []});
      await pump(t);
      expect(find.byKey(const ValueKey('pattern-row')), findsNothing);
    });
  });

  testWidgets('schedule: picked time goes as is_schedule + UTC string', (t) async {
    await mockNetworkImagesFor(() async {
      wire(on);
      await pump(t);
      await t.enterText(find.byType(TextField).first, 'later');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('schedule-btn')));
      await t.pumpAndSettle();
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      await t.tap(find.text('Post'));
      await t.pumpAndSettle();
      expect(sent.length, 1);
      expect(sent[0]['is_schedule'], true);
      expect(RegExp(r'^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d$').hasMatch(sent[0]['schedule_date']), isTrue);
      final when = DateTime.parse('${sent[0]['schedule_date']}Z');
      expect(when.isAfter(DateTime.now().toUtc()), isTrue);
    });
  });
}
