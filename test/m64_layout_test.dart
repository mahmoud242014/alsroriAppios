import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:alsrori_app/screens/feed/ad_preview.dart';
import 'package:alsrori_app/screens/feed/friends_screen.dart';
import 'package:alsrori_app/screens/feed/post_composer_screen.dart';
import 'package:alsrori_app/screens/feed/support_screens.dart';

/// 320 dp wide, right-to-left, dark, with a 34 dp bottom inset (the dock / home indicator).
/// Flutter fails a test on any RenderFlex overflow, so a pump that settles is the overflow check;
/// bottom-anchored buttons are also checked to sit above the inset.
const _w = 320.0, _h = 640.0, _inset = 34.0;
const _longAr = 'عنوان طويل جدا لإعلان يتكرر في الشاشة الضيقة لاختبار الالتفاف والتقطيع في اللغة العربية بدون أي تجاوز';

Future<void> host(WidgetTester t, Widget child) async {
  t.view.physicalSize = const Size(_w * 2, _h * 2);
  t.view.devicePixelRatio = 2;
  t.view.padding = const FakeViewPadding(bottom: _inset * 2);
  t.view.viewPadding = const FakeViewPadding(bottom: _inset * 2);
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    child: MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
      home: child,
    ),
  ));
  await t.pumpAndSettle();
}

Map<String, dynamic> ok(Map d) => {'statusCode': 200, 'body': {'status': 'success', 'data': d}};

AdPreviewData data({bool post = false}) => AdPreviewData(
      title: _longAr,
      description: _longAr,
      image: '',
      video: 'videos/a.mp4',
      placement: 'Everywhere',
      targetLabel: post ? 'One of my posts: https://alsrori.com/posts/1234567890/very/long/link/that/does/not/break' : 'https://example.com/a/very/long/link/that/does/not/break/the/row',
      audience: 'All / All',
      budget: 'E100.00',
      bidding: 'Click',
      dates: '2026-12-04 - 2026-12-30',
      notice: _longAr * 2,
      isPost: post,
      edit: false,
      post: post ? {'post_id': 1, 'url': 'u', 'text': _longAr, 'author_name': _longAr, 'media_type': 'video', 'has_video': true, 'time': '2026-12-04 13:30:00'} : null,
    );

void main() {
  testWidgets('ad preview, link ad and post ad: no overflow, Create sits above the inset', (t) async {
    await mockNetworkImagesFor(() async {
      for (final post in [false, true]) {
        await host(t, AdPreviewScreen(d: data(post: post)));
        final b = t.getRect(find.byKey(const ValueKey('ad-confirm-yes'))).bottom;
        expect(b, lessThanOrEqualTo(_h - _inset + 0.5));
        expect(t.getRect(find.byKey(const ValueKey('ad-confirm-yes'))).right, lessThanOrEqualTo(_w));
        expect(t.getRect(find.byKey(const ValueKey('ad-confirm-no'))).left, greaterThanOrEqualTo(0));
        await t.drag(find.byType(ListView), const Offset(0, -2000)); // the last line is reachable above the buttons
        await t.pumpAndSettle();
        final notice = t.getRect(find.byKey(const ValueKey('ad-preview-notice')));
        expect(notice.bottom, lessThanOrEqualTo(t.getRect(find.byKey(const ValueKey('ad-confirm-yes'))).top + 0.5));
      }
    });
  });

  testWidgets('support list: tickets, empty, error at 320 RTL', (t) async {
    var mode = 'list';
    supportApi = (e, {method = 'GET', body, query}) async {
      if (mode == 'err') return {'statusCode': 500, 'body': {}};
      return ok({
        'tickets': mode == 'empty'
            ? []
            : [
                {'ticket_id': 4, 'subject': _longAr, 'status': 'in_progress', 'replies': 12, 'created_at': '2026-12-04 10:00:00', 'updated_at': '2026-12-04 11:00:00'},
                {'ticket_id': 5, 'subject': 'Login help', 'status': 'opened', 'replies': 0, 'created_at': 'x', 'updated_at': 'x'},
              ],
        'stats': {'total': 2, 'opened': 1, 'in_progress': 1, 'pending': 0, 'solved': 0, 'closed': 0},
        'page': 1,
        'has_more': true,
      });
    };
    for (final m in ['list', 'empty', 'err']) {
      mode = m;
      await host(t, const SupportScreen());
    }
  });

  testWidgets('new ticket and ticket detail with reply box at 320 RTL', (t) async {
    supportApi = (e, {method = 'GET', body, query}) async => e == 'feed/support/ticket'
        ? ok({
            'ticket': {'ticket_id': 4, 'subject': _longAr, 'text': _longAr * 3, 'status': 'opened', 'replies_count': 2},
            'replies': [
              {'reply_id': 9, 'mine': false, 'author': _longAr, 'text': _longAr, 'created_at': 'x'},
              {'reply_id': 10, 'mine': true, 'author': 'me', 'text': _longAr, 'created_at': 'x'},
            ]
          })
        : {'statusCode': 404, 'body': {}};
    await host(t, const NewTicketScreen());
    await host(t, const TicketScreen(ticketId: 4));
    final field = find.byType(TextField);
    expect(field, findsWidgets);
    expect(t.getRect(field.last).bottom, lessThanOrEqualTo(_h - _inset + 0.5)); // reply box clears the inset
  });

  testWidgets('wall post composer (user space) with a long title at 320 RTL', (t) async {
    await mockNetworkImagesFor(() async {
      composerApi = (endpoint, {method, body}) async {
        if (endpoint == 'feed/modules') return ok({'audience_choice': 0});
        if (endpoint == 'feed/composer/options') return ok({'feelings': [], 'feeling_values': [], 'can_add_location': false, 'ext_enabled': true, 'colored_posts_enabled': true, 'schedule_enabled': true, 'colored_patterns': []});
        return {'statusCode': 404, 'body': {}};
      };
      await host(t, const PostComposerScreen(spaceType: 'user', spaceId: '7', spaceTitle: _longAr));
    });
  });

  testWidgets('friends and requests: long names, empty and error states at 320 RTL', (t) async {
    await mockNetworkImagesFor(() async {
      Map<String, dynamic> u(int i) => {'user_id': '$i', 'user_name': 'u$i', 'user_fullname': _longAr, 'user_picture': '', 'mutual_friends_count': 3};
      for (final mode in ['list', 'empty', 'err']) {
        friendsFetcher = (e, q) async => mode == 'err'
            ? {'statusCode': 500, 'body': {}}
            : {'statusCode': 200, 'body': {'data': mode == 'empty' ? [] : [u(1), u(2)], 'has_more': mode == 'list'}};
        await host(t, const FriendsScreen());
        await t.tap(find.text('Requests'));
        await t.pumpAndSettle();
        if (mode == 'list') {
          expect(find.text('Confirm'), findsWidgets); // the request buttons wrap instead of overflowing
          expect(t.getRect(find.text('Confirm').first).right, lessThanOrEqualTo(_w));
        }
      }
    });
  });
}
