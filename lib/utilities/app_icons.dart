/// The home-screen icons a member can choose from, and the logo each one carries inside the app.
///
/// The same seven files serve both jobs: the launcher icon and the logo drawn on the splash, the
/// header and the profile. Using one picture for both is what keeps the icon and the logo the same
/// colour, instead of a tinted copy that is a shade off.
///
/// [locked] is the default the app ships with, not the rule: the server decides who may pick which.
/// It ships open: nothing on the site charges for an icon or gates it, so a lock here would be the
/// app inventing a rule the member cannot satisfy.
/// icon, and its answer wins the moment the field exists. Until then only the base icon is open.
library;

import 'package:flutter/foundation.dart';

class AppIconOption {
  const AppIconOption({
    required this.key,
    required this.labelAr,
    required this.labelEn,
    required this.asset,
    required this.iosName,
    required this.androidAlias,
    this.locked = false,
  });

  /// The key the server stores and the app reads back.
  final String key;

  final String labelAr;
  final String labelEn;

  /// The 1024 picture, also used as the in-app logo for this choice.
  final String asset;

  /// The name `setAlternateIconName` takes, null for the app's own icon.
  final String? iosName;

  /// The `activity-alias` name Android enables, null for the app's own icon.
  final String? androidAlias;

  final bool locked;

  AppIconOption copyWith({bool? locked}) => AppIconOption(
        key: key,
        labelAr: labelAr,
        labelEn: labelEn,
        asset: asset,
        iosName: iosName,
        androidAlias: androidAlias,
        locked: locked ?? this.locked,
      );
}

/// The base icon is the app's own: no alternate name on either platform, so choosing it is the
/// same as asking the system for the default again.
const String kBaseIconKey = 'base';

const List<AppIconOption> kAppIcons = [
  AppIconOption(
    key: kBaseIconKey,
    labelAr: 'الأساسية',
    labelEn: 'Default',
    asset: 'assets/app_icons/base.png',
    iosName: null,
    androidAlias: null,
    locked: false,
  ),
  AppIconOption(
    key: 'blue',
    labelAr: 'أزرق',
    labelEn: 'Blue',
    asset: 'assets/app_icons/blue.png',
    iosName: 'AppIconBlue',
    androidAlias: 'site.alsrori.app.icon_blue',
  ),
  AppIconOption(
    key: 'violet',
    labelAr: 'بنفسجي',
    labelEn: 'Violet',
    asset: 'assets/app_icons/violet.png',
    iosName: 'AppIconViolet',
    androidAlias: 'site.alsrori.app.icon_violet',
  ),
  AppIconOption(
    key: 'red',
    labelAr: 'أحمر',
    labelEn: 'Red',
    asset: 'assets/app_icons/red.png',
    iosName: 'AppIconRed',
    androidAlias: 'site.alsrori.app.icon_red',
  ),
  AppIconOption(
    key: 'goldmetal',
    labelAr: 'ذهبي لامع',
    labelEn: 'Gold',
    asset: 'assets/app_icons/goldmetal.png',
    iosName: 'AppIconGold',
    androidAlias: 'site.alsrori.app.icon_gold',
  ),
  AppIconOption(
    key: 'rosegold',
    labelAr: 'روز جولد',
    labelEn: 'Rose gold',
    asset: 'assets/app_icons/rosegold.png',
    iosName: 'AppIconRoseGold',
    androidAlias: 'site.alsrori.app.icon_rosegold',
  ),
  AppIconOption(
    key: 'silver',
    labelAr: 'فضي',
    labelEn: 'Silver',
    asset: 'assets/app_icons/silver.png',
    iosName: 'AppIconSilver',
    androidAlias: 'site.alsrori.app.icon_silver',
  ),
];

AppIconOption appIconByKey(String? key) => kAppIcons.firstWhere(
      (i) => i.key == (key ?? kBaseIconKey),
      orElse: () => kAppIcons.first,
    );

/// The variant the app is drawing right now. It is a notifier so the logo changes everywhere the
/// moment the member saves a choice, without rebuilding the screens around it.
///
/// It holds the key, not the picture: the transparent logo for that key is what the app draws
/// inside itself, and the square icon of the same key is what the launcher shows.
final ValueNotifier<String> appLogoVariant = ValueNotifier<String>(kBaseIconKey);

/// The transparent logo for a key, the one drawn inside the app. The square icon is never used
/// here: it carries a background, and a white or black tile around the wordmark on a screen is the
/// very thing the client asked to avoid.
String appLogoAsset(String key) {
  final safe = kAppIcons.any((i) => i.key == key) ? key : kBaseIconKey;
  return 'assets/app_logos/$safe.png';
}
