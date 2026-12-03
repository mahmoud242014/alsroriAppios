import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:alsrori_app/widgets/full_screen_ad.dart';
import 'reels_lifecycle_test.dart' show FakePlayer;

class RecPlayer extends FakePlayer {
  final volumes = <int, double>{};
  final looping = <int, bool>{};
  bool failCreate = false;
  @override
  Future<int?> create(DataSource dataSource) async {
    if (failCreate) throw PlatformException(code: 'x');
    return super.create(dataSource);
  }

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    if (failCreate) throw PlatformException(code: 'x');
    return super.createWithOptions(options);
  }

  @override
  Future<void> setVolume(int playerId, double volume) async => volumes[playerId] = volume;
  @override
  Future<void> setLooping(int playerId, bool l) async => looping[playerId] = l;
}

const _ad = {'advertiser_name': 'Acme', 'title': 'Offer', 'cta': 'Open', 'video': 'https://example.invalid/ad.mp4', 'url': 'https://example.invalid/x'};

void main() {
  late RecPlayer fake;
  setUp(() {
    fake = RecPlayer();
    VideoPlayerPlatform.instance = fake;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync().path,
    );
  });

  Future<void> show(WidgetTester t, Widget w) async {
    await t.pumpWidget(MaterialApp(home: w));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
  }

  testWidgets('a video ad opens that exact url, with sound, looping, and plays while active', (t) async {
    await show(t, const FullScreenAd(ad: _ad));
    expect(fake.urls.values.toList(), ['https://example.invalid/ad.mp4']);
    expect(fake.volumes.values.single, 1.0); /* user asked for ad sound (voice note Dec 3) */
    expect(fake.looping.values.single, true);
    expect(fake.playingNow.length, 1);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('inactive page never plays; becoming active plays; leaving pauses', (t) async {
    await show(t, const FullScreenAd(ad: _ad, active: false));
    expect(fake.playingNow, isEmpty);
    await show(t, const FullScreenAd(ad: _ad, active: true));
    expect(fake.playingNow.length, 1);
    await show(t, const FullScreenAd(ad: _ad, active: false));
    expect(fake.playingNow, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('app to background pauses; back resumes only an active ad', (t) async {
    await show(t, const FullScreenAd(ad: _ad));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    expect(fake.playingNow, isEmpty);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(fake.playingNow.length, 1);
    await show(t, const FullScreenAd(ad: _ad, active: false));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(fake.playingNow, isEmpty, reason: 'an inactive ad must not restart when the app returns');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('leaving the page disposes the player; nothing keeps playing', (t) async {
    await show(t, const FullScreenAd(ad: _ad));
    expect(fake.alive, 1);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
    await t.pump();
    expect(fake.alive, 0);
    expect(fake.playingNow, isEmpty);
  });

  testWidgets('image-only ads and non-http(s) video urls create no player', (t) async {
    await show(t, const FullScreenAd(ad: {'title': 'T', 'image': ''}));
    await show(t, const FullScreenAd(ad: {'title': 'T', 'video': 'file:///etc/x.mp4'}));
    await show(t, const FullScreenAd(ad: {'title': 'T', 'video': 'javascript:alert(1)'}));
    expect(fake.urls, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a player that fails to start leaves the ad readable with its label and CTA, no exception', (t) async {
    fake.failCreate = true;
    await show(t, const FullScreenAd(ad: _ad));
    expect(t.takeException(), isNull);
    expect(find.text('Acme'), findsOneWidget);
    expect(find.byKey(const Key('ad_cta')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('long advertiser, title and CTA fit a 320 px wide screen in RTL without overflow', (t) async {
    t.view.physicalSize = const Size(960, 1700);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        home: Directionality(
            textDirection: TextDirection.rtl,
            child: FullScreenAd(
                onClose: () {},
                ad: {
                  ..._ad,
                  'advertiser_name': 'شركة الصرورية للتجارة والتوزيع والخدمات اللوجستية المحدودة',
                  'title': 'عرض خاص لفترة محدودة على جميع المنتجات والخدمات مع خصم كبير وتوصيل مجاني لجميع المحافظات',
                  'cta': 'اطلب الآن واحصل على الخصم',
                }))));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(t.takeException(), isNull);
    final cta = t.getRect(find.byKey(const Key('ad_cta')));
    expect(cta.left >= 0 && cta.right <= 320, true);
    expect(cta.bottom <= 566, true, reason: 'CTA inside the 320x566 screen');
    await t.pumpWidget(const SizedBox());
  });

  for (final f in [const Size(100, 200), const Size(200, 100), const Size(160, 90), const Size(90, 160)]) {
    testWidgets('simulated ${f.width.toInt()}x${f.height.toInt()} frame fits fully visible inside the 320x566 ad page (BoxFit.contain)', (t) async {
      fake.frame = f;
      t.view.physicalSize = const Size(320, 566);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await show(t, const FullScreenAd(ad: _ad));
      final tl = t.getTopLeft(find.byType(VideoPlayer));
      final br = t.getBottomRight(find.byType(VideoPlayer));
      /* contain: the whole creative is visible, letterboxed and centered, aspect preserved */
      final scale = [320 / f.width, 566 / f.height].reduce((a, b) => a < b ? a : b);
      final w = f.width * scale, h = f.height * scale;
      expect(br.dx - tl.dx, closeTo(w, 0.5));
      expect(br.dy - tl.dy, closeTo(h, 0.5));
      expect(tl.dx, closeTo((320 - w) / 2, 0.5));
      expect(tl.dy, closeTo((566 - h) / 2, 0.5));
      expect((br.dx - tl.dx) / (br.dy - tl.dy), closeTo(f.width / f.height, 0.001));
      await t.pumpWidget(const SizedBox());
    });
  }
}
