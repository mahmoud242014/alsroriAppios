import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:alsrori_app/widgets/gallery_post_footer.dart';

Map post() => {
      'post_id': 44,
      'post_author_name': 'Mahmoud Ali',
      'text_plain': 'A caption for the photo notification',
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

  testWidgets('the bar appears once the post is read, with its comments and reaction list',
      (t) async {
    final asked = <String>[];
    galleryPostFetcher = (id) async {
      asked.add(id);
      return {
        'statusCode': 200,
        'body': {'status': 'success', 'data': post()},
      };
    };
    await t.pumpWidget(host(const ResolvedGalleryFooter(postId: '44')));
    /* nothing is drawn before the post is in hand: no invented author, no zero counts */
    expect(find.text('Mahmoud Ali'), findsNothing);
    await t.pumpAndSettle();
    expect(asked, ['44']);
    expect(find.text('Mahmoud Ali'), findsOneWidget);
    expect(find.byKey(const Key('viewer_reactors_open')), findsOneWidget);
    expect(find.text('2'), findsWidgets); /* the comment count opens the list */
  });

  testWidgets('a post that cannot be read draws nothing at all', (t) async {
    galleryPostFetcher = (id) async => {'statusCode': 404, 'body': null};
    await t.pumpWidget(host(const ResolvedGalleryFooter(postId: '44')));
    await t.pumpAndSettle();
    expect(find.text('Mahmoud Ali'), findsNothing);
    expect(find.byKey(const Key('viewer_reactors_open')), findsNothing);
  });

  testWidgets('a thrown request draws nothing at all', (t) async {
    galleryPostFetcher = (id) async => throw Exception('offline');
    await t.pumpWidget(host(const ResolvedGalleryFooter(postId: '44')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('viewer_reactors_open')), findsNothing);
  });
}
