import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import 'package:alsrori_app/screens/conversation/components/message/hero_dialog_message.dart';

final _reactions = <String, dynamic>{
  'love': {'reaction': 'love', 'image_url': 'https://example.test/love.png'},
  'haha': {'reaction': 'haha', 'image_url': 'https://example.test/haha.png'},
};

Map<String, dynamic> _message({bool iReact = false, String? iReaction}) => {
      'message_id': '501',
      'message_decoded': 'hello there',
      'user_id': '5',
      'i_react': iReact,
      'i_reaction': iReaction,
    };

void main() {
  Future<void> pumpMenu(
    WidgetTester t, {
    required bool isCurrentUser,
    Map<String, dynamic>? message,
    void Function(String id, Map<String, dynamic> reaction)? onReact,
    void Function(String id)? onDelete,
    void Function(String text)? onCopy,
  }) async {
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await mockNetworkImagesFor(() async {
      await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: HeroDialogMessage(
                message: message ?? _message(),
                isCurrentUser: isCurrentUser,
                child: const Text('hello there'),
                reactions: _reactions,
                originalPosition: const Offset(200, 400),
                originalSize: const Size(160, 40),
                onReact: (id, reaction) => onReact?.call(id as String, reaction as Map<String, dynamic>),
                onCopy: (text) => onCopy?.call(text as String),
                onDelete: (id) => onDelete?.call(id as String),
              ),
            ),
          ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 200));
  }

  testWidgets('your own message offers delete', (t) async {
    await pumpMenu(t, isCurrentUser: true);
    expect(find.text('Delete'), findsOneWidget);
    expect(find.text('Report'), findsNothing);
  });

  testWidgets('someone else\'s message offers report, not delete', (t) async {
    await pumpMenu(t, isCurrentUser: false);
    expect(find.text('Delete'), findsNothing);
    expect(find.text('Report'), findsOneWidget);
  });

  testWidgets('delete asks first and cancelling sends nothing', (t) async {
    var deleted = <String>[];
    await pumpMenu(t, isCurrentUser: true, onDelete: deleted.add);
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(find.text('Delete Message'), findsOneWidget);
    await t.tap(find.text('Cancel').last);
    await t.pumpAndSettle();
    expect(deleted, isEmpty);
  });

  testWidgets('confirming delete hands the message id over', (t) async {
    var deleted = <String>[];
    await pumpMenu(t, isCurrentUser: true, onDelete: deleted.add);
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete').last);
    await t.pumpAndSettle();
    expect(deleted, ['501']);
  });

  testWidgets('copy hands over the decoded text', (t) async {
    var copied = <String>[];
    await pumpMenu(t, isCurrentUser: true, onCopy: copied.add);
    await t.tap(find.text('Copy'));
    await t.pumpAndSettle();
    expect(copied, ['hello there']);
  });

  testWidgets('tapping a reaction hands over the message id and reaction', (t) async {
    final tapped = <String>[];
    await pumpMenu(t, isCurrentUser: true, onReact: (id, reaction) => tapped.add('$id:${reaction['reaction']}'));
    await t.tap(find.byType(InkWell).first);
    await t.pumpAndSettle();
    expect(tapped.length, 1);
    expect(tapped.single, startsWith('501:'));
  });
}
