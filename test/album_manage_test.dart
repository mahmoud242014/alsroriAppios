import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alsrori_app/providers/user_provider.dart';
import 'package:alsrori_app/screens/feed/profile_tab_screen.dart';

class _DiskAssetLoader extends AssetLoader {
  const _DiskAssetLoader();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final code = '${locale.languageCode}-${locale.countryCode}';
    return Map<String, dynamic>.from(jsonDecode(await File('$path/$code.json').readAsString()) as Map);
  }
}

class _U extends UserNotifier {
  @override
  Map<String, dynamic> build() => {'user_id': '1', 'user_name': 'mahmoud', 'user_fullname': 'Me'};
}

Map<String, dynamic> ok(dynamic data) => {'statusCode': 200, 'body': {'status': 'success', 'data': data, 'message': 'ok'}};

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
  });

  late List<Map<String, dynamic>> editCalls;
  late List<Map<String, dynamic>> deleteCalls;
  late Future<Map<String, dynamic>> Function(Map<String, dynamic>) nextEdit;
  late Future<Map<String, dynamic>> Function(Map<String, dynamic>) nextDelete;

  setUp(() {
    editCalls = [];
    deleteCalls = [];
    albumEditor = (body) {
      editCalls.add(body);
      return nextEdit(body);
    };
    albumDeleter = (body) {
      deleteCalls.add(body);
      return nextDelete(body);
    };
    profileTabFetcher = (q) async => ok(<dynamic>[
          {'photo_id': '9', 'source': ''}
        ]);
    nextEdit = (b) async => ok({'album_id': 7, 'title': b['title']});
    nextDelete = (b) async => ok(null);
  });

  Future<void> openAlbum(WidgetTester t, {String viewer = 'mahmoud'}) async {
    t.view.physicalSize = const Size(900, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const SizedBox());
    await t.pump();
    await t.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('en', 'US')],
      path: 'assets/translations',
      assetLoader: const _DiskAssetLoader(),
      fallbackLocale: const Locale('en', 'US'),
      startLocale: const Locale('en', 'US'),
      child: Builder(
        builder: (context) => ProviderScope(
          overrides: [userProvider.overrideWith(() => _U())],
          child: MaterialApp(
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            home: ProfileTabScreen(username: viewer == 'mahmoud' ? 'mahmoud' : 'someone_else', view: 'album', albumId: '7', title: 'Trips'),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 40 && find.byType(GridView).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    await t.pump();
  }

  testWidgets('manage menu shows on the own album only', (t) async {
    await mockNetworkImagesFor(() async {
      await openAlbum(t);
      expect(find.byKey(const Key('album_manage')), findsOneWidget);
      await openAlbum(t, viewer: 'other');
      expect(find.byKey(const Key('album_manage')), findsNothing);
    });
  });

  testWidgets('rename posts album_id and title and applies the new title', (t) async {
    await mockNetworkImagesFor(() async {
      await openAlbum(t);
      await t.tap(find.byKey(const Key('album_manage')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.byKey(const Key('album_rename')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.enterText(find.byKey(const Key('album_rename_field')), 'Summer');
      await t.tap(find.byKey(const Key('album_rename_ok')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(editCalls.length, 1);
      expect(editCalls[0], {'album_id': '7', 'title': 'Summer'});
      expect(find.text('Summer'), findsOneWidget);
    });
  });

  testWidgets('delete asks first, then posts and pops with true', (t) async {
    await mockNetworkImagesFor(() async {
      await openAlbum(t);
      await t.tap(find.byKey(const Key('album_manage')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.byKey(const Key('album_delete')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(deleteCalls, isEmpty, reason: 'nothing sent before the confirm');
      await t.tap(find.byKey(const Key('album_delete_confirm')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(deleteCalls.length, 1);
      expect(deleteCalls[0], {'album_id': '7'});
      expect(find.byType(ProfileTabScreen), findsNothing, reason: 'a deleted album pops back to the list');
    });
  });

  testWidgets("a system album's 400 shows the site message and stays", (t) async {
    await mockNetworkImagesFor(() async {
      nextDelete = (b) async => {'statusCode': 400, 'body': {'status': 'error', 'message': "This album can't be deleted"}};
      await openAlbum(t);
      await t.tap(find.byKey(const Key('album_manage')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.byKey(const Key('album_delete')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.byKey(const Key('album_delete_confirm')));
      await t.pump();
      await t.pump(const Duration(seconds: 4));
      expect(deleteCalls.length, 1);
      expect(find.text("This album can't be deleted"), findsOneWidget);
      expect(find.byType(ProfileTabScreen), findsOneWidget, reason: 'nothing deleted: the screen stays');
      await t.pump(const Duration(seconds: 5));
      expect(deleteCalls.length, 1, reason: 'never resent by itself');
    });
  });

  testWidgets('an unknown rename outcome warns instead of guessing', (t) async {
    await mockNetworkImagesFor(() async {
      nextEdit = (b) async => {'statusCode': 500, 'body': '<html>'};
      await openAlbum(t);
      await t.tap(find.byKey(const Key('album_manage')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.byKey(const Key('album_rename')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.enterText(find.byKey(const Key('album_rename_field')), 'Winter');
      await t.tap(find.byKey(const Key('album_rename_ok')));
      await t.pump();
      await t.pump(const Duration(seconds: 4));
      expect(editCalls.length, 1);
      expect(find.text('Not confirmed as saved. Check the album before trying again.'), findsOneWidget);
      expect(find.text('Winter'), findsNothing, reason: 'an unconfirmed rename is not shown as done');
      await t.pump(const Duration(seconds: 5));
      expect(editCalls.length, 1, reason: 'never resent by itself');
    });
  });
}
