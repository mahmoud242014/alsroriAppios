import '../../utilities/live_posts.dart';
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
import 'profile_memories.dart';
import 'profile_tab_screen.dart';
import 'story_viewer_screen.dart';
import 'new_highlight_screen.dart';
import '../../utilities/story_highlights.dart';
import '../../widgets/profile_highlights.dart';
import '../../widgets/photo_gallery.dart';
import '../../widgets/account_switcher.dart';
import '../../widgets/profile_details.dart';
import '../../widgets/profile_sections.dart';
import '../../widgets/profile_tab_row.dart';
import '../../widgets/profile_header.dart';
import '../conversation/conversation_screen.dart';
import '../../utilities/profile_about.dart';
import '../../modals/report_modal.dart';
import '../../widgets/family_badge.dart';
import '../../utilities/pay_route.dart';
import '../../widgets/tab_navigator.dart' show MediaPageRoute;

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

/// The friend/follow action call. Replaceable in tests, so the header's pair can be asserted
/// without a network.
Future<Map<String, dynamic>> Function(String action, String userId)
    profileConnect = (action, userId) => sendAPIRequest('feed/connect',
        method: 'POST', body: {'do': action, 'id': userId});

/// Opens the one-to-one chat with this profile. Replaceable in tests.
Future<void> Function(BuildContext context, Map profile) profileOpenChat =
    (context, p) async {
  await context.router.push(ConversationRoute(
      userId: '${p['user_id']}', user: chatUserFromProfile(p)));
};

/// Another user's (or the viewer's own) profile: cover, avatar, bio, friend
/// and follow actions, and their posts. Data comes from feed/profile.

class ProfileScreen extends ConsumerStatefulWidget {
  final String username;

  /// The id, for the rows that carry no username. The site answers `?user_id=` as readily as
  /// `?username=`, so a profile still opens when only the id survived the payload.
  final String userId;

  /// Test seam: a render test draws local bytes here instead of fetching the site's images.
  /// Production passes nothing and the cached network providers are used.
  final ImageProvider Function(String url)? imageProvider;

  const ProfileScreen({super.key, this.username = '', this.userId = '', this.imageProvider});

  /// What the site is asked for: the name if there is one, otherwise the id, otherwise nothing -
  /// and nothing means the screen says so instead of opening an empty profile.
  String get profileKey => username.isNotEmpty
      ? username
      : (userId.isNotEmpty ? 'id:$userId' : '');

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
  /* the shared faces, from their own route: empty until it answers, and empty if it fails */
  List<ProfileFriend> _mutualFaces = const [];
  String? _mutualFor;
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
        if (widget.username.isNotEmpty) 'username': widget.username else 'user_id': widget.userId,
        'offset': '${_postPage + 1}'
      });
      if (r['statusCode'] == 200) {
        final d = Map<String, dynamic>.from(r['body']['data'] ?? {});
        /* a broadcast belongs to the reels, not to a profile */
        final got = withoutLivePosts(List<dynamic>.from(d['posts'] ?? []));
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

  void _loadMutualFaces(Map<String, dynamic> profile) {
    final count = int.tryParse('${profile['mutual_friends_count'] ?? ''}') ?? 0;
    if (count <= 0) return;
    /* one read per profile, so a rebuild cannot turn into a stream of requests at the endpoint */
    final key = '${profile['user_id'] ?? ''}';
    if (_mutualFor == key) return;
    _mutualFor = key;
    final id = int.tryParse('${profile['user_id'] ?? ''}') ?? 0;
    ProfileMutualClient()
        .load(userId: id, username: id > 0 ? '' : widget.username)
        .then((r) {
      if (!mounted || r.faces.isEmpty) return;
      setState(() => _mutualFaces = r.faces);
    });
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
    _loadMutualFaces(profile);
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
      final response = await profileConnect(action, '${profile['user_id']}');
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
              if (mounted) ref.invalidate(profileProvider(widget.profileKey));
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
    if (kWalletTransferEnabled && money.transfers)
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
                  ref.invalidate(profileProvider(widget.profileKey));
              },
        icon: const Icon(Icons.edit_note, size: 18),
        label: Text(tr('Write on wall')),
      ));
    /* Message and follow live in the header above, as the profile's primary pair. They used to be
       added here as well, so an other-user profile showed Follow and Message twice in two rows. */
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
        /* no Add friend button here: it lives in the profile menu, see the app bar */
        break;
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
    /* No name and no id: there is nothing to ask the site for, and opening a profile that can only
       404 is worse than saying so. */
    if (widget.profileKey.isEmpty) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(tr('Could not open this profile'),
                key: const Key('profile_unavailable'), textAlign: TextAlign.center),
          ),
        ),
      );
    }
    final async = ref.watch(profileProvider(widget.profileKey));
    return Scaffold(
      appBar: AppBar(title: Text(widget.username), actions: [
        if (_otherUserProfile != null)
          PopupMenuButton<String>(
            key: const ValueKey('profile-menu'),
            onSelected: (v) {
              if (v == 'block') _confirmBlock(_otherUserProfile!);
              if (v == 'report') _openReport(_otherUserProfile!);
              if (v == 'friend-add') _connect('friend-add', _otherUserProfile!);
            },
            itemBuilder: (_) => [
              /* Adding a friend used to sit in a row of its own below the details, under a
                 divider, in the middle of the page - while the header already carried Follow and
                 Message. It is a menu entry now, next to Report and Block, and the page has no
                 stray button. */
              if (_friendship == null || _friendship == 'none')
                PopupMenuItem(
                    key: const ValueKey('profile-add-friend'),
                    value: 'friend-add',
                    child: Text(tr('Add friend'))),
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
          /* a broadcast belongs to the reels, not to a profile */
          final first = withoutLivePosts((data['posts'] as List?) ?? const []);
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
          /* the site stores the bio HTML-escaped: it read `I&#039;m Mahmoud Ali` on the phone
             instead of an apostrophe, so it is decoded before it is drawn */
          final bio = decodeHtmlEntities((p['user_biography'] ?? '').toString());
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
                ProfileHeader(
                  cover: cover,
                  avatar: pic,
                  name: (p['user_fullname'] ?? '').toString(),
                  handle: (p['user_name'] ?? '').toString(),
                  /* the tick is the tick, and the family mark is its own: folding the family
                     flag into verified is how a family member ended up wearing the blue tick */
                  verified: isTrue(p['user_verified']),
                  family: familyFlagOf(p),
                  bio: bio,
                  /* every count comes from the site's own counts object: the posts chip used to
                     read the number of posts this screen had loaded, which is the same number only
                     while the whole history fits in one page */
                  friends: _about?.counts.friends ?? 0,
                  followers: _about?.counts.followers ?? 0,
                  following: _about?.counts.following ?? 0,
                  posts: _about?.counts.posts ?? posts.length,
                  mine: mine,
                  imageProvider: widget.imageProvider,
                  onCoverTap: cover.isEmpty
                      ? null
                      : () =>
                          _openPhoto(profileImageFull(p, 'user_cover', cover)),
                  onAvatarTap: pic.isEmpty
                      ? null
                      : () =>
                          _openPhoto(profileImageFull(p, 'user_picture', pic)),
                  onChevron: _openAboutSheet,
                  /* The owner's pair is Edit profile and Create: the app has no dashboard screen
                     yet, and a Dashboard button that opens nothing would be worse than the honest
                     label. It becomes Dashboard when that screen exists. */
                  primaryLabel: _following == 'following'
                      ? tr('Following')
                      : tr('Follow'),
                  onPrimary: mine
                      ? (p['editable'] is Map
                          ? () async {
                              await Navigator.of(context).push(
                                  MaterialPageRoute(
                                      builder: (_) => EditProfileScreen(
                                          editable: Map<String, dynamic>.from(
                                              p['editable'] as Map))));
                              if (mounted)
                                ref.invalidate(
                                    profileProvider(widget.username));
                            }
                          : null)
                      : () => _connect(
                          _following == 'following' ? 'unfollow' : 'follow', p),
                  onSecondary: mine
                      ? () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => const PostComposerScreen()))
                      /* the same opener the removed duplicate button used, so the message action
                         is one action, not two that look alike */
                      : () => profileOpenChat(context, p),
                  /* the note the site will carry as user_note: a plain short string, and an empty
                     one draws no pill, so the field can land on the site without an app release */
                  note: '${p['user_note'] ?? ''}'.trim(),
                  details: [
                    /* work and address are the same two values the details sections print from the
                       about payload, so they draw in the header only until that payload lands:
                       after that the card would say each of them twice */
                    if (_about == null) ...[
                      if ('${p['user_work'] ?? ''}'.trim().isNotEmpty)
                        ProfileHeaderDetail(
                            Icons.work_outline, '${p['user_work']}'.trim()),
                      if ('${p['user_address'] ?? ''}'.trim().isNotEmpty)
                        ProfileHeaderDetail(
                            Icons.place_outlined, '${p['user_address']}'.trim()),
                    ],
                    /* no bare @handle here: it printed as mahmoud_3li@ under the bio, the @
                       thrown to the wrong end by the Arabic direction, and the same handle
                       already prints properly in معلومات التواصل */
                  ],
                ),
                /* the tabs come right after the identity block, before the sections: he reads
                   the profile as name, chips, bio, actions, tabs, and everything else under them */
                const SizedBox(height: 10),
                ProfileTabRow(
                  active: 'all',
                  onSelect: (view) => _selectProfileTab(p, view),
                  /* the site's row holds every view, so the More button only exists when
                     something is actually left behind it */
                  onMore: profileTabMore.isEmpty ? null : () => _moreTabs(p),
                ),
                if (_about != null) ...[
                  /* the friends the two of you share, under the details line, and only when the
                     site says there are some */
                  if (!mine)
                    ProfileMutualFriendsRow(
                      /* the site sends the count on the profile itself; there is no route that
                         returns the shared friends, so the row prints the number and draws no
                         faces rather than three empty circles */
                      count:
                          int.tryParse('${p['mutual_friends_count'] ?? ''}') ??
                              _about!.counts.mutualFriends,
                      avatars: [for (final f in _mutualFaces) f.picture],
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => FriendsScreen(
                              userId: p['user_id'].toString(),
                              title: (p['user_fullname'] ?? '').toString()))),
                    ),
                  /* the labelled sections, built only from fields the site marked visible */
                  ...profileDetailSections(
                    about: _about!,
                    mine: mine,
                    onSeeMore: _openAboutSheet,
                    onEditPersonal: mine ? () => _editProfile(p) : null,
                  ),
                ],
                _actions(p),
                _ProfileHeading(tr('Highlights')),
                /* highlights, then the composer entry on your own profile, then the posts */
                ProfileHighlights(
                  userId: mine ? 'me' : (p['user_id'] ?? '').toString(),
                  isMe: mine,
                  reloadToken: _highlightsVersion,
                  onOpen: (h) => _openHighlight(h, p, mine),
                  onNewHighlight: mine ? () => _newHighlight() : null,
                ),
                if (mine) _composerRow(p),
                _ProfileHeading(tr('All posts')),
                const Divider(height: 24),
                if (posts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Center(child: Text(tr('No posts yet'))),
                  ),
                ProfileFooter(
                  mine: mine,
                  onEdit: mine ? () => _editProfile(p) : null,
                ),
              ]);
            },
          );
        },
      ),
    );
  }

  /// The row's tabs. Memories opens the member's archive on `profile/memories`, the route the site
  /// added for it; `all` is the page itself.
  void _selectProfileTab(Map<String, dynamic> p, String view) {
    if (view == 'all') return;
    if (view == 'memories') {
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ProfileMemoriesScreen(
                userId: '${p['user_id'] ?? ''}',
                username: '${p['user_name'] ?? widget.username}',
              )));
      return;
    }
    if (view == 'friends') {
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => FriendsScreen(
              userId: '${p['user_id'] ?? ''}',
              title: (p['user_fullname'] ?? '').toString())));
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) =>
            ProfileTabScreen(username: widget.username, view: view, userId: '${p['user_id'] ?? ''}')));
  }

  /// The site's other views, which the row no longer shows: they are screens that work today, so
  /// they stay one tap away instead of being dropped to match the reference.
  void _moreTabs(Map<String, dynamic> p) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final t in profileTabMore)
            ListTile(
              key: ValueKey('profile-tab-more-${t.view}'),
              title: Text(tr(t.labelKey)),
              onTap: () {
                Navigator.of(ctx).pop();
                _selectProfileTab(p, t.view);
              },
            ),
        ]),
      ),
    );
  }

  /// The owner's way into the editor, from the header's button, the personal-details pencil and
  /// the footer: one path, so the three cannot disagree about where editing lives.
  Future<void> _editProfile(Map<String, dynamic> p) async {
    if (p['editable'] is! Map) return;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => EditProfileScreen(
            editable: Map<String, dynamic>.from(p['editable'] as Map))));
    if (mounted) ref.invalidate(profileProvider(widget.profileKey));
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
    await Navigator.of(context).push(MediaPageRoute(builder: (_) => StoryViewerScreen(initialGroup: 0, groups: [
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
              onPressed: () => ref.invalidate(profileProvider(widget.profileKey)),
              child: Text(tr('Retry')),
            ),
          ],
        ),
      );
}

/// A section heading on the profile: one size, one weight, one tone, so the headings cannot drift
/// apart from each other.
class _ProfileHeading extends StatelessWidget {
  final String title;
  const _ProfileHeading(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          title,
          key: ValueKey('profile-heading-$title'),
          style: Theme.of(context)
              .textTheme
              .titleSmall
              ?.copyWith(fontSize: 15.5, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
