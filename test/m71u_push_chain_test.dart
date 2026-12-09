import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/common/config.dart' as config;
import 'package:alsrori_app/routes/router.dart';
import 'package:alsrori_app/utilities/functions.dart';
import 'package:alsrori_app/utilities/push/push_route.dart';
import 'package:alsrori_app/utilities/push/push_service.dart';
import 'package:alsrori_app/widgets/push_banner.dart';

/// The push chain, proved without a device, a network or the real SDK: an empty
/// app id must leave everything off, a configured one must register, and a
/// notification must land on a real screen and be seen while the app is open.
class FakePush implements PushService {
  FakePush({this.configured = true, this.started = false, this.id});

  final bool configured;
  bool started;
  String? id;
  int permissionRequests = 0;
  bool permission = false;

  @override
  Future<bool> hasPermission() async => permission;
  int starts = 0;
  int signOuts = 0;
  PushMessageHandler? tap;
  PushMessageHandler? foreground;
  void Function(String? id)? subscription;

  @override
  bool get isConfigured => configured;

  @override
  bool get isStarted => started;

  @override
  Future<void> start() async {
    starts++;
    if (configured) started = true;
  }

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return started;
  }

  @override
  Future<String?> deviceId() async => started ? id : null;

  @override
  Future<void> signOut() async {
    signOuts++;
    id = null;
  }

  @override
  void onTap(PushMessageHandler handler) => tap = handler;

  @override
  void onForeground(PushMessageHandler handler) => foreground = handler;

  @override
  void onSubscriptionChange(void Function(String? id) handler) =>
      subscription = handler;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the ask does not depend on main() starting the SDK first', () {
    test('a call before initOneSignal starts the SDK and asks', () async {
      final fake = FakePush(configured: true, started: false, id: 'dev-1');
      pushService = fake;
      final id = await getOneSignalId();
      expect(fake.starts, 1, reason: 'start is idempotent and happens here');
      expect(fake.permissionRequests, 1);
      expect(id, 'dev-1');
    });
  });

  group('an unconfigured transport stays off', () {
    test('nothing starts, no permission prompt, no device id', () async {
      final fake = FakePush(configured: false);
      pushService = fake;

      expect(pushService.isConfigured, isFalse);
      await pushService.start();
      expect(fake.started, isFalse, reason: 'the SDK is never initialized');
      expect(await getOneSignalId(), isNull);
      expect(fake.permissionRequests, 0,
          reason: 'a build with no app id must never ask the user for permission');
    });

    test('the real transport with no app id never starts the SDK', () async {
      final real = OneSignalPushService(appId: '');
      expect(real.isConfigured, isFalse);
      await real.start();
      expect(real.isStarted, isFalse, reason: 'the SDK is never initialized');
      expect(await real.deviceId(), isNull);
      real.onTap((_) {});
      real.onForeground((_) {});
      real.onSubscriptionChange((_) {});
      await real.signOut(); /* must not throw with the SDK never initialized */
    });

    test('the shipped build carries the site app id', () {
      expect(config.oneSignalAppId, isNotEmpty);
      expect(
          OneSignalPushService(appId: config.oneSignalAppId).isConfigured, true);
    });
  });

  group('a configured transport registers and reports', () {
    test('the device id is read once permission is granted', () async {
      final fake = FakePush(id: 'player-1');
      pushService = fake;
      await initOneSignal(AppRouter());

      expect(fake.starts, 1);
      expect(await getOneSignalId(), 'player-1');
      expect(fake.permissionRequests, 1);
    });

    test('a device that has not registered yet yields null, not an error',
        () async {
      final fake = FakePush();
      pushService = fake;
      await initOneSignal(AppRouter());
      expect(await getOneSignalId(), isNull);
    });

    test('signing out detaches the device', () async {
      final fake = FakePush(id: 'player-1');
      pushService = fake;
      await initOneSignal(AppRouter());
      await pushService.signOut();
      expect(fake.signOuts, 1);
      expect(await pushService.deviceId(), isNull);
    });
  });

  group('a tapped notification opens something real', () {
    test('the site deep link opens its conversation', () {
      expect(
        routeForPush(launchUrl: 'sngine_messenger://messages/42'),
        const PushTarget(PushTargetKind.conversation, '42'),
      );
    });

    test('a conversation id in the payload opens the conversation', () {
      expect(
        routeForPush(data: const {'conversation_id': '7'}),
        const PushTarget(PushTargetKind.conversation, '7'),
      );
    });

    test('anything else lands on the notifications list, never nowhere', () {
      expect(
        routeForPush(data: const {'action': 'react_post', 'node_type': 'post'}),
        const PushTarget(PushTargetKind.notifications),
      );
      expect(routeForPush(), const PushTarget(PushTargetKind.notifications));
    });

    test('a non-numeric conversation id is not treated as one', () {
      expect(
        routeForPush(data: const {'conversation_id': 'abc'}),
        const PushTarget(PushTargetKind.notifications),
      );
    });

    test('a push that names a post opens that post, not the list', () {
      final target = routeForPush(data: const {
        'action': 'react_post',
        'node_type': 'post',
        'url': 'https://alsrori.com/posts/123',
      });
      expect(target.kind, PushTargetKind.notification);
      expect(target.payload['url'], 'https://alsrori.com/posts/123');
    });

    test('a push that names a profile opens the profile', () {
      expect(
        routeForPush(data: const {
          'action': 'friend_accept',
          'url': 'https://alsrori.com/mahmoud',
        }).kind,
        PushTargetKind.notification,
      );
    });

    test('a push that names a story opens the story', () {
      expect(
        routeForPush(data: const {
          'action': 'react_story',
          'node_type': 'story',
          'story_id': '55',
        }).kind,
        PushTargetKind.notification,
      );
    });

    test('a chat push still wins over the notification rules', () {
      expect(
        routeForPush(data: const {
          'conversation_id': '7',
          'url': 'https://alsrori.com/posts/123',
        }),
        const PushTarget(PushTargetKind.conversation, '7'),
      );
    });
  });

  group('a notification that arrives while the app is open is seen', () {
    test('initOneSignal hands foreground notifications to the banner', () async {
      final fake = FakePush(id: 'player-1');
      pushService = fake;
      await initOneSignal(AppRouter());

      final seen = <PushMessage>[];
      final sub = PushBanners.stream.listen(seen.add);
      fake.foreground!(const PushMessage(title: 'تعليق جديد', body: 'على منشورك'));
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(seen.map((m) => m.title), ['تعليق جديد']);
    });

    testWidgets('the banner shows the text, then leaves on its own',
        (t) async {
      await t.pumpWidget(MaterialApp(
        home: PushBannerHost(
          visible: const Duration(milliseconds: 300),
          child: const Scaffold(body: Text('app')),
        ),
      ));

      PushBanners.show(
          const PushMessage(title: 'رسالة جديدة من سارة', body: 'السلام عليكم'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 250));

      expect(find.text('رسالة جديدة من سارة'), findsOneWidget);
      expect(find.text('السلام عليكم'), findsOneWidget);

      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('رسالة جديدة من سارة'), findsNothing);
    });

    testWidgets('tapping the banner opens the notification', (t) async {
      PushMessage? tapped;
      await t.pumpWidget(MaterialApp(
        home: PushBannerHost(
          visible: const Duration(seconds: 5),
          onTap: (m) => tapped = m,
          child: const Scaffold(body: Text('app')),
        ),
      ));

      PushBanners.show(const PushMessage(title: 'إعجاب جديد', body: 'أعجب بصورتك'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 250));

      await t.tap(find.text('إعجاب جديد'));
      await t.pump(const Duration(milliseconds: 50));

      expect(tapped?.title, 'إعجاب جديد');
    });
  });
}
