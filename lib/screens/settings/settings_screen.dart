import 'dart:ui' as ui;
import 'package:flutter/material.dart';

import '../feed/market_cart_screens.dart';
import 'apps_screen.dart';
import 'information_screen.dart';
import '../../utilities/settings_pages_api.dart';
import 'settings_page_screen.dart';
import '../packages/packages_screen.dart';
import '../feed/market_orders_screens.dart';

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/svg.dart';

// Import App Files
import '../../providers/system_provider.dart';
import '../../providers/user_provider.dart';
import '../../routes/router.gr.dart';
import '../../utilities/app_version.dart';
import '../../utilities/sign_out.dart';
import '../../utilities/functions.dart';
import '../../utilities/push/push_registration.dart';
import '../../widgets/account_switcher.dart';
import '../../widgets/snackbar.dart';
import '../../modals/qr_modal.dart';
import '../feed/account_overview_screens.dart';
import 'app_icon_screen.dart';
import 'settings_edit_screens.dart';
import 'account_details_screen.dart';
import 'account_security_screen.dart';
import '../feed/friends_screen.dart';
import '../feed/videos_screen.dart';
import '../feed/directory_screen.dart';
import '../feed/feed_sections_screen.dart';
import '../feed/profile_screen.dart';
import '../feed/money_gifts.dart' show moneyStatusProvider;
import '../feed/support_screens.dart';
import '../main/main_screen.dart';
import 'sessions_screen.dart';
import 'family_screen.dart';
import 'verification_screen.dart';
import 'monetization_settings_screen.dart' show MonetizationSettingsScreen;
import 'accounts_settings_screen.dart' show AccountsSettingsScreen;
import 'invitations_screen.dart';
import '../../utilities/unshipped.dart';
import '../../widgets/family_badge.dart';
import '../ads/ads_campaigns_screen.dart';

/// Replaceable in tests: whether the site's invitation system is on, read from the settings the
/// app already loads rather than by calling a route that 404s while the feature is off.
///
/// The site answers `system.invitation_enabled` (0/1) and `user.can_invite_users`. Both have to be
/// on: the switch says the feature exists, the flag says this member may use it. The entry stays
/// hidden otherwise, so no button is offered that would answer 404.
Future<bool> Function() invitationsEnabledProbe = () async {
  try {
    final r = await sendAPIRequest('app/settings');
    if (r['statusCode'] != 200) return false;
    final b = r['body'];
    final data = b is Map ? b['data'] : null;
    if (data is! Map) return false;
    final system = data['system'];
    final user = data['user'];
    final enabled = system is Map && isTrue(system['invitation_enabled']);
    final allowed = user is Map ? isTrue(user['can_invite_users']) : false;
    return enabled && allowed;
  } catch (_) {
    return false;
  }
};

@RoutePage()
class SettingsScreen extends StatelessWidget {
  static const routeName = 'settings';

  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: Text(context.tr("Settings")),
        actions: [
          IconButton(
            onPressed: () {
              showModalBottomSheet(
                context: context,
                useSafeArea: true,
                useRootNavigator: true,
                isScrollControlled: true,
                builder: (context) {
                  return QRCodeModal();
                },
              );
            },
            icon: SvgPicture.asset(
              'assets/images/icons/settings/qr.svg',
              width: 24,
              height: 24,
              colorFilter: ColorFilter.mode(
                Theme.of(context).colorScheme.onSurface,
                BlendMode.srcIn,
              ),
            ),
          ),
        ],
      ),
      body: _Body(),
    );
  }
}

class _Body extends ConsumerStatefulWidget {
  const _Body();

  @override
  ConsumerState<_Body> createState() => _BodyState();
}

class _BodyState extends ConsumerState<_Body> {
  @override
  void initState() {
    super.initState();
    /* only sections the server reports as exactly on are listed; a failed read lists none */
    loadAvailableSections().then((l) {
      if (mounted) setState(() => _sections = l);
    });
    invitationsEnabledProbe().then((on) {
      if (mounted && on) setState(() => _invitationsOn = true);
    });
  }

  bool uploadingImage = false;

  // API Call: deleteProfilePicture
  Future<void> deleteProfilePicture() async {
    if (uploadingImage) return;
    setState(() {
      uploadingImage = true;
    });
    // delete the image
    final response = await sendAPIRequest(
      'user/image_delete',
      method: 'POST',
      body: {
        'handle': 'picture-user',
      },
    );
    setState(() {
      uploadingImage = false;
    });
    if (response['statusCode'] == 200) {
      var userPicture = "${response['body']['data']}";
      // update user provider data
      ref.read(userProvider.notifier).update('user_picture', userPicture);
      ref.read(userProvider.notifier).update('user_picture_default', true);
    } else {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          snackBarError(response['body']['message']),
        );
    }
  }

  Future<void> _changePicture() async {
    final $system = ref.read(systemProvider);
    final response = await showImageUploadOptions(
      context: context,
      handle: 'picture-user',
      setUploadingState: (isUploading) => setState(() => uploadingImage = isUploading),
    );
    if (!mounted) return;
    if (response != null) {
      ref.read(userProvider.notifier).update('user_picture', "${$system['system_uploads']}/$response");
      ref.read(userProvider.notifier).update('user_picture_default', false);
    }
  }

  List<String> _sections = const [];
  bool _invitationsOn = false;

  IconData _sectionIcon(String s) => const {
        'popular': Icons.local_fire_department_outlined,
        'discover': Icons.explore_outlined,
        'saved': Icons.bookmark_border,
        'scheduled': Icons.schedule,
        'memories': Icons.history,
      }[s]!;

  void _push(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

  @override
  Widget build(BuildContext context) {
    final $user = ref.watch(userProvider);
    final tile = Theme.of(context).colorScheme.surfaceContainerHighest;
    final page = Theme.of(context).colorScheme.surface;
    final ink = Theme.of(context).colorScheme.onSurface;
    final username = ($user['user_name'] ?? '').toString();
    final picture = ($user['user_picture'] ?? '').toString();

    Widget shortcut(String key, IconData icon, Color color, String label, VoidCallback onTap) => InkWell(
          key: Key('shortcut_$key'),
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: tile, borderRadius: BorderRadius.circular(14)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Icon(icon, color: color, size: 28),
                const SizedBox(height: 14),
                Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: ink, height: 1.15)),
              ],
            ),
          ),
        );

    Widget row(IconData icon, String label, VoidCallback onTap, {Color? color, String? key}) => ListTile(
          key: key == null ? null : Key(key),
          dense: true,
          leading: Icon(icon, color: color ?? ink),
          title: Text(label, style: TextStyle(fontWeight: FontWeight.w600, color: color ?? ink)),
          trailing: const Icon(Icons.chevron_right, size: 20),
          onTap: onTap,
        );

    Widget group(IconData icon, String title, List<Widget> children, {String? key}) => Container(
          decoration: BoxDecoration(color: tile, borderRadius: BorderRadius.circular(14)),
          clipBehavior: Clip.antiAlias,
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: key == null ? null : Key(key),
              leading: Icon(icon, color: ink),
              title: Text(title, style: TextStyle(fontWeight: FontWeight.w700, color: ink)),
              children: children,
            ),
          ),
        );

    final shortcuts = <Widget>[
      shortcut('profile', Icons.account_circle, const Color(0xFF1877F2), tr('Profile'),
          username.isEmpty ? () {} : () => _push(ProfileScreen(username: username))),
      shortcut('friends', Icons.group, const Color(0xFF1877F2), tr('Friends'), () => _push(const FriendsScreen())),
      shortcut('videos', Icons.ondemand_video, const Color(0xFFF3425F), tr('Videos'), () => _push(const VideosScreen())),
      shortcut('reels', Icons.movie_filter, const Color(0xFFF7B928), tr('Reels'), () => dockSelect(DockItem.reels)),
      shortcut('explore', Icons.explore, const Color(0xFF45BD62), tr('Market & jobs'), () => dockSelect(DockItem.explore)),
      shortcut('wallet', Icons.account_balance_wallet, const Color(0xFF00A884), tr('Wallet & points'), () => _push(const WalletScreen())),
      shortcut('discover', Icons.travel_explore, const Color(0xFF8E44AD), tr('Pages & groups'), () => _push(const DirectoryScreen())),
    ];

    return Container(
      color: page,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 110),
          children: [
            // Account card
            Container(
              key: const Key('account_card'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: tile, borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                Stack(children: [
                  uploadingImage
                      ? const SizedBox(height: 56, width: 56, child: CircularProgressIndicator())
                      : CircleAvatar(radius: 28, backgroundImage: picture.isEmpty ? null : NetworkImage(picture)),
                  PositionedDirectional(
                    bottom: -4,
                    end: -4,
                    child: InkWell(
                      key: const Key('change_picture'),
                      onTap: _changePicture,
                      child: CircleAvatar(radius: 12, backgroundColor: page, child: Icon(Icons.camera_alt, size: 14, color: ink)),
                    ),
                  ),
                ]),
                const SizedBox(width: 14),
                Expanded(
                  child: InkWell(
                    onTap: username.isEmpty ? null : () => _push(ProfileScreen(username: username)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(decodeHtmlEntities($user['user_fullname'] ?? ''),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      Text('@$username', textDirection: ui.TextDirection.ltr, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    ]),
                  ),
                ),
                /* adding another account from here, right beside the name, as he asked */
                IconButton(
                  key: const Key('add_account_card'),
                  tooltip: tr('Add account'),
                  onPressed: () => context.router.push(const SignInRoute()),
                  icon: const Icon(Icons.person_add_alt_1),
                ),
                if (!isTrue($user['user_picture_default']))
                  IconButton(key: const Key('delete_picture'), tooltip: tr('Delete'), onPressed: deleteProfilePicture, icon: const Icon(Icons.delete_outline)),
              ]),
            ),
            const SizedBox(height: 14),
            GridView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisExtent: 104, mainAxisSpacing: 10, crossAxisSpacing: 10),
              children: shortcuts,
            ),
            const SizedBox(height: 14),
            if (_sections.isNotEmpty)
              group(Icons.dynamic_feed_outlined, tr('More feeds'), [
                for (final sec in _sections)
                  row(_sectionIcon(sec), feedSectionTitle(sec), () => _push(FeedSectionScreen(section: sec))),
              ], key: 'group_sections'),
            if (_sections.isNotEmpty) const SizedBox(height: 10),
            group(Icons.settings_outlined, tr('Settings & privacy'), [
              row(Icons.tune_outlined, tr('My settings'), () => _push(const AccountSettingsScreen())),
              /* the site's own account page: name, username and the current password it asks for */
              row(Icons.badge_outlined, tr('Account settings'),
                  () => _push(const AccountDetailsScreen()), key: 'row_account_details'),
              row(Icons.manage_accounts_outlined, tr('Account and security'), () => _push(const AccountSecurityScreen()), key: 'row_account_security'),
              row(Icons.lock_outline, tr('Privacy'), () => _push(const PrivacySettingsScreen()), key: 'row_privacy'),
              row(Icons.notifications_outlined, tr('Notifications'), () => _push(const NotificationsSettingsScreen()), key: 'row_notifications'),
              const _NotificationPermissionRow(),
              row(Icons.language, tr('Language'), () => context.router.push(const SettingsLanguagesRoute())),
              row(Icons.brightness_6_outlined, tr('Appearance'), () => context.router.push(const SettingsThemeRoute())),
              row(Icons.apps, tr('App icon'), () => _push(const AppIconScreen()), key: 'row_app_icon'),
              row(Icons.block, tr('Blocking'), () => context.router.push(const SettingsBlockingRoute())),
              row(
                Icons.switch_account_outlined,
                tr('Accounts'),
                () => showAccountSwitcher(
                  context,
                  onAddAccount: () => context.router.push(const SignInRoute()),
                  onSwitched: (_) => goHome(ref, context: context),
                  onSignedOut: (left) {
                    /* the sheet signs one account out; when it was the last one the session in
                       memory goes with it, or the shell keeps drawing a member who has left */
                    if (left == null) {
                      ref.read(userProvider.notifier).set(<String, dynamic>{});
                      context.router.replaceAll([const SignInRoute()]);
                    }
                  },
                ),
                key: 'row_accounts',
              ),
              /* the site keeps the address book in settings (/settings/addresses); the app had it
                 only inside the cart, so a member looking for it where the site puts it found
                 nothing */
              row(Icons.location_on_outlined, tr('Your addresses'), () => _push(const AddressesScreen()),
                  key: 'row_addresses'),
              row(Icons.devices_outlined, tr('Active sessions'), () => _push(const SessionsScreen()), key: 'row_sessions'),
              row(Icons.verified_outlined, tr('Get verified'), () => _push(const VerificationScreen()), key: 'row_verification'),
              /* the site keeps the membership plan and its history in settings (/settings/membership);
                 the app had the same page only as a "Pro packages" drawer entry */
              row(Icons.workspace_premium_outlined, tr('Membership'), () => _push(const PackagesScreen()),
                  key: 'row_membership'),
              row(Icons.payments_outlined, tr('Monetization'), () => _push(const MonetizationSettingsScreen()),
                  key: 'row_monetization'),
              /* the site keeps the connected apps and the download-my-information pages in
                 settings; both routes are live now (feed/settings/apps, feed/settings/information) */
              row(Icons.apps, tr('Apps'), () => _push(const ConnectedAppsScreen()), key: 'row_apps'),
              row(Icons.download_outlined, tr('Your information'), () => _push(const InformationScreen()),
                  key: 'row_information'),
              /* the site's own membership, market and funding settings pages: separate forms on
                 alsrori.com, and the app had no screen for any of them */
              row(Icons.workspace_premium_outlined, tr('Membership settings'),
                  () => _push(const SettingsPageScreen(page: SettingsPage.membership)), key: 'row_settings_membership'),
              row(Icons.storefront_outlined, tr('Market settings'),
                  () => _push(const SettingsPageScreen(page: SettingsPage.market)), key: 'row_settings_market'),
              row(Icons.volunteer_activism_outlined, tr('Funding settings'),
                  () => _push(const SettingsPageScreen(page: SettingsPage.funding)), key: 'row_settings_funding'),
              row(Icons.link, tr('Linked accounts'), () => _push(const AccountsSettingsScreen()),
                  key: 'row_linked_accounts'),
              if (familyRequestsOpen(ref.watch(familyFlagsProvider)))
                row(Icons.family_restroom, tr('Al-Sorori family verification'), () => _push(const FamilyScreen()), key: 'row_family'),
              /* the row needs both: the site's own switch and the routes behind it
                 (feed/invitations, /generate, /email all answer 404 today) */
              if (_invitationsOn && kInvitations) row(Icons.mail_outline, tr('Invitations'), () => _push(const InvitationsScreen()), key: 'row_invitations'),
              row(Icons.delete_outline, tr('Delete Account'), () => context.router.push(const SettingsDeleteRoute()),
                  color: Colors.red.shade400),
            ], key: 'group_settings'),
            const SizedBox(height: 10),
            group(Icons.campaign_outlined, tr('Ads'), [
              row(Icons.campaign_outlined, tr('My ad campaigns'), () => _push(const AdsCampaignsScreen())),
              row(Icons.account_balance_wallet_outlined, tr('Wallet & points'), () => _push(const WalletScreen())),
              // the marketplace has no JSON route yet, so its own site page is shown read-only
              row(Icons.receipt_long_outlined, tr('My orders'), () => _push(const MyOrdersScreen()),
                  key: 'row_market_orders'),
              row(Icons.storefront_outlined, tr('My sales'), () => _push(const MySalesScreen()),
                  key: 'row_market_sales'),
            ], key: 'group_ads'),
            if (ref.watch(moneyStatusProvider).value?.supportCenter ?? false) ...[
              const SizedBox(height: 10),
              group(Icons.support_agent, tr('Support'), [
                row(Icons.support_agent, tr('Support tickets'), () => _push(const SupportScreen()), key: 'row_support'),
              ], key: 'group_support'),
            ],
            const SizedBox(height: 14),
            /* the number a member reads back when he reports something: it has to be on a screen he
               can open, not only in the store listing */
            Center(
              child: Text(
                '${tr('Version')} $kAppVersionLine',
                key: const Key('settings_version'),
                /* the theme's secondary ink: 60% of the primary ink is a ghost on a light page,
                   and the version line is the line a person reads when something looks wrong */
                style: TextStyle(
                    fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.tonal(
              key: const Key('sign_out'),
              style: FilledButton.styleFrom(backgroundColor: tile, foregroundColor: ink, minimumSize: const Size.fromHeight(48)),
              onPressed: () => signOutCurrentAccount(context, ref),
              child: Text(tr('Sign Out'), style: TextStyle(color: ink, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Whether the phone lets this app notify him, and whether the site actually holds this device's
/// push id, with a way to change either. The app used to ask once, write the id once, and say
/// nothing when either failed, so a refused permission or a dropped write looked exactly like a
/// feature that does not exist.
class _NotificationPermissionRow extends ConsumerStatefulWidget {
  const _NotificationPermissionRow();

  @override
  ConsumerState<_NotificationPermissionRow> createState() =>
      _NotificationPermissionRowState();
}

class _NotificationPermissionRowState
    extends ConsumerState<_NotificationPermissionRow> {
  bool? _on;
  bool _retrying = false;

  @override
  void initState() {
    super.initState();
    _read();
    pushRegistrationState.addListener(_rebuild);
  }

  @override
  void dispose() {
    pushRegistrationState.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<void> _read() async {
    final on = await pushPermissionGranted();
    if (mounted) setState(() => _on = on);
  }

  /// Writes the device id to the site again, so a write that failed earlier is not lost.
  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      final id = await getOneSignalId(askPermission: false);
      if (id != null && id.isNotEmpty) {
        final stored = await sendPushIdToSite(id);
        if (stored && mounted) {
          ref
              .read(userProvider.notifier)
              .update('session_onesignal_user_id', id);
        }
      }
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    final on = _on;
    final off = on == false;
    final notStored =
        on == true && pushRegistrationState.value == PushRegistrationState.failed;
    final red = Colors.red.shade400;
    final String line = on == null
        ? tr('Checking')
        : off
            ? tr('Notifications are off. Tap to open your phone settings and turn them on.')
            : notStored
                ? tr('The site does not have this device yet. Tap to try again.')
                : tr('On');
    return ListTile(
      key: const Key('row_device_notifications'),
      dense: true,
      leading: Icon(
          off
              ? Icons.notifications_off_outlined
              : notStored
                  ? Icons.notifications_paused_outlined
                  : Icons.notifications_active_outlined,
          color: off || notStored ? red : ink),
      title: Text(tr('Notifications on this device'),
          style: TextStyle(fontWeight: FontWeight.w600, color: ink)),
      subtitle: Text(line,
          style: TextStyle(
              color: off || notStored ? red : theme.colorScheme.outline,
              fontSize: 12)),
      trailing: _retrying
          ? const SizedBox(
              width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.chevron_right, size: 20),
      onTap: () async {
        if (off) {
          await openNotificationSettings();
          await _read();
        } else if (notStored) {
          await _retry();
        } else {
          await openNotificationSettings();
          await _read();
        }
      },
    );
  }
}
