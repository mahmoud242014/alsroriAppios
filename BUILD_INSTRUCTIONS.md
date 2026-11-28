# Alsrori native app: build handoff

Version 2.1.0-test+8. Flutter 3.35.7 (Dart 3.9.2). Android: AGP 8.9.1, Gradle 8.11.1, Kotlin 2.1.0, JDK 17. Android id site.alsrori.app. iOS bundle id com.alsrori.messenger (with a OneSignal notification extension).

## What this is
A native Flutter app wired to the Alsrori site API (not a WebView). Screens: feed with reactions, comments and share, stories, notifications, profile, chat and the rest of the original app's flows. The API base and the client keys are in `lib/` (client-public identifiers that the shipped app needs). There is no server secret in this project.

Read `COVERAGE.md` for exactly what is and is not in this app. It is NOT yet the full site: see its "NOT in the app at all" list.

## Status, read before building
- Checked: `flutter analyze lib` is clean. The feed (reactions, comments, share and their error and retry states) was exercised in a web build against a fake server. Arabic, RTL and night mode were looked at on that web build.
- NOT checked: no Android or iOS build of this exact source has ever finished. The 2 GB build box ran out of memory. No test on a phone. The iOS build is unproven, including the OneSignal extension.
- Push notifications will not work on an iOS build signed through a free Apple account.
- Android builds here are signed with the debug key. They are for testing only, not for the Play Store.

## Build on GitHub (your upload, a PRIVATE repo)
1. Create a private repo and upload everything in this folder, including the `.github` folder.
2. Actions tab, "Build Alsrori native app", Run workflow.
3. Download the artifacts: `alsrori-android-apks` (per-CPU APKs; most phones need the arm64-v8a one) and `alsrori-ios-unsigned-ipa`.
4. Install the IPA with Sideloadly (it signs with your Apple ID). Install the APK by opening it on the phone.
The iOS job runs on macos-15 (the macos-14 image is retired by GitHub). GitHub macOS minutes cost more than Linux minutes on private repos: check your plan's included minutes first. The iOS job is the costly one. You can delete the `ios` job to build Android only.

## Build locally
    flutter pub get
    flutter build apk --release --split-per-abi          # Android, needs about 4 GB RAM free
    flutter build ios --release --no-codesign            # macOS + Xcode only

## Notes
- `server_feed_module_reference/` is a copy of the feed API module already live on the site (adds the share and unreact routes). It is for reference. Do not upload it again.
- The old workflow from the original source is removed. The new one is manual-run only and pins Flutter 3.35.7.
- Keep the repo private: the project contains the app's client keys.
