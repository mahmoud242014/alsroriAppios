import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:alsrori_app/screens/feed/profile_tab_screen.dart';
import 'package:alsrori_app/screens/feed/post_detail_screen.dart';
import 'package:alsrori_app/widgets/photo_gallery.dart';
import 'package:alsrori_app/widgets/gallery_post_footer.dart';
import 'package:network_image_mock/network_image_mock.dart';

Map<String, dynamic> ok(List rows, {bool more = false, bool sub = false}) => {
      'statusCode': 200,
      'body': {'data': rows, 'has_more': more, 'needs_subscription': sub}
    };
Map f(int i) => {'user_id': i, 'user_name': 'u$i', 'user_firstname': 'F$i', 'user_lastname': 'L', 'user_picture': ''};

void main() {
  Future<void> pump(WidgetTester t, String view) async {
    t.view.physicalSize = const Size(640, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(key: UniqueKey(), child: MaterialApp(home: ProfileTabScreen(key: UniqueKey(), username: 'bob', view: view))));
    await t.pumpAndSettle();
  }

  testWidgets('followers list, asks with username/view/offset, load more adds page 1', (t) async {
    final asked = <Map<String, String>>[];
    profileTabFetcher = (q) async {
      asked.add(q);
      return q['offset'] == '0' ? ok([f(1), f(2)], more: true) : ok([f(3)]);
    };
    await pump(t, 'followers');
    expect(asked.first, {'username': 'bob', 'view': 'followers', 'offset': '0'});
    expect(find.text('F1 L'), findsOneWidget);
    await t.tap(find.byKey(const Key('ptab_more')));
    await t.pumpAndSettle();
    expect(asked.last['offset'], '1');
    expect(find.text('F3 L'), findsOneWidget);
    expect(find.text('F1 L'), findsOneWidget);
    expect(find.byKey(const Key('ptab_more')), findsNothing);
  });

  testWidgets('empty, subscribers only, off and error states', (t) async {
    profileTabFetcher = (q) async => ok([]);
    await pump(t, 'pages');
    expect(find.byKey(const Key('ptab_empty')), findsOneWidget);
    profileTabFetcher = (q) async => ok([], sub: true);
    await pump(t, 'photos');
    expect(find.byKey(const Key('ptab_sub')), findsOneWidget);
    profileTabFetcher = (q) async => {'statusCode': 404, 'body': {}};
    await pump(t, 'groups');
    expect(find.byKey(const Key('ptab_off')), findsOneWidget);
    var n = 0;
    profileTabFetcher = (q) async {
      n++;
      if (n == 1) throw Exception('x');
      return ok([{'event_id': 4, 'event_title': 'Ev', 'event_cover': '', 'event_start_date': '2026-12-01'}]);
    };
    await pump(t, 'events');
    expect(find.byKey(const Key('ptab_error')), findsOneWidget);
    await t.tap(find.byKey(const Key('ptab_retry')));
    await t.pumpAndSettle();
    expect(find.text('Ev'), findsOneWidget);
  });

  testWidgets('photos open the native viewer; albums open their photos', (t) async {
    await mockNetworkImagesFor(() async {
      profileTabFetcher = (q) async => ok([
            {'photo_id': 1, 'source': 'https://cdn.test/a.jpg', 'blur': 0},
            {'photo_id': 2, 'source': 'https://cdn.test/b.jpg', 'blur': 0},
          ]);
      profilePhotoResolve = (q) async => throw Exception('offline');
      await pump(t, 'photos');
      await t.tap(find.byKey(const Key('ptab_photo_1')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      t.takeException();
      expect(find.byType(PhotoGalleryScreen), findsOneWidget);
      expect(find.byKey(const Key('gallery_close')), findsOneWidget);
      expect(find.byKey(const Key('gallery_footer')), findsNothing);
      await t.pumpWidget(const SizedBox());
    });
    profileTabFetcher = (q) async => ok([{'album_id': 4, 'title': 'Trip', 'cover': '', 'photos_count': 3}]);
    await pump(t, 'albums');
    expect(find.text('Trip'), findsOneWidget);
  });

  testWidgets('the viewer carries the post bar the site resolves the photo to', (t) async {
    await mockNetworkImagesFor(() async {
      profileTabFetcher = (q) async => ok([{'photo_id': 9, 'source': 'https://cdn.test/a.jpg', 'blur': 0}]);
      profilePhotoResolve = (q) async => {
            'statusCode': 200,
            'body': {
              'data': {
                'post': {
                  'post_id': 44,
                  'post_author_name': 'Mahmoud Ali',
                  'text_plain': 'A caption under the photo',
                  'reactions_total_count': 3,
                  'comments': 2,
                  'shares': 1,
                  'reactions': {'like': 3},
                }
              }
            }
          };
      await pump(t, 'photos');
      await t.tap(find.byKey(const Key('ptab_photo_9')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      t.takeException();
      expect(find.byType(GalleryPostFooter), findsOneWidget);
      expect(find.text('Mahmoud Ali'), findsOneWidget);
      expect(find.byKey(const Key('viewer_reactors_open')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });

  testWidgets('a failed resolve still opens the viewer, with no bar', (t) async {
    await mockNetworkImagesFor(() async {
      profileTabFetcher = (q) async => ok([{'photo_id': 9, 'source': 'https://cdn.test/a.jpg', 'blur': 0}]);
      profilePhotoResolve = (q) async => throw Exception('offline');
      await pump(t, 'photos');
      await t.tap(find.byKey(const Key('ptab_photo_9')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      t.takeException();
      expect(find.byType(PhotoGalleryScreen), findsOneWidget);
      expect(find.byType(GalleryPostFooter), findsNothing);
      await t.pumpWidget(const SizedBox());
    });
  });

  testWidgets('tapping an album asks for its photos', (t) async {
    final asked = <Map<String, String>>[];
    profileTabFetcher = (q) async {
      asked.add(q);
      return q.containsKey('id') ? ok([{'photo_id': 7, 'source': '', 'blur': 0}]) : ok([{'album_id': 4, 'title': 'Trip', 'cover': '', 'photos_count': 3}]);
    };
    await pump(t, 'albums');
    await t.tap(find.byKey(const Key('ptab_album_4')));
    await t.pumpAndSettle();
    expect(asked.last, {'username': 'bob', 'view': 'album', 'offset': '0', 'id': '4'});
    expect(find.byKey(const Key('ptab_photo_7')), findsOneWidget);
  });

  testWidgets('videos and reels are grids keyed by post, ask the right view, and open the post', (t) async {
    final asked = <Map<String, String>>[];
    final opened = <String>[];
    debugPostLoader = (id) async {
      opened.add(id);
      throw 'no network in test';
    };
    addTearDown(() => debugPostLoader = null);
    profileTabFetcher = (q) async {
      asked.add(q);
      return q['view'] == 'videos'
          ? ok([{'video_id': 3, 'post_id': 30, 'source': 'v.mp4', 'thumbnail': ''}])
          : ok([{'reel_id': 9, 'post_id': 90, 'source': 'r.mp4', 'thumbnail': ''}]);
    };
    await pump(t, 'videos');
    expect(asked.first, {'username': 'bob', 'view': 'videos', 'offset': '0'});
    expect(find.byIcon(Icons.play_circle_fill), findsOneWidget);
    await t.tap(find.byKey(const Key('ptab_videos_30')));
    await t.pumpAndSettle();
    expect(opened, ['30']);
    await t.pageBack();
    await t.pumpAndSettle();
    await pump(t, 'reels');
    expect(asked.last['view'], 'reels');
    expect(find.byKey(const Key('ptab_reels_90')), findsOneWidget);
    expect(profileTabViews.contains('videos') && profileTabViews.contains('reels'), true);
  });
}
