import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/screens/conversation/components/chat_message.dart' show reactionChipImage;
import 'package:alsrori_app/widgets/gallery_post_footer.dart';
import 'package:alsrori_app/widgets/post_engagement.dart' show ReactOutcome, reactSender;

Map post({String caption = 'A caption that is long enough to need more than two lines on a phone screen, for sure.'}) => {
      'post_id': 44,
      'post_author_name': 'Mahmoud Ali',
      'text_plain': caption,
      'reactions_total_count': 3,
      'comments': 2,
      'shares': 1,
      'reactions': {'like': 3},
    };

Widget host(Widget child) => MaterialApp(
      localizationsDelegates: const [
        DefaultWidgetsLocalizations.delegate,
        DefaultMaterialLocalizations.delegate,
      ],
      home: Scaffold(body: SizedBox(height: 150, child: child)),
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('the bar names the author and shows the caption clipped', (t) async {
    await t.pumpWidget(host(GalleryPostFooter(post: post())));
    expect(find.text('Mahmoud Ali'), findsOneWidget);
    final text = t.widget<Text>(find.byKey(const Key('viewer_caption_text')));
    expect(text.maxLines, 2);
    expect(find.byKey(const Key('viewer_reactors_open')), findsOneWidget);
  });

  testWidgets('tapping the caption opens it', (t) async {
    await t.pumpWidget(host(GalleryPostFooter(post: post())));
    await t.tap(find.byKey(const Key('viewer_caption')));
    await t.pump();
    final text = t.widget<Text>(find.byKey(const Key('viewer_caption_text')));
    expect(text.maxLines, isNull);
  });

  testWidgets('reacting writes through the site and moves the count', (t) async {
    final writes = <Map<String, dynamic>>[];
    final before = reactSender;
    reactSender = (path, body) async {
      writes.add({'path': path, ...body});
      return {
        'statusCode': 200,
        'body': {'status': 'success'}
      };
    };
    addTearDown(() => reactSender = before);
    await t.pumpWidget(host(GalleryPostFooter(post: post())));
    await t.tap(find.byKey(const Key('viewer_react_button')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(writes, hasLength(1));
    expect(writes.single['path'], 'feed/post/react');
    expect(writes.single['id'], '44');
    expect(writes.single['reaction'], 'like');
    expect(find.text('4'), findsWidgets);
  });

  testWidgets('a refused reaction leaves the count alone', (t) async {
    final before = reactSender;
    reactSender = (path, body) async => {
          'statusCode': 403,
          'body': {'status': 'error', 'message': 'nope'}
        };
    addTearDown(() => reactSender = before);
    await t.pumpWidget(host(GalleryPostFooter(post: post())));
    await t.tap(find.byKey(const Key('viewer_react_button')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('3'), findsWidgets);
    expect(find.textContaining('not confirmed'), findsOneWidget);
  });

  group('the chat reaction chip', () {
    testWidgets('uses the site image when the flag map has the type', (t) async {
      await t.pumpWidget(host(Center(
          child: reactionChipImage({
        'like': {'image_url': 'https://cdn.test/like.png'}
      }, 'like'))));
      expect(find.byType(Image), findsWidgets);
    });

    testWidgets('falls back to the app icon when the map has no entry', (t) async {
      /* a chip for a type the settings map dropped draws the app's own face for
         it: a neutral dot said nothing about which reaction it was */
      await t.pumpWidget(host(Center(
          child: reactionChipImage({'like': {'image_url': 'x'}}, 'angry'))));
      expect(t.takeException(), isNull);
      expect(find.byType(Icon), findsWidgets);
    });

    testWidgets('survives a map that is not a map at all', (t) async {
      await t.pumpWidget(host(Center(child: reactionChipImage(null, 'like'))));
      expect(t.takeException(), isNull);
    });
  });
}
