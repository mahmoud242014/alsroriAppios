import 'post_composer_screen.dart';
import 'tips_sheet.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:auto_route/auto_route.dart' show AutoRouterX;
import '../../routes/router.gr.dart' show ConversationRoute, SignInRoute;

import '../../providers/feed_provider.dart';
import '../../utilities/functions.dart';
import '../../widgets/post_card.dart' show PostCard;
import 'edit_profile_screen.dart';
import 'money_gifts.dart';
import 'pokes_screen.dart';
import 'wallet_actions.dart' show openSendMoneyTo;
import 'friends_screen.dart';
import 'profile_tab_screen.dart';
import 'story_viewer_screen.dart';
import 'new_highlight_screen.dart';
import '../../utilities/story_highlights.dart';
import '../../widgets/profile_highlights.dart';
import '../../widgets/photo_gallery.dart';
import '../../widgets/account_switcher.dart';
import '../../widgets/profile_details.dart';
import '../../utilities/profile_about.dart';
import '../../modals/report_modal.dart';
import '../../widgets/family_badge.dart';

/// The original address behind a possibly resized profile image. The site's own `<key>_full`
/// wins when it sent one; otherwise the thumb -> original map filled by [useThumbs] is asked, so
/// the full-screen viewer shows the real picture rather than the resized copy drawn on the header.
String profileImageFull(Map p, String key, String value) {
  final f = (p['${key}_full'] ?? '').toString();
  return imageToOpen(f.isNotEmpty ? f : value);
}

/// The user map the conversation header needs, built from a feed/profile payload. Every field the
/// header reads is a non-null string; nothing is invented (no last seen when the profile has none).
Map<String, dynamic> chatUserFromProfile(Map p) => {
      'user_id': '${p['user_id']}',
      'user_fullname': '${p['user_fullname'] ?? p['user_name'] ?? ''}',
      'user_picture': '${p['user_picture'] ?? ''}',
      'user_is_online': '${p['user_is_online'] ?? '0'}',
      'user_last_seen': '${p['user_last_seen'] ?? ''}',
    };

/// Block and unblock use the deployed token route POST user/connect (body do, id; uid normalized by the
/// server). Verified from the website source (main, 6:18 PM): success is HTTP 200 with status "success", an
/// empty data array and a timestamp; errors come back as proper 400/403/404/500. The website's session route
/// can answer HTTP 200 with a login/error "callback" instead, so HTTP 200 alone is never trusted here:
/// success needs the explicit envelope. Not verified: the deployed route on the live host (no production
/// request was made) and the existing server behavior that lets admins/moderators insert duplicate block rows.
bool connectSucceeded(Map r) {
  if (r['statusCode'] != 200) return false;
  final b = r['body'];
  if (b is! Map) return false;
  if (b.containsKey('callback')) return false;
  if (b['status'] != 'success') return false;
  /* deployed envelope: data is an empty array. Missing/null/map data is rejected until the website writer
     verifies an actual alternate shape. */
  final d = b['data'];
  return d is List && d.isEmpty;
}

/// Blocks a user. Replaceable in tests. True only on a contract-valid success. Never retried automatically.
Future<bool> Function(String userId) profileBlockApi = (id) async {
  try {
    final r = await sendAPIRequest('user/connect',
        method: 'POST', body: {'do': 'block', 'id': int.parse(id)});
    return connectSucceeded(r);
  } catch (_) {
    return false;
  }
};

/// Opens the one-to-one chat with this profile. Replaceable in tests.
Future<void> Function(BuildContext context, Map profile) profileOpenChat =
    (context, p) async {
  await context.router.push(ConversationRoute(
      userId: '${p['user_id']}', user: chatUserFromProfile(p)));
};

/// Another user's (or the viewer's own) profile: cover, avatar, bio, friend
/// and follow actions, and their posts. Data comes from feed/profile.
/// The profile's tab row, matching the site's own order: (view, label key).
/// Friends is the site's friend list route, the rest are /feed/profile/tab views.
const profileTabs = <(String, String)>[
  ('all', 'All'),
  ('friends', 'Friends'),
  ('photos', 'Photos'),
  ('videos', 'Videos'),
  ('blogs', 'Blogs'),
  ('products', 'Store'),
  ('pages', 'Pages'),
  ('groups', 'Groups'),
  ('events', 'Events'),
];

class ProfileScreen extends ConsumerStatefulWidget {
  final String username;

  /// Test seam: a render test draws local bytes here instead of fetching the site's images.
  /// Production passes nothing and the cached network providers are used.
  final ImageProvider Function(String url)? imageProvider;

  const ProfileScreen(
      {super.key, required this.username, this.imageProvider});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  String? _friendship;
  /* bumped after a highlight is created so the row reads the list again */
  int _highlightsVersion = 0;
  /* the about route: details, counts and the friends grid; null until it answers */
  String? _aboutFor;
  ProfileAbout? _about;
  String? _following;
  bool _busy = false;
  bool _poked = false;
  PokeAttempt? _pokeAttempt;
  String? _syncedFor;
  final List<dynamic> _morePosts = [];
  int _postPage = 0;
  bool? _postsMore; /* null = use the first page's has_more */
  bool _loadingPosts = false;

  Future<void> _loadMorePosts() async {
    setState(() => _loadingPosts = true);
    try {
      final r = await sendAPIRequest('feed/profile', queryParameters: {
        'username': widget.username,
        'offset': '${_postPage + 1}'
      });
      if (r['statusCode'] == 200) {
        final d = Map<String, dynamic>.from(r['body']['data'] ?? {});
        final got = List<dynamic>.from(d['posts'] ?? []);
        _postPage += 1;
        _morePosts.addAll(got);
        _postsMore = d['has_more'] == true && got.isNotEmpty;
      }
    } catch (_) {}
    if (mounted) setState(() => _loadingPosts = false);
  }

  /// Set once the profile is loaded and it is not the viewer's own.
  Map<String, dynamic>? _otherUserProfile;

  /// Opens one image full screen in the app's own viewer (pinch zoom, page counter).
  void _openPhoto(String url) {
    if (url.trim().isEmpty) return;
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PhotoGalleryScreen(urls: [url], initialIndex: 0)));
  }

  bool _blocking = false;

  Future<void> _confirmBlock(Map<String, dynamic> profile) async {
    if (_blocking) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('block-confirm'),
        title: Text(tr('Block User')),
        content: Text(tr('Are you sure you want to block this user?')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancel'))),
          TextButton(
              key: const ValueKey('block-yes'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Block'))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    _blocking = true;
    final bool ok;
    try {
      ok = await profileBlockApi('${profile['user_id']}');
    } finally {
      _blocking = false;
    }
    if (!mounted) return;
    if (ok) {
      _toast(tr('User blocked'));
      Navigator.of(context).maybePop();
    } else {
      /* no automatic or one-tap retry: the server may have applied the block before the answer was lost */
      _toast(tr('Could not complete the action'));
    }
  }

  void _openReport(Map profile) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (_, controller) =>
            ReportContentModal(id: '${profile['user_id']}', handle: 'user'),
      ),
    );
  }

  void _loadAbout(Map<String, dynamic> profile) {
    final id = int.tryParse('${profile['user_id'] ?? ''}') ?? 0;
    final key = '$id|${widget.username}';
    if (_aboutFor == key) return;
    _aboutFor = key;
    ProfileAboutClient().load(userId: id, username: widget.username).then((r) {
      if (!mounted) return;
      setState(() => _about = r.about);
    });
  }

  void _sync(Map<String, dynamic> profile) {
    final key = '${profile['user_id']}';
    if (_syncedFor == key) return;
    _syncedFor = key;
    _loadAbout(profile);
    _friendship = profile['friendship']?.toString();
    final mine = isTrue(profile['is_me']) || _friendship == 'me';
    final other = mine ? null : profile;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _otherUserProfile != other)
        setState(() => _otherUserProfile = other);
    });
    _following = profile['following']?.toString();
  }

  void _toast(String message, {VoidCallback? retry}) {
    if (!mounted) return;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      content: Text(message),
      action: retry == null
          ? null
          : SnackBarAction(label: tr('Retry'), onPressed: retry),
    ));
  }

  /* One poke per direction ever (server rule). The event id survives retries of
     the same action only; any definitive answer (200/400) ends the action. */
  Future<void> _poke(Map<String, dynamic> profile) async {
    if (_busy || _poked) return;
    setState(() => _busy = true);
    final uid = profile['user_id'].toString();
    var attempt = _pokeAttempt;
    if (attempt == null || attempt.userId != uid) {
      attempt = PokeAttempt(uid);
      _pokeAttempt = attempt;
    }
    try {
      final err = await sendPoke(attempt.userId, attempt.eventId);
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (err == null) _poked = true;
      });
      if (err != null) {
        _pokeAttempt = null;
        _toast(err);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(tr('Check your connection and try again'),
          retry: () => _poke(profile));
    }
  }

  Future<void> _connect(String action, Map<String, dynamic> profile) async {
    if (_busy) return;
    setState(() => _busy = true);
    var ok = false;
    try {
      final response = await sendAPIRequest('feed/connect',
          method: 'POST',
          body: {'do': action, 'id': profile['user_id'].toString()});
      ok = response['statusCode'] == 200;
      if (ok) {
        final data = response['body']?['data'];
        if (data is Map) {
          _friendship = data['friendship']?.toString() ?? _friendship;
          _following = data['following']?.toString() ?? _following;
        }
      }
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok)
      _toast(tr('Could not complete the action'),
          retry: () => _connect(action, profile));
  }

  Future<void> _confirmRemove(Map<String, dynamic> profile) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Remove friend')),
        content: Text(tr('Remove this person from your friends?')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Remove'))),
        ],
      ),
    );
    if (confirmed == true) await _connect('friend-remove', profile);
  }

  Widget _actions(Map<String, dynamic> profile) {
    /* GET feed/money/status app switches: send UI stays hidden unless the flag is 1 */
    final money = ref.watch(moneyStatusProvider).value ?? const MoneyStatus();
    if (isTrue(profile['is_me']) || _friendship == 'me') {
      final ed = profile['editable'];
      if (ed is! Map) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            key: const ValueKey('edit-profile'),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: Text(tr('Edit profile')),
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => EditProfileScreen(
                      editable: Map<String, dynamic>.from(ed))));
              if (mounted) ref.invalidate(profileProvider(widget.username));
            },
          ),
          if (money.gifts)
            OutlinedButton.icon(
              key: const ValueKey('profile-gifts-received'),
              icon: const Icon(Icons.card_giftcard, size: 18),
              label: Text(tr('Gifts received')),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const ReceivedGiftsScreen())),
            ),
          if (ref.watch(pokesEnabledProvider).value ?? false)
            OutlinedButton.icon(
              key: const ValueKey('profile-pokes'),
              icon: const Icon(Icons.waving_hand, size: 18),
              label: Text(tr('Pokes')),
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const PokesScreen())),
            ),
        ]),
      );
    }
    final buttons = <Widget>[];
    if (money.transfers)
      buttons.add(OutlinedButton.icon(
        key: const ValueKey('profile-send-money'),
        onPressed: _busy ? null : () => openSendMoneyTo(context, profile),
        icon: const Icon(Icons.payments_outlined, size: 18),
        label: Text(tr('Send money')),
      ));
    if (money.gifts)
      buttons.add(OutlinedButton.icon(
        key: const ValueKey('profile-send-gift'),
        onPressed: () => showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          builder: (_) => Padding(
            padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom),
            child: SendGiftSheet(to: profile),
          ),
        ),
        icon: const Icon(Icons.card_giftcard, size: 18),
        label: Text(tr('Send gift')),
      ));
    if (ref.watch(pokesEnabledProvider).value ?? false)
      buttons.add(OutlinedButton.icon(
        key: const ValueKey('profile-poke'),
        onPressed: _busy || _poked ? null : () => _poke(profile),
        icon: const Icon(Icons.waving_hand_outlined, size: 18),
        label: Text(_poked ? tr('Poked') : tr('Poke')),
      ));
    if (kTipsUiReleased && money.tips)
      buttons.add(OutlinedButton.icon(
        key: const ValueKey('profile-send-tip'),
        onPressed: () => showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            builder: (_) => TipSheet(to: profile)),
        icon: const Icon(Icons.volunteer_activism_outlined, size: 18),
        label: Text(tr('Send tip')),
      ));
    if (money.wallPosts)
      buttons.add(OutlinedButton.icon(
        key: const ValueKey('profile-write-wall'),
        onPressed: _busy
            ? null
            : () async {
                final r = await Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => PostComposerScreen(
                        spaceType: 'user',
                        spaceId: '${profile['user_id']}',
                        spaceTitle:
                            '${profile['user_firstname'] ?? profile['user_name'] ?? ''}')));
                if (r != null && mounted)
                  ref.invalidate(profileProvider(widget.username));
              },
        icon: const Icon(Icons.edit_note, size: 18),
        label: Text(tr('Write on wall')),
      ));
    buttons.add(OutlinedButton.icon(
      key: const ValueKey('profile-message'),
      onPressed: _busy ? null : () => profileOpenChat(context, profile),
      icon: const Icon(Icons.chat_bubble_outline, size: 18),
      label: Text(tr('Message')),
    ));
    switch (_friendship) {
      case 'remove':
        buttons.add(OutlinedButton.icon(
          onPressed: _busy ? null : () => _confirmRemove(profile),
          icon: const Icon(Icons.check, size: 18),
          label: Text(tr('Friends')),
        ));
        break;
      case 'cancel':
        buttons.add(OutlinedButton(
          onPressed: _busy ? null : () => _connect('friend-cancel', profile),
          child: Text(tr('Cancel request')),
        ));
        break;
      case 'request':
        buttons.add(FilledButton(
          onPressed: _busy ? null : () => _connect('friend-accept', profile),
          child: Text(tr('Confirm')),
        ));
        buttons.add(OutlinedButton(
          onPressed: _busy ? null : () => _connect('friend-decline', profile),
          child: Text(tr('Delete request')),
        ));
        break;
      default:
        buttons.add(FilledButton.icon(
          onPressed: _busy ? null : () => _connect('friend-add', profile),
          icon: const Icon(Icons.person_add_alt_1, size: 18),
          label: Text(tr('Add friend')),
        ));
    }
    if (_following == 'unfollow') {
      buttons.add(OutlinedButton(
        onPressed: _busy ? null : () => _connect('unfollow', profile),
        child: Text(tr('Following')),
      ));
    } else if (_following == 'follow') {
      buttons.add(OutlinedButton(
        onPressed: _busy ? null : () => _connect('follow', profile),
        child: Text(tr('Follow')),
      ));
    }
    /* One row that scrolls sideways. They used to wrap, and with six or seven of them that was
       two or three rows of buttons pushing the name, the details and the tabs down the screen. */
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Theme(
        data: theme.copyWith(
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: const Size(0, 38),
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: const Size(0, 38),
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ),
        child: SingleChildScrollView(
          key: const ValueKey('profile-actions-row'),
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (var i = 0; i < buttons.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              buttons[i],
            ],
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(profileProvider(widget.username));
    return Scaffold(
      appBar: AppBar(title: Text(widget.username), actions: [
        if (_otherUserProfile != null)
          PopupMenuButton<String>(
            key: const ValueKey('profile-menu'),
            onSelected: (v) {
              if (v == 'block') _confirmBlock(_otherUserProfile!);
              if (v == 'report') _openReport(_otherUserProfile!);
            },
            itemBuilder: (_) => [
              /* token route data/report (real reports_categories ids from app/categories) */
              PopupMenuItem(
                  key: const ValueKey('profile-report'),
                  value: 'report',
                  child: Text(tr('Report'))),
              PopupMenuItem(
                  key: const ValueKey('profile-block'),
                  value: 'block',
                  child: Text(tr('Block')))
            ],
          ),
      ]),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => _retry(),
        data: (data) {
          final profile = data['profile'];
          if (profile is! Map) return _retry();
          final p = Map<String, dynamic>.from(profile);
          _sync(p);
          final first = (data['posts'] as List?) ?? const [];
          final seenIds =
              first.map((e) => (e as Map)['post_id'].toString()).toSet();
          final posts = [
            ...first,
            ..._morePosts
                .where((e) => seenIds.add((e as Map)['post_id'].toString()))
          ];
          final hasMorePosts = _postsMore ?? (data['has_more'] == true);
          /* the site answers a bare path on some accounts and a full address on others: both
             are resolved here so the picture draws and the viewer has something to open */
          final cover = imageToOpen(p['user_cover']?.toString() ?? '');
          final pic = imageToOpen(p['user_picture']?.toString() ?? '');
          final mine = isTrue(p['is_me']) || _friendship == 'me';
          final bio = (p['user_biography'] ?? '').toString();
          /* header is one item; posts build lazily so a long history does not
             materialize every card (and its images) at once */
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: 96),
            itemCount: 1 + posts.length + (hasMorePosts ? 1 : 0),
            itemBuilder: (context, i) {
              if (i > 0) {
                if (i <= posts.length) {
                  final post = posts[i - 1];
                  return PostCard(
                      key: ValueKey('profile-post-${post['post_id']}'),
                      post: post);
                }
                return Center(
                    child: TextButton(
                        onPressed: _loadingPosts ? null : _loadMorePosts,
                        child: Text(tr('Load more'))));
              }
              return Column(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  height: 190,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: cover.isEmpty
                            ? Container(
                                color: Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerHighest)
                            : GestureDetector(
                                key: const ValueKey('profile-cover-tap'),
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _openPhoto(
                                    profileImageFull(p, 'user_cover', cover)),
                                child: widget.imageProvider != null
                                    ? Image(
                                        image: widget.imageProvider!(cover),
                                        fit: BoxFit.cover)
                                    : CachedNetworkImage(
                                        imageUrl: cover, fit: BoxFit.cover),
                              ),
                      ),
                      if (mine)
                        PositionedDirectional(
                          end: 12,
                          top: 12,
                          child: Material(
                            color: Colors.black45,
                            shape: const CircleBorder(),
                            child: IconButton(
                              key: const ValueKey('profile-cover-camera'),
                              tooltip: tr(
                                  'Editing your profile is not available yet'),
                              icon: const Icon(Icons.photo_camera_outlined,
                                  color: Colors.white),
                              onPressed: null,
                            ),
                          ),
                        ),
                      PositionedDirectional(
                        start: 16,
                        bottom: -44,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            GestureDetector(
                              key: const ValueKey('profile-avatar-tap'),
                              behavior: HitTestBehavior.opaque,
                              onTap: pic.isEmpty
                                  ? null
                                  : () => _openPhoto(
                                      profileImageFull(p, 'user_picture', pic)),
                              child: CircleAvatar(
                                radius: 48,
                                backgroundColor:
                                    Theme.of(context).scaffoldBackgroundColor,
                                child: CircleAvatar(
                                  radius: 44,
                                  backgroundImage: pic.isEmpty
                                      ? null
                                      : (widget.imageProvider?.call(pic) ??
                                          CachedNetworkImageProvider(pic,
                                              maxWidth: 192)),
                                ),
                              ),
                            ),
                            if (mine)
                              PositionedDirectional(
                                end: -4,
                                bottom: -4,
                                child: Material(
                                  color: Colors.black45,
                                  shape: const CircleBorder(),
                                  child: IconButton(
                                    key:
                                        const ValueKey('profile-avatar-camera'),
                                    iconSize: 18,
                                    visualDensity: VisualDensity.compact,
                                    tooltip: tr(
                                        'Editing your profile is not available yet'),
                                    icon: const Icon(
                                        Icons.photo_camera_outlined,
                                        color: Colors.white),
                                    onPressed: null,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 52),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          (p['user_fullname'] ?? '').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 22, fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (isTrue(p['user_verified']) || familyFlagOf(p))
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: GestureDetector(
                            key: const ValueKey('profile_badge_tap'),
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              /* tapping the mark says what it means, instead of leaving him
                                 to guess what the tick or the A stands for */
                              final said = badgeExplainer(
                                  verified: isTrue(p['user_verified']),
                                  family: familyFlagOf(p));
                              showDialog<void>(
                                context: context,
                                builder: (c) => AlertDialog(
                                  key: const ValueKey('profile_badge_dialog'),
                                  title: Text(tr(said.title)),
                                  content: Text(tr(said.body)),
                                  actions: [
                                    TextButton(
                                        key: const ValueKey('profile_badge_ok'),
                                        onPressed: () => Navigator.pop(c),
                                        child: Text(tr('OK'))),
                                  ],
                                ),
                              );
                            },
                            child: VerifiedMarks(
                                verified: isTrue(p['user_verified']),
                                family: familyFlagOf(p),
                                size: 20,
                                color: const Color(0xFF1877F2)),
                          ),
                        ),
                      if (_about != null)
                        IconButton(
                          key: const ValueKey('profile-name-menu'),
                          tooltip: tr('About'),
                          icon: const Icon(Icons.keyboard_arrow_down),
                          onPressed: _openAboutSheet,
                        ),
                      // On your own profile the name row is where the other signed-in accounts live,
                      // the way the site puts them under the name. Another profile has nothing to switch.
                      if (mine)
                        IconButton(
                          key: const ValueKey('profile-accounts'),
                          tooltip: tr('Accounts'),
                          icon: const Icon(Icons.switch_account_outlined),
                          onPressed: () => showAccountSwitcher(
                            context,
                            onAddAccount: () =>
                                context.router.push(const SignInRoute()),
                            onSwitched: (_) => goHome(ref, context: context),
                            onSignedOut: (left) {
                              if (left == null)
                                context.router
                                    .replaceAll([const SignInRoute()]);
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                /* the username gets its own line under the name: crammed beside it, a long name and
                   a long handle read as one run of text */
                if ('${p['user_name'] ?? ''}'.isNotEmpty)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 16, top: 2),
                    child: Text(
                      '@${p['user_name']}',
                      key: const ValueKey('profile_username'),
                      style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ),
                if (bio.isNotEmpty)
                  Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                      child: Text(bio)),
                if (_about != null)
                  ProfileDetails(
                    about: _about!,
                    onOpenFriend: (f) => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) =>
                                ProfileScreen(username: f.userName))),
                    onSeeAllFriends: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => FriendsScreen(
                                userId: p['user_id'].toString(),
                                title: (p['user_fullname'] ?? '').toString()))),
                  ),
                _actions(p),
                SizedBox(
                  height: 44,
                  /* every chip is built up front so a tab is never a scroll away */
                  child: SingleChildScrollView(
                    key: const ValueKey('profile-tabs'),
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        /* the site's own tab row, in its order */
                        for (final t in profileTabs)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: ActionChip(
                              key: ValueKey('profile-tab-${t.$1}'),
                              label: Text(tr(t.$2)),
                              /* All is this screen; Friends is its own list; the rest
                             are the site's own read-only views */
                              onPressed: t.$1 == 'all'
                                  ? null
                                  : () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                          builder: (_) => t.$1 == 'friends'
                                              ? FriendsScreen(
                                                  userId:
                                                      '${p['user_id'] ?? ''}',
                                                  title:
                                                      (p['user_fullname'] ?? '')
                                                          .toString())
                                              : ProfileTabScreen(
                                                  username: widget.username,
                                                  view: t.$1))),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                /* highlights, then the composer entry on your own profile, then the posts */
                ProfileHighlights(
                  userId: mine ? 'me' : (p['user_id'] ?? '').toString(),
                  isMe: mine,
                  reloadToken: _highlightsVersion,
                  onOpen: (h) => _openHighlight(h, p, mine),
                  onNewHighlight: mine ? () => _newHighlight() : null,
                ),
                if (mine) _composerRow(p),
                const Divider(height: 24),
                if (posts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Center(child: Text(tr('No posts yet'))),
                  ),
              ]);
            },
          );
        },
      ),
    );
  }

  void _openAboutSheet() {
    final about = _about;
    if (about == null) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(tr('About'),
                      style: Theme.of(ctx).textTheme.titleMedium)),
            ),
            ProfileDetails(about: about),
          ]),
        ),
      ),
    );
  }

  /// Creates a highlight from your own stories, then reloads the row.
  Future<void> _newHighlight() async {
    final created = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => const NewHighlightScreen()));
    if (!mounted || created != true) return;
    setState(() => _highlightsVersion++);
  }

  /// Opens a highlight in the story viewer. The highlight's stories come from the site's own
  /// route, so the viewer shows the same media it would show from the tray.
  Future<void> _openHighlight(
      StoryHighlight h, Map<String, dynamic> p, bool mine) async {
    final full = await StoryHighlightsClient().one(h.id);
    final items = [
      for (final s in full.stories)
        {
          'type': s.isPhoto ? 'photo' : 'video',
          'src': s.source,
          'linkText': s.text,
          'media_id': s.mediaId,
          'story_id': s.storyId,
          'time': s.time,
        }
    ];
    if (!mounted || items.isEmpty) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => StoryViewerScreen(initialGroup: 0, groups: [
        {
          'name': full.title.isNotEmpty ? full.title : h.title,
          'photo': (p['user_picture'] ?? '').toString(),
          'is_me': mine,
          'story_id': 0,
          'items': items,
        }
      ]),
    ));
  }

  /// The composer entry on your own profile: the same screen the feed's composer opens.
  Widget _composerRow(Map<String, dynamic> p) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: InkWell(
          key: const ValueKey('profile-composer'),
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const PostComposerScreen())),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              CircleAvatar(
                radius: 18,
                backgroundImage: (p['user_picture'] ?? '').toString().isEmpty
                    ? null
                    : (widget.imageProvider
                            ?.call(p['user_picture'].toString()) ??
                        CachedNetworkImageProvider(p['user_picture'].toString(),
                            maxWidth: 96)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(tr("What's on your mind?"),
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.outline)),
              ),
              Icon(Icons.photo_camera_outlined,
                  color: Theme.of(context).colorScheme.outline),
            ]),
          ),
        ),
      );

  Widget _retry() => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('Could not load the profile')),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => ref.invalidate(profileProvider(widget.username)),
              child: Text(tr('Retry')),
            ),
          ],
        ),
      );
}
