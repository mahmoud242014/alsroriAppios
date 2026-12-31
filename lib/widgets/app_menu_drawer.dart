import 'dart:ui' as ui;

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/identity_provider.dart';
import '../providers/user_provider.dart';
import '../routes/router.gr.dart';
import '../utilities/accounts.dart';
import '../utilities/sign_out.dart';
import '../utilities/functions.dart';
import '../utilities/push/push_service.dart';
import '../screens/feed/blogs_screen.dart';
import '../screens/feed/directory_screen.dart';
import '../screens/feed/explore_screen.dart';
import '../screens/feed/offers_screen.dart';
import '../screens/feed/movies_screen.dart';
import '../screens/feed/funding_screen.dart';
import '../screens/feed/games_screen.dart';
import '../screens/feed/events_screen.dart';
import '../screens/feed/feed_sections_screen.dart';
import '../screens/feed/friends_screen.dart';
import '../screens/feed/groups_screen.dart';
import '../screens/feed/market_browse_screen.dart';
import '../screens/feed/points_screen.dart';
import '../screens/feed/profile_screen.dart';
import '../screens/feed/reels_screen.dart';
import '../screens/feed/support_screens.dart';
import '../screens/feed/wallet_summary_screen.dart';
import '../screens/packages/packages_screen.dart';
import '../screens/feed/developer_portal_screen.dart';
import '../screens/feed/watch_screen.dart';
import '../screens/feed/space_admin_screen.dart';
import '../screens/settings/settings_screen.dart';
import '../screens/settings/verification_screen.dart';
import '../screens/sign_in/sign_in_screen.dart';
import 'account_switcher.dart';
import 'developer_card.dart';
import '../screens/feed/my_pages_screen.dart';
import '../../screens/feed/forums_screen.dart';
import '../screens/ads/ads_campaigns_screen.dart';
import '../screens/feed/space_screen.dart';
import '../utilities/managed_pages.dart';
import '../utilities/page_unread.dart';
import 'identity_picker.dart';
import 'page_identity_strip.dart';

/// The app's menu, drawn the way the site's drawer draws it.
///
/// From the site worker's read of the signed-in drawer: a 320 panel on a 390 screen in rgb(36,37,38),
/// a flat dim rgba(15,23,42,0.55) behind it and no frost; a round account-switcher button at the top;
/// the profile card with the verified badge and the @username; the «اختصاراتك» tiles; the rows in
/// the site's order with «عرض المزيد» between the two halves; three collapsible rows; the
/// verification promo card; and «تسجيل الخروج».
///
/// Every row here opens a real screen. The site has rows this app has no destination for yet
/// (المجموعات needs a groups list, المناسبات needs an events list, الألعاب is a feature of its own),
/// and those are left out on purpose: a row that opens nothing is worse than a row that is not there.
const Color kMenuPanel = Color(0xFF242526);
const Color kMenuDim = Color(0x8C0F172A);
const Color kMenuInk = Color(0xFFE4E6EB);
const Color kMenuMuted = Color(0xFFB0B3B8);
const Color kMenuTile = Color(0xFF3A3B3C);

Future<void> showAppMenu(BuildContext context) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Menu'),
    barrierColor: kMenuDim,
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (context, _, __) => const _MenuPanel(),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      /* the panel slides in from the start edge, which is the right on an Arabic screen. The offset
         is mirrored with the reading direction, so it is -1 in Arabic: +1 would bring the panel in
         from the left, off the far edge from where it lands. */
      final rtl = Directionality.of(context) == ui.TextDirection.rtl;
      return SlideTransition(
        position: Tween<Offset>(begin: Offset(rtl ? -1 : 1, 0), end: Offset.zero).animate(curved),
        child: child,
      );
    },
  );
}

class _MenuPanel extends ConsumerStatefulWidget {
  const _MenuPanel();

  @override
  ConsumerState<_MenuPanel> createState() => _MenuPanelState();
}

class _MenuPanelState extends ConsumerState<_MenuPanel> {

  /// The menu follows the theme: the panel, its text and its cards are the dark set on a dark
  /// build and the theme's own surfaces on a light one. The pages sheet under it is already light
  /// in light mode, so a dark panel above a white sheet was the thing that looked wrong.
  bool get _dark => Theme.of(context).brightness == Brightness.dark;
  ColorScheme get _scheme => Theme.of(context).colorScheme;
  Color get _panel => _dark ? kMenuPanel : _scheme.surface;
  Color get _ink => _scheme.onSurface;
  Color get _muted =>
      _dark ? kMenuMuted : _scheme.onSurface.withValues(alpha: 0.65);
  Color get _tile => _dark ? kMenuTile : _scheme.surfaceContainerHighest;
  Color get _card => _dark ? const Color(0xFF2A2B2C) : _scheme.surfaceContainerHighest;
  Color get _cardBorder => _dark ? const Color(0xFF3A3B3C) : _scheme.outlineVariant;

  bool _more = false;

  /// The unread notifications of every page this account administers, and their total. Read when
  /// the menu opens; empty means the site sent none and no badge is drawn.
  List<PageUnread> _pageUnread = const <PageUnread>[];
  int _pageUnreadTotal = 0;

  @override
  void initState() {
    super.initState();
    loadPageUnread().then((r) {
      if (!mounted) return;
      setState(() {
        _pageUnread = r.pages;
        _pageUnreadTotal = r.total;
      });
    });
  }

  /// The pages this account administers, as a switcher: the same list the composers offer, so a
  /// page can be opened from the menu instead of walked to through My pages.
  Future<void> _showPageSwitcher() async {
    final pages = await loadManagedPages();
    if (!mounted) return;
    if (pages.isEmpty) {
      _go(const MyPagesScreen());
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(tr('Your pages'), style: Theme.of(ctx).textTheme.titleMedium),
          ),
          for (final page in pages)
            ListTile(
              key: ValueKey('menu_page_${page.id}'),
              leading: IdentityAvatar(picture: page.picture, name: page.name),
              title: Text(page.name),
              trailing: () {
                final unread = _pageUnread
                    .where((u) => u.pageId == page.id)
                    .fold<int>(0, (a, b) => a + b.unread);
                /* the count sits beside the door to the page's own screen: the row switches the
                   identity, and the arrow opens the page without switching to it */
                return Row(mainAxisSize: MainAxisSize.min, children: [
                  if (unread > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                          color: const Color(0xFFD93025),
                          borderRadius: BorderRadius.circular(10)),
                      child: Text('$unread',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                    ),
                  IconButton(
                    key: ValueKey('menu_page_open_${page.id}'),
                    icon: const Icon(Icons.chevron_right),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _go(SpaceScreen(type: 'page', id: page.id));
                    },
                  ),
                ]);
              }(),
              /* the row switches the identity: the menu item is called «Your pages», and opening
                 a page's screen left the app speaking as the person, which is the defect */
              onTap: () async {
                await ref.read(activeIdentityProvider.notifier).use(page);
                if (ctx.mounted) Navigator.pop(ctx);
              },
            ),
          ListTile(
            key: const ValueKey('menu_pages_all'),
            leading: const Icon(Icons.list_alt),
            title: Text(tr('All pages')),
            onTap: () {
              Navigator.pop(ctx);
              _go(const MyPagesScreen());
            },
          ),
        ]),
      ),
    );
  }
  final Set<String> _open = <String>{};

  /// The site's own way out, the same one Settings uses: the server ends this token, the phone
  /// stops receiving for this account, the account leaves the list, and whichever account is left
  /// takes over. A menu row that only opened Settings was a row that did not do what it said.
  /// The site's own way out, the same one Settings uses: best effort on the server, and the phone
  /// always leaves the session (see `signOutCurrentAccount`).
  Future<void> _signOut() async {
    Navigator.of(context).pop();
    await signOutCurrentAccount(context, ref);
  }

  /* The accounts sheet used to open over the menu, which stayed behind it: the panel was cut at
     the sheet's edge and the rest of its rows sat under a sheet about something else. The menu
     closes first, and the sheet opens from the navigator's own context, which outlives it. */
  void _openAccounts() {
    final nav = Navigator.of(context, rootNavigator: true);
    Navigator.of(context).pop();
    WidgetsBinding.instance.addPostFrameCallback((_) => showAccountSwitcher(
          nav.context,
          onAddAccount: () {
            Navigator.of(nav.context).pop();
            nav.push(MaterialPageRoute(builder: (_) => const SignInScreen()));
          },
        ));
  }

  void _go(Widget screen) {
    Navigator.of(context).pop();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final user = ref.watch(userProvider);
    /* the page this account is speaking as, when there is one: the card, the name and the way back
       all follow it, so a page mode is never invisible */
    final asPage = ref.watch(activeIdentityProvider);
    final name = asPage != null
        ? asPage.name
        : _first(user, const ['name', 'full_name', 'user_name', 'username']);
    final username = asPage != null ? '' : _first(user, const ['user_name', 'username']);
    final picture = asPage != null
        ? asPage.picture
        : _first(user, const ['picture', 'user_picture', 'picture_thumb']);
    final verified = asPage == null &&
        (user['verified'] == true || user['verified'] == 1 || user['verified'] == '1');

    /* the reading-start edge: right in Arabic, left in English. centerEnd put the Arabic panel on
       the left with the dimmed page on its right, which is the mirror image of every Arabic menu. */
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Material(
        color: _panel,
        child: SizedBox(
          key: const ValueKey('app_menu_panel'),
          width: width * 0.85 > 320 ? 320 : width * 0.85,
          height: double.infinity,
          child: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 18),
              children: [
                /* The account switch used to float above the avatar as a bare reload arrow, which
                   read as a stray refresh button over the picture. It sits at the end of the
                   profile row now, where the account it switches is. */
                _profileCard(name: name, username: username, picture: picture, verified: verified),
                if (asPage != null)
                  PageIdentityStrip(background: _tile, ink: _ink),
                const SizedBox(height: 16),
                Text(tr('Your shortcuts'),
                    style: TextStyle(color: _muted, fontSize: 12.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Row(children: [
                  _shortcut(key: 'saved', icon: Icons.bookmark, label: tr('Saved row'), color: const Color(0xFF1D6FE0),
                      onTap: () => _go(const FeedSectionScreen(section: 'saved'))),
                  const SizedBox(width: 8),
                  _shortcut(key: 'reels', icon: Icons.movie, label: tr('Reels'), color: const Color(0xFFB23A8A),
                      onTap: () => _go(const ReelsScreen())),
                  const SizedBox(width: 8),
                  _shortcut(key: 'groups', icon: Icons.groups, label: tr('Groups'), color: const Color(0xFFB26A00),
                      onTap: () => _go(const GroupsScreen())),
                  const SizedBox(width: 8),
                  _shortcut(key: 'pages', icon: Icons.flag, label: tr('Pages'), color: const Color(0xFF2E7D5B),
                      onTap: () => _go(const DirectoryScreen())),
                ]),
                const SizedBox(height: 14),
                _row(key: 'friends', icon: Icons.people_outline, label: tr('Friends'), onTap: () => _go(const FriendsScreen())),
                _row(key: 'ads', icon: Icons.dashboard_outlined, label: tr('Control panel'), onTap: () => _go(const AdsCampaignsScreen())),
                _row(
                    key: 'my_pages_row',
                    icon: Icons.flag_outlined,
                    label: tr('My pages'),
                    badge: _pageUnreadTotal,
                    onTap: () => _go(const MyPagesScreen())),
                /* «صفحاتي» opens the pages screen; this row switches who the app speaks as. Two
                   rows with almost the same name said nothing about the difference, so this one
                   says what it does. */
                _row(
                    key: 'page_switcher_row',
                    icon: Icons.swap_horiz,
                    label: tr('Switch to a page'),
                    onTap: _showPageSwitcher),
                /* Saved, Reels, Groups and Pages are the shortcuts above: the same destination
                   twice in one screen made the menu look like a list of duplicates. */
                _moreToggle(),
                if (_more) ...[
                  _row(key: 'events', icon: Icons.event_outlined, label: tr('Events'),
                      onTap: () => _go(const EventsScreen())),
                  _row(key: 'market', icon: Icons.shopping_bag_outlined, label: tr('Market'), onTap: () => _go(const MarketBrowseScreen())),
                  /* the app's own blogs screen: the list plus writing an article, which the explore
                     tab only ever opened as a filtered feed */
                  _row(key: 'blogs', icon: Icons.article_outlined, label: tr('Blogs'),
                      onTap: () => _go(const BlogsScreen())),
                  _row(key: 'wallet', icon: Icons.account_balance_wallet_outlined, label: tr('Wallet'),
                      onTap: () => _go(const WalletSummaryScreen())),
                  _row(key: 'memories', icon: Icons.history, label: tr('Memories'),
                      onTap: () => _go(const FeedSectionScreen(section: 'memories'))),
                  _row(key: 'funding', icon: Icons.volunteer_activism_outlined, label: tr('Funding'),
                      onTap: () => _go(const FundingScreen())),
                  _row(key: 'offers', icon: Icons.local_offer_outlined, label: tr('Offers'),
                      onTap: () => _go(const OffersScreen())),
                  _row(key: 'jobs', icon: Icons.work_outline, label: tr('Jobs'),
                      onTap: () => _go(const JobsScreen())),
                  _row(key: 'courses', icon: Icons.school_outlined, label: tr('Courses'),
                      onTap: () => _go(const CoursesScreen())),
                  /* forums has its own screen now (forums/list and the board and thread routes), so
                     the row is back where the site's drawer has it: after the courses */
                  _row(key: 'forums', icon: Icons.forum_outlined, label: tr('Forums'),
                      onTap: () => _go(const ForumsScreen())),


                  /* the site's own drawer has the games row in this list, so the app has it too */
                  _row(key: 'movies', icon: Icons.local_movies_outlined, label: tr('Movies'),
                      onTap: () => _go(const MoviesScreen())),
                  _row(key: 'games', icon: Icons.videogame_asset_outlined, label: tr('Games'),
                      onTap: () => _go(const GamesScreen())),
                  /* the site's Watch page is its own screen, not a feed tab */
                  _row(key: 'watch', icon: Icons.play_circle_outline, label: tr('Watch'),
                      onTap: () => _go(const WatchScreen())),
                ],
                const SizedBox(height: 8),
                _collapsible(
                  key: 'help',
                  icon: Icons.help_outline,
                  label: tr('Help and support'),
                  children: [
                    _subRow(key: 'support', label: tr('Support'), onTap: () => _go(const SupportScreen())),
                  ],
                ),
                _collapsible(
                  key: 'settings',
                  icon: Icons.settings_outlined,
                  label: tr('Settings and privacy'),
                  children: [
                    /* speaking as a page, settings are the page's: its info, its members, its
                       admins. The account's own settings are a different screen about somebody
                       who is not the one sending. */
                    _subRow(
                        key: 'settings_all',
                        label: tr(asPage != null ? 'Page settings' : 'Settings'),
                        onTap: () => _go(asPage != null
                            ? SpaceAdminScreen(
                                type: 'page', id: asPage.id, title: asPage.name)
                            : const SettingsScreen())),
                  ],
                ),
                _collapsible(
                  key: 'upgrades',
                  icon: Icons.tune,
                  label: tr('Upgrades'),
                  children: [
                    _subRow(key: 'pro', label: tr('Pro packages'), onTap: () => _go(const PackagesScreen())),
                    _subRow(key: 'badge', label: tr('Verified badge'), onTap: () => _go(const VerificationScreen())),
                    _subRow(key: 'points', label: tr('Points and rewards'), onTap: () => _go(const PointsScreen())),
                  ],
                ),
                const SizedBox(height: 14),
                /* the verification promo is about the person's own account: while the app speaks
                   as a page it is a card about somebody who is not sending */
                if (asPage == null) _promoCard(),
                /* the site's developer portal (API keys, apps, OAuth) is its own pages, so the
                   row opens them in the app rather than rebuilding a screen around secrets */
                _row(
                  key: 'developer_portal',
                  icon: Icons.terminal,
                  label: tr('Developer portal'),
                  onTap: () => _go(const DeveloperPortalScreen()),
                ),
                /* where the site's own dropdown keeps its last entry: just above sign out */
                /* the developer row is the person's: in page mode nothing of the account is left on screen */
                if (asPage == null) _developerRow(),
                const SizedBox(height: 6),
                _row(
                  key: 'sign_out_row',
                  icon: Icons.logout,
                  label: tr('Sign Out'),
                  onTap: _signOut,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _first(Map<String, dynamic> user, List<String> keys) {
    for (final k in keys) {
      final v = user[k];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return '';
  }

  Widget _roundButton({Key? key, required IconData icon, required String tooltip, required VoidCallback onTap}) =>
      Tooltip(
        message: tooltip,
        child: GestureDetector(
          key: key,
          onTap: onTap,
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(shape: BoxShape.circle, color: _tile),
            child: Icon(icon, color: _ink, size: 20),
          ),
        ),
      );

  Widget _profileCard({required String name, required String username, required String picture, required bool verified}) =>
      GestureDetector(
        key: const ValueKey('app_menu_profile'),
        onTap: username.isEmpty ? null : () => _go(ProfileScreen(username: username)),
        child: Row(children: [
          /* one avatar for every identity: it caches, resolves a bare path and falls back to the
             initial when the picture will not load */
          IdentityAvatar(picture: picture, name: name, size: 48),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: _ink, fontSize: 15, fontWeight: FontWeight.w800)),
                ),
                if (verified) ...[
                  const SizedBox(width: 4),
                  const Icon(Icons.verified, color: Color(0xFF4FA3FF), size: 15),
                ],
              ]),
              if (username.isNotEmpty)
                Text('\u200E@$username',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: _muted, fontSize: 12.5)),
            ]),
          ),
          _roundButton(
            key: const ValueKey('app_menu_switch_account'),
            icon: Icons.swap_horiz,
            tooltip: tr('Switch account'),
            onTap: _openAccounts,
          ),
        ]),
      );

  Widget _shortcut({
    required String key,
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) =>
      Expanded(
        child: GestureDetector(
          key: ValueKey('app_menu_shortcut_$key'),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(color: _tile, borderRadius: BorderRadius.circular(12)),
            child: Column(children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(9)),
                child: Icon(icon, color: Colors.white, size: 17),
              ),
              const SizedBox(height: 6),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: _ink, fontSize: 11, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      );

  Widget _row(
          {required String key,
          required IconData icon,
          required String label,
          required VoidCallback onTap,
          int badge = 0}) =>
      InkWell(
        key: ValueKey('app_menu_row_$key'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
          child: Row(children: [
            Icon(icon, color: _ink, size: 21),
            const SizedBox(width: 14),
            /* the count belongs to the name it counts for: out at the row's far edge it read as a
               badge on the menu rather than on this row */
            Flexible(
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: _ink, fontSize: 14, fontWeight: FontWeight.w600)),
                ),
                if (badge > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    key: ValueKey('app_menu_badge_$key'),
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                        color: const Color(0xFFD93025), borderRadius: BorderRadius.circular(10)),
                    child: Text('$badge',
                        style: const TextStyle(
                            color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                  ),
                ],
              ]),
            ),
            const Spacer(),
            /* every row here opens a screen, so every row says so. Three rows of eighteen had an
               arrow, which read as a mark on those three rather than a sign of the others. */
            const SizedBox(width: 6),
            Icon(Icons.chevron_left, color: _muted, size: 18),
          ]),
        ),
      );

  /// The developer entry: his photo where the row's icon goes, so the row is recognisable before
  /// it is read.
  Widget _developerRow() => InkWell(
        key: const ValueKey('app_menu_row_developer'),
        onTap: () => showDeveloperCard(context),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: Image.asset(
                developerIconAsset,
                width: 24,
                height: 24,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              /* the label is his own wording, in English, exactly as he wrote it */
              child: Text(developerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: _ink, fontSize: 14, fontWeight: FontWeight.w600)),
            ),
          ]),
        ),
      );

  Widget _moreToggle() => InkWell(
        key: const ValueKey('app_menu_more'),
        onTap: () => setState(() => _more = !_more),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
          child: Row(children: [
            Icon(Icons.expand_more, color: _ink, size: 21),
            const SizedBox(width: 14),
            Text(_more ? tr('Show less') : tr('Show more'),
                style: TextStyle(color: _ink, fontSize: 14, fontWeight: FontWeight.w600)),
          ]),
        ),
      );

  Widget _collapsible({
    required String key,
    required IconData icon,
    required String label,
    required List<Widget> children,
  }) {
    final open = _open.contains(key);
    return Column(children: [
      InkWell(
        key: ValueKey('app_menu_group_$key'),
        onTap: () => setState(() => open ? _open.remove(key) : _open.add(key)),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
          child: Row(children: [
            Icon(icon, color: _ink, size: 21),
            const SizedBox(width: 14),
            Expanded(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: _ink, fontSize: 14, fontWeight: FontWeight.w600)),
            ),
            Icon(open ? Icons.expand_less : Icons.expand_more, color: _muted, size: 20),
          ]),
        ),
      ),
      if (open) Padding(padding: const EdgeInsetsDirectional.only(start: 34), child: Column(children: children)),
    ]);
  }

  Widget _subRow({required String key, required String label, required VoidCallback onTap}) => InkWell(
        key: ValueKey('app_menu_sub_$key'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(label, style: TextStyle(color: _muted, fontSize: 13.5)),
          ),
        ),
      );

  Widget _promoCard() => Container(
        key: const ValueKey('app_menu_promo'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _cardBorder),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Get the verified badge on Alsrori'),
              style: TextStyle(color: _ink, fontSize: 13.5, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(tr('Verify your account and let people know it is really you.'),
              style: TextStyle(color: _muted, fontSize: 11.5, height: 1.4)),
          const SizedBox(height: 10),
          GestureDetector(
            key: const ValueKey('app_menu_promo_more'),
            onTap: () => _go(const VerificationScreen()),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(color: _tile, borderRadius: BorderRadius.circular(8)),
              child: Text(tr('Learn more'),
                  style: TextStyle(color: _ink, fontSize: 12.5, fontWeight: FontWeight.w700)),
            ),
          ),
        ]),
      );
}