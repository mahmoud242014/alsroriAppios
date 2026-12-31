import 'utilities/keyboard_dismiss.dart';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:easy_localization/easy_localization.dart';

// Import App Files
import 'utilities/dev/http_overrides.dart';
import 'utilities/call_engine.dart' show createCallEngine;
import 'utilities/live_engine.dart' show createLiveEngine;
import 'utilities/live_sfu_engine.dart' show liveEngineFactory;
import 'utilities/call_socket_engine.dart';
import 'utilities/functions.dart';
import 'utilities/country_detect.dart';
import 'utilities/background_upload_service.dart';
import 'utilities/play_billing_setup.dart';
import 'common/themes.dart';
import 'common/config.dart' show audioVideoCallEnabled;
import 'routes/router.dart';
import 'routes/router.gr.dart';
import 'screens/error/error_screen.dart';
import 'screens/loading/loading_screen.dart';
import 'providers/app_provider.dart';
import 'providers/system_provider.dart';
import 'providers/user_provider.dart';
import 'providers/theme_provider.dart';
import 'utilities/timeago_locale/timeago_locale.dart';
import 'screens/main/main_screen.dart';
import 'screens/conversation/incoming_call_watcher.dart';
import 'widgets/root_dock_overlay.dart';
import 'widgets/upload_progress_bar.dart';
import 'widgets/push_banner.dart';
import 'utilities/app_icon_service.dart';
import 'utilities/push/pending_notification.dart';
import 'utilities/push/push_route.dart';

Future<void> main() async {
  HttpOverrides.global = MyHttpOverrides(); /* For Development Only */
  WidgetsFlutterBinding.ensureInitialized();
  /* calls go over the site's own server once socketCallsEnabled is on: one line flips the
     engine, and every call screen keeps working because they only know the interface */
  if (socketCallsEnabled) {
    createCallEngine = socketCallEngineFactory;
  }
  /* the live room's picture is on the site's own SFU: one line flips the engine, and the room
     screens keep working because they only know the interface */
  createLiveEngine = liveEngineFactory;
  await EasyLocalization.ensureInitialized();
  /* the zone the site would read from a browser: asked once, and a failure changes nothing */
  await initLocalTimeZone();
  /* the icon the member picked last time, read before the first frame so the splash and the
     sign-in screen draw that logo instead of the default one flashing first */
  await AppIconService.loadLocal();
  /* the upload service is registered before the app can start one, so a job handed to it from a
     composer always has a handler waiting */
  /* `Platform` throws on the web target, where there is no upload service to register anyway */
  if (!kIsWeb && Platform.isAndroid) {
    await initBackgroundUploads();
  }
  /* a balance bought through Play but never confirmed is settled on the next start, not lost */
  startPlayBilling();
  for (final code in [
    'ar',
    'de',
    'el',
    'es',
    'fr',
    'it',
    'nl',
    'pt_BR',
    'pt',
    'ro',
    'ru',
    'tr'
  ]) {
    setLocaleMessagesForLocale(
        code); /* register once so any screen can format */
  }
  final appRouter = AppRouter();
  appRouterRef = appRouter;
  runApp(
    ProviderScope(
      child: EasyLocalization(
        supportedLocales: const [
          Locale('ar', 'SA'),
          Locale('en', 'US'),
          Locale('de', 'DE'),
          Locale('el', 'GR'),
          Locale('es', 'ES'),
          Locale('fr', 'FR'),
          Locale('it', 'IT'),
          Locale('nl', 'NL'),
          Locale('pt', 'BR'),
          Locale('pt', 'PT'),
          Locale('ro', 'RO'),
          Locale('ru', 'RU'),
          Locale('tr', 'TR'),
        ],
        path: 'assets/translations',
        fallbackLocale: const Locale('en', 'US'),
        /* before anyone picks a language: the detected country's own, when it is one of
           the two the app really speaks; otherwise the app's usual start */
        startLocale: startLocaleForDevice(),
        child: MyApp(appRouter: appRouter),
      ),
    ),
  );
  await initOneSignal(appRouter);
}

/// One per app: the root navigator reports route changes to the root dock through it.
/* dockRouteSignal lives in widgets/root_dock_overlay.dart: the shell dock listens to it too. */

class MyApp extends ConsumerWidget {
  final AppRouter appRouter;

  const MyApp({super.key, required this.appRouter});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(appProvider).when(
          loading: () => LoadingScreen(),
          error: (error, _) => ErrorScreen(message: error.toString()),
          data: (_) {
            final $system = ref.watch(systemProvider);
            final $user = ref.watch(userProvider);
            return MaterialApp.router(
              debugShowCheckedModeBanner: false,
              title: $system['system_title'],
              theme: appTheme(context: context),
              darkTheme: appTheme(context: context, isDark: true),
              themeMode: ref.watch(themeModeProvider).value ?? ThemeMode.light,
              localizationsDelegates: context.localizationDelegates,
              supportedLocales: context.supportedLocales,
              locale: context.locale,
              routerDelegate: appRouter.delegate(
                navigatorObservers: () =>
                    [dockRouteSignal, KeyboardDismissObserver()],
                deepLinkBuilder: (_) => DeepLink(
                  [
                    $user.isNotEmpty
                        ? goHome(ref, context: context, returnRoute: true)
                        : const SplashRoute()
                  ],
                ),
              ),
              routeInformationParser: appRouter.defaultRouteParser(),
              builder: (context, child) {
                dockPopToMain = () => appRouter
                    .popUntil((r) => r.settings.name == MainRoute.name);
                final shell = RootDockOverlay(
                  listenable:
                      Listenable.merge([appRouter, dockRouteSignal.tick]),
                  showOn: () => dockOverlayShows(
                      appRouter.topRoute.name, dockRouteSignal),
                  user: $user,
                  activeIndex: () => const {
                    'ConversationRoute',
                    'ConversationInfoRoute'
                  }.contains(appRouter.topRoute.name)
                      ? 1
                      : null,
                  child: child ?? const SizedBox.shrink(),
                );
                /* A push that lands while the app is open shows the app's own
                   banner, and tapping it opens what it is about. */
                /* The app paints its own surface behind everything. iOS can expose part of the
                   window to the app - an in-call layout, a resize - and anything the widgets do not
                   cover then shows the platform's background instead of ours. */
                return ColoredBox(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  child: PushBannerHost(
                  onTap: (message) {
                    final target = routeForPush(
                        launchUrl: message.launchUrl, data: message.data);
                    if (target.kind == PushTargetKind.notification) {
                      /* the list opens it once it is on screen, with the same
                         routing a tapped row uses */
                      pendingPushNotification.value = message.data;
                    }
                    applyPushTarget(appRouter, target);
                  },
                  /* the upload bar rides above every screen, so a post that is uploading stays
                     visible while he browses the app */
                  child: UploadProgressHost(
                    navigatorKey: appRouter.navigatorKey,
                    /* a call from the other phone has to reach him wherever he is in the app */
                    child: audioVideoCallEnabled
                        ? IncomingCallWatcher(
                            selfUid: '${$user['user_id'] ?? ''}', child: shell)
                        : shell,
                  ),
                  ),
                );
              },
            );
          },
        );
  }
}
