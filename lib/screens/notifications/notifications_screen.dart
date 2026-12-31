import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import '../../utilities/converting_posts.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Import App Files
import '../../providers/feed_provider.dart';
import '../../routes/router.gr.dart';
import '../../utilities/functions.dart';
import '../../utilities/relative_time.dart';
import '../../utilities/story_from_notification.dart';
import '../../utilities/notification_target.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/family_badge.dart';
import '../../widgets/like_sphere.dart';
import '../../widgets/tab_navigator.dart';
import '../feed/account_overview_screens.dart';
import '../feed/wallet_summary_screen.dart';
import '../feed/merits_screen.dart';
import '../feed/ad_campaign_detail_screen.dart';
import '../feed/live_room_screen.dart';
import '../feed/market_orders_screens.dart';
import 'unsupported_notification_screen.dart';
import '../feed/affiliates_screen.dart';
import '../feed/explore_screen.dart';
import '../feed/forums_screen.dart';
import '../feed/points_screen.dart';
import '../feed/post_detail_screen.dart';
import '../feed/profile_screen.dart';
import '../feed/space_screen.dart';
import '../feed/support_screens.dart';
import '../settings/verification_screen.dart';
import '../../widgets/photo_gallery.dart';
import '../../utilities/push/pending_notification.dart';
import '../../widgets/gallery_post_footer.dart'
    show ResolvedGalleryFooter;
import '../ads/ads_campaigns_screen.dart';

/// Visual kind of a notification, taken from the site's own action names.
class NotifStyle {
  final IconData icon;
  final Color color;

  /// True when the mark for this notification is the like sphere rather than a flat icon. The sphere
  /// is the like's own artwork, so it draws itself instead of sitting inside a coloured circle.
  final bool likeMark;
  const NotifStyle(this.icon, this.color, {this.likeMark = false});
}

NotifStyle notificationStyle(Map n) {
  final a = (n['action'] ?? '').toString();
  if (a == 'react_story' || n['node_type'] == 'story')
    return const NotifStyle(Icons.auto_stories, Color(0xFF8E5CF7));
  if (a.startsWith('react_')) {
    switch (a.substring(6)) {
      case 'love':
        return const NotifStyle(Icons.favorite, Color(0xFFF33E58));
      case 'haha':
        return const NotifStyle(
            Icons.sentiment_very_satisfied, Color(0xFFF7B125));
      case 'wow':
        return const NotifStyle(Icons.sentiment_neutral, Color(0xFFF7B125));
      case 'sad':
        return const NotifStyle(
            Icons.sentiment_dissatisfied, Color(0xFFF7B125));
      case 'angry':
        return const NotifStyle(Icons.mood_bad, Color(0xFFE9710F));
      case 'care':
      case 'yay':
        return const NotifStyle(Icons.volunteer_activism, Color(0xFFF7B125));
      default:
        return const NotifStyle(Icons.thumb_up, Color(0xFF2078F4),
            likeMark: true);
    }
  }
  switch (a) {
    case 'react_story':
      return const NotifStyle(Icons.auto_stories, Color(0xFF8E5CF7));
    case 'comment':
    case 'reply':
      return const NotifStyle(Icons.chat_bubble, Color(0xFF45BD62));
    case 'share':
      return const NotifStyle(Icons.share, Color(0xFF2078F4));
    case 'mention':
      return const NotifStyle(Icons.alternate_email, Color(0xFF2078F4));
    case 'chat_message':
    case 'chat_message_paid':
    case 'story_reply':
      return const NotifStyle(Icons.mail, Color(0xFF8E5CF7));
    case 'friend_add':
    case 'friend_accept':
      return const NotifStyle(Icons.person_add, Color(0xFF2078F4));
    case 'follow':
    case 'subscribe_user':
    case 'subscribe_profile':
      return const NotifStyle(Icons.rss_feed, Color(0xFFE9710F));
    case 'poke':
      return const NotifStyle(Icons.waving_hand, Color(0xFFF7B125));
    case 'gift':
      return const NotifStyle(Icons.card_giftcard, Color(0xFFF33E58));
    /* the actions the site actually sends beyond the reactions and comments: money, ads,
       moderation, support, system messages. Each one gets its own badge, so a list is readable
       at a glance instead of a column of identical bells. */
    case 'post_comment':
    case 'photo_comment':
      return const NotifStyle(Icons.chat_bubble, Color(0xFF45BD62));
    case 'post_reply':
    case 'photo_reply':
      return const NotifStyle(Icons.reply, Color(0xFF45BD62));
    case 'video_converted':
    case 'video_converting':
      return const NotifStyle(Icons.videocam, Color(0xFF8E5CF7));
    case 'wallet_pin_reset_approved':
    case 'wallet_pin_reset_declined':
      return const NotifStyle(Icons.key, Color(0xFFF7B125));
    case 'wallet_withdrawal_approved':
    case 'wallet_withdrawal_declined':
      return const NotifStyle(Icons.account_balance_wallet, Color(0xFF45BD62));
    case 'points_withdrawal_approved':
    case 'points_withdrawal_declined':
      return const NotifStyle(Icons.stars, Color(0xFFF7B125));
    case 'money_sent':
    case 'money_received':
      return const NotifStyle(Icons.payments, Color(0xFF45BD62));
    case 'tip_sent':
    case 'tip_received':
      return const NotifStyle(Icons.paid, Color(0xFF45BD62));
    case 'ads_campaign_approved':
    case 'ads_campaign_declined':
    case 'ads_campaign_pending':
      return const NotifStyle(Icons.campaign, Color(0xFF2078F4));
    case 'verification_request_approved':
    case 'verification_request_declined':
      return const NotifStyle(Icons.verified, Color(0xFF2078F4));
    case 'market_order':
    case 'market_order_status':
      return const NotifStyle(Icons.shopping_bag, Color(0xFFF7B125));
    case 'forum_reply':
    case 'forum_thread_reply':
      return const NotifStyle(Icons.forum, Color(0xFF45BD62));
    case 'merit_sent':
    case 'merits_reminder':
      return const NotifStyle(Icons.military_tech, Color(0xFFF7B125));
    case 'support_ticket_updated':
    case 'support_ticket_replied':
      return const NotifStyle(Icons.support_agent, Color(0xFF8E5CF7));
    case 'profile_visit':
      return const NotifStyle(Icons.visibility, Color(0xFF2078F4));
    case 'pending_user':
      return const NotifStyle(Icons.hourglass_top, Color(0xFFE9710F));
    case 'group_join':
    case 'group_join_request':
      return const NotifStyle(Icons.group_add, Color(0xFF2078F4));
    case 'page_invitation':
    case 'page_like':
      return const NotifStyle(Icons.flag, Color(0xFFE9710F));
    case 'event_invitation':
    case 'event_going':
      return const NotifStyle(Icons.event, Color(0xFFF33E58));
    default:
      if (a.startsWith('group_'))
        return const NotifStyle(Icons.groups, Color(0xFF2078F4));
      if (a.startsWith('page_'))
        return const NotifStyle(Icons.flag, Color(0xFFE9710F));
      if (a.startsWith('event_'))
        return const NotifStyle(Icons.event, Color(0xFFF33E58));
      /* an action the app does not know keeps the bell: never a blank badge */
      return const NotifStyle(Icons.notifications, Color(0xFF6A7380));
  }
}

/// Actions the site sends as itself rather than from a person. Their rows carry no picture, so
/// the list drew a bare circle where the avatar goes; the Alsrori mark belongs there instead,
/// with the same type badge beside it.
const systemNotifActions = <String>{
  'wallet_pin_reset_approved',
  'wallet_pin_reset_declined',
  'wallet_withdrawal_approved',
  'wallet_withdrawal_declined',
  'points_withdrawal_approved',
  'points_withdrawal_declined',
  'ads_campaign_approved',
  'ads_campaign_declined',
  'ads_campaign_pending',
  'verification_request_approved',
  'verification_request_declined',
  'market_order',
  'market_order_status',
  'support_ticket_updated',
  'support_ticket_replied',
  'video_converted',
  'video_converting',
};

/// The site's own sender names, for a system row whose action the app does not list yet.
const _systemNames = <String>{
  'system message',
  'system',
  'رسالة النظام',
  'النظام',
};

/// True when a notification came from the site itself.
///
/// The action decides first, and it decides even when the row carries a picture field: the site
/// sends its own rows with a `user_picture` that can be a relative path, which no image loader can
/// fetch, and that left a bare circle on his phone while the widget fixture (empty picture) drew
/// the mark. The sender name only decides when there is no picture at all, so a person who happens
/// to be called like the site keeps their own avatar.
bool isSystemNotification(Map n) {
  /* the site's own flag decides first: the live PIN reset row carries system_notification true,
     action wallet_pin_reset_approved and a user_picture that is an SVG, which no Flutter image
     loader can decode, so a picture field can never be read as "this came from a person" */
  final flag = n['system_notification'];
  if (flag == true || '${flag ?? ''}'.trim().toLowerCase() == 'true' || '${flag ?? ''}'.trim() == '1') {
    return true;
  }
  final a = (n['action'] ?? '').toString().trim();
  if (systemNotifActions.contains(a)) return true;
  /* rows that predate the flag, or that the app has not learned yet */
  if (decodableAvatarUrl((n['user_picture'] ?? n['page_picture'] ?? '').toString())) return false;
  return _systemNames.contains((n['name'] ?? '').toString().trim().toLowerCase());
}

/// True when the app's image loader can actually draw this avatar.
///
/// The site sends SVG avatars for its own rows (…/images/svg/dashboard.svg), and Flutter cannot
/// decode SVG: the row fell back to a bare circle. An address the loader cannot draw counts as no
/// picture at all.
bool decodableAvatarUrl(String url) {
  final u = url.trim().toLowerCase().split('?').first.split('#').first;
  if (u.isEmpty) return false;
  if (u.endsWith('.svg')) return false;
  return true;
}

/// The circle a system row wears: the same wordmark the waiting card uses, on the card's own
/// dark ground, so it reads as the site speaking and not as a person.
const Color kSystemAvatarGround = Color(0xFF111A2E);

/// The filter row above the list, in the site's own order.
const notifFilters = <String>[
  'all',
  'messages',
  'reactions',
  'comments',
  'mentions',
  'unread'
];

String notifFilterLabel(String f) => switch (f) {
      'messages' => 'Messages',
      'reactions' => 'Reactions',
      'comments' => 'Comments',
      'mentions' => 'Mentions',
      'unread' => 'Unread',
      _ => 'All',
    };

bool _notifAction(Map n, Set<String> names) =>
    names.contains((n['action'] ?? '').toString());

/// The rows a filter keeps. A filter keeps only the kinds it names, so unknown
/// actions show under All and nowhere else. Unread uses the same rule as the
/// list's own New/Earlier split (seen != '1').
List<dynamic> filterNotifications(List<dynamic> items, String filter) {
  if (filter == 'all') return items;
  bool keep(Map n) => switch (filter) {
        'messages' => _notifAction(n, const {
            'chat_message',
            'paid_message',
            'chat_message_paid',
            'story_reply'
          }),
        'reactions' => (n['action'] ?? '').toString().startsWith('react_') ||
            n['reaction'] != null,
        'comments' => _notifAction(
            n, const {'comment', 'reply', 'comment_post', 'reply_post'}),
        'mentions' => _notifAction(n, const {'mention', 'post', 'wall'}),
        'unread' => n['seen']?.toString() != '1',
        _ => true,
      };
  return [
    for (final e in items)
      if (e is Map && keep(e)) e
  ];
}

/// Horizontal filter chips; [onChanged] gets the picked filter key.
class NotifFilterBar extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const NotifFilterBar(
      {super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == ui.TextDirection.rtl;
    return SizedBox(
      height: 48,
      /* the strip runs past the edge of the screen, so its tail fades instead of a chip being cut
         in half: the fade is the sign that it scrolls. The chips keep their own breathing room at
         the reading edge, so the first one is never flush against the screen. */
      child: ShaderMask(
        shaderCallback: (rect) => LinearGradient(
          begin: rtl ? Alignment.centerRight : Alignment.centerLeft,
          end: rtl ? Alignment.centerLeft : Alignment.centerRight,
          colors: const [Colors.white, Colors.white, Colors.transparent],
          stops: const [0, 0.82, 0.97],
        ).createShader(rect),
        blendMode: BlendMode.dstIn,
        child: SingleChildScrollView(
        key: const ValueKey('notif-filters'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(
          children: [
            for (final f in notifFilters)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  key: ValueKey('notif-filter-$f'),
                  label: Text(tr(notifFilterLabel(f))),
                  selected: value == f,
                  onSelected: (_) => onChanged(f),
                ),
              ),
          ],
        ),
        ),
      ),
    );
  }
}

typedef NotifImageBuilder = Widget Function(String url, double size);

/// The list itself: unread rows are tinted, each row has its type badge, the
/// actor in bold and a quiet time. [onOpen] decides what a tap does.
class NotificationsList extends StatelessWidget {
  final List<dynamic> items;
  final void Function(Map n) onOpen;
  final NotifImageBuilder? imageBuilder;
  final Widget? footer;
  const NotificationsList(
      {super.key,
      required this.items,
      required this.onOpen,
      this.imageBuilder,
      this.footer});

  @override
  Widget build(BuildContext context) {
    final fresh =
        items.where((e) => e is Map && e['seen']?.toString() != '1').toList();
    final older =
        items.where((e) => e is Map && e['seen']?.toString() == '1').toList();
    /* a flat model, built lazily by the builder so long histories do not materialize every row */
    final model = <Object?>[
      if (fresh.isNotEmpty) 'New',
      ...fresh.map((e) => (e as Map, true)),
      if (older.isNotEmpty) 'Earlier',
      ...older.map((e) => (e as Map, false)),
      if (footer != null) null,
    ];
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 110),
      itemCount: model.length,
      itemBuilder: (context, i) {
        final it = model[i];
        if (it is String) {
          return Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 6),
            child: Text(tr(it),
                style:
                    const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          );
        }
        if (it == null) return footer!;
        final (n, unread) = it as (Map, bool);
        return _NotificationRow(
            key: ValueKey('notification-${n['id'] ?? n['notification_id'] ?? n['name'] ?? ''}'),
            n: n,
            unread: unread,
            onOpen: onOpen,
            imageBuilder: imageBuilder);
      },
    );
  }
}

class _NotificationRow extends StatelessWidget {
  final Map n;
  final bool unread;
  final void Function(Map n) onOpen;
  final NotifImageBuilder? imageBuilder;
  const _NotificationRow(
      {super.key,
      required this.n,
      required this.unread,
      required this.onOpen,
      this.imageBuilder});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = notificationStyle(n);
    final name = (n['name'] ?? n['user_fullname'] ?? '').toString();
    var message = (n['message'] ?? '').toString();
    if (message.isEmpty) {
      message = (n['full_message'] ?? '').toString();
    }
    /* The site writes the actor's name into the message ("sara reacted to your post") and the row
       already shows the name above it, so the name appeared twice on every row. A leading name is
       dropped; a name that only appears mid-sentence is left alone. */
    if (name.isNotEmpty && message.startsWith(name)) {
      message = message.substring(name.length).trim();
    }
    DateTime? time;
    try {
      time = convertedTime(n['time'].toString()); /* the site stores UTC */
    } catch (_) {}
    final rawPic = (n['user_picture'] ?? n['page_picture'] ?? '').toString();
    final pic = decodableAvatarUrl(rawPic) ? rawPic : '';
    final primary = theme.colorScheme.primary;
    final base = theme.textTheme.bodyMedium?.color;
    final system = isSystemNotification(n);
    final avatar = system
        ? CircleAvatar(
            key: const Key('system_notif_avatar'),
            radius: 28,
            backgroundColor: kSystemAvatarGround,
            child: const Padding(
              padding: EdgeInsets.all(9),
              child: const BrandLogo(),
            ),
          )
        : imageBuilder != null
            ? imageBuilder!(pic, 56)
            : CircleAvatar(
                radius: 28,
                child: pic.isEmpty ? const Icon(Icons.person_outline) : null,
                backgroundImage: pic.isEmpty
                    ? null
                    : CachedNetworkImageProvider(pic, maxWidth: 192));
    return Material(
      color: unread ? primary.withValues(alpha: 0.10) : Colors.transparent,
      child: Directionality(
        textDirection: WidgetsLocalizations.of(context).textDirection,
        child: InkWell(
          onTap: () => onOpen(n),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 14, 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              SizedBox(
                key: const ValueKey('notification_avatar'),
                width: 60,
                height: 60,
                child: Stack(clipBehavior: Clip.none, children: [
                  Positioned.fill(
                      child: Center(
                          child: SizedBox(
                              width: 56,
                              height: 56,
                              child: ClipOval(child: avatar)))),
                  PositionedDirectional(
                    end: -2,
                    bottom: -2,
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: style.likeMark ? Colors.transparent : style.color,
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: theme.scaffoldBackgroundColor, width: 2),
                      ),
                      child: style.likeMark
                          ? const Center(child: LikeSphere(size: 20))
                          : Icon(style.icon, size: 14, color: Colors.white),
                    ),
                  ),
                ]),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      /* The unread mark sits on the name's own line. At the far edge of the row it
                         read as a stray blue dot, the same way a detached check did on the account
                         list. */
                      Row(children: [
                        if (unread)
                          Container(
                            key: const ValueKey('unread-dot'),
                            width: 8,
                            height: 8,
                            margin: const EdgeInsetsDirectional.only(end: 6),
                            decoration: BoxDecoration(
                                color: primary, shape: BoxShape.circle),
                          ),
                        if (name.isNotEmpty)
                          Flexible(
                              child: Text.rich(
                        key: const ValueKey('notification_name'),
                        TextSpan(children: [
                          TextSpan(
                              text: name,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800)),
                          if (!system &&
                              (isTrue(n['user_verified']) ||
                                  familyFlagOf(n)))
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Padding(
                                padding: const EdgeInsetsDirectional.only(start: 4),
                                child: VerifiedMarks(
                                    verified: isTrue(n['user_verified']),
                                    family: familyFlagOf(n),
                                    size: 14),
                              ),
                            ),
                        ]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, height: 1.35, color: base),
                      )),
                      ]),
                      if (message.isNotEmpty) Text(message,
                        key: const ValueKey('notification_message'),
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, height: 1.35, color: base),
                      ),
                      if (time != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            relativeTime(context, time),
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight:
                                    unread ? FontWeight.w700 : FontWeight.w400,
                                color: unread ? primary : theme.hintColor),
                          ),
                        ),
                    ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Test hook: replaces the network for notification lookups (stories, name -> id).
@visibleForTesting
Future<Map<String, dynamic>> Function(
    String endpoint, Map<String, dynamic>? query)? debugNotificationsApi;

Future<Map<String, dynamic>> _api(String endpoint,
        [Map<String, dynamic>? query]) =>
    debugNotificationsApi != null
        ? debugNotificationsApi!(endpoint, query)
        : sendAPIRequest(endpoint, queryParameters: query);

/// Test hook for the irreversible bulk delete.
@visibleForTesting
Future<Map<String, dynamic>> Function()? debugDeleteAllNotifications;

/// Deletes every notification for the signed-in account. The site answers
/// {"data":{"deleted":true}} on success and a non-200 on anything else.
Future<Map<String, dynamic>> deleteAllNotifications() =>
    debugDeleteAllNotifications != null
        ? debugDeleteAllNotifications!()
        : sendAPIRequest('feed/notifications/delete_all',
            method: 'POST', body: const {});

/// Navigator of the Notifications tab: targets open inside it, so the floating
/// bar stays and back returns to the notification list.
final GlobalKey<NavigatorState> notificationsNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'notificationsNavigator');

void _push(BuildContext context, WidgetBuilder page) {
  final nav = notificationsNavigatorKey.currentState ?? Navigator.of(context);
  nav.push(MaterialPageRoute(builder: page));
}

/// Opens what a notification points at. Posts, profiles and events open on the
/// home tab (so the floating bar stays); chats and stories use their own routes.
Future<void> openNotification(
    BuildContext context, WidgetRef ref, Map n) async {
  final t = resolveNotificationTarget(n);
  /* the site says this post finished converting: it is no longer one this device is waiting on */
  if ((n['action'] ?? '').toString() == 'video_converted') {
    await ConvertingPosts.remove(t.id);
  }
  final messenger = ScaffoldMessenger.of(context);
  void say(String m) => messenger.showSnackBar(SnackBar(content: Text(tr(m))));
  switch (t.kind) {
    case NotifTarget.none:
      say("This notification can't be opened in the app yet");
      return;
    case NotifTarget.conversation:
      context.router.push(ConversationRoute(conversationId: t.id));
      return;
    case NotifTarget.story:
      final r = await _api('feed/stories');
      if (!context.mounted) return;
      final data = r['statusCode'] == 200
          ? (r['body']['data'] as List? ?? const [])
          : const [];
      for (var i = 0; i < data.length; i++) {
        final g = data[i];
        final items = (g['items'] as List?) ?? const [];
        final has = g['story_id']?.toString() == t.id ||
            items.any((s) => s is Map && s['id']?.toString() == t.id);
        if (has) {
          context.router.push(StoryViewerRoute(initialGroup: i, groups: data));
          return;
        }
      }
      /* A reaction to a highlight is not in the tray, but the highlight still holds the story. */
      final inHighlight = await highlightForStory(
          storyId: storyNotificationStoryId(n),
          mediaId: storyNotificationMediaId(n),
          ownerId: storyNotificationOwner(n));
      if (!context.mounted) return;
      if (inHighlight != null) {
        context.router
            .push(StoryViewerRoute(initialGroup: 0, groups: [inHighlight.group]));
        return;
      }
      say('This story is no longer available');
      return;
    case NotifTarget.post:
      _push(
          context,
          (_) => PostDetailScreen(
              postId: t.id,
              openComments: t.openComments,
              focusCommentId: t.commentId.isEmpty ? null : t.commentId));
      return;
    case NotifTarget.profile:
      _push(context, (_) => ProfileScreen(username: t.id));
      return;
    case NotifTarget.space:
      _push(context, (_) => SpaceScreen(type: t.spaceType, id: t.id));
      return;
    case NotifTarget.photo:
      // resolve the photo to its owning post (or bare image) through the site,
      // then open the post, scrolling to the comment when the payload named one
      final q = {'id': t.id};
      if (t.commentId.isNotEmpty) q['comment_id'] = t.commentId;
      Map<String, dynamic> r;
      try {
        r = await _api('feed/photo/resolve', q);
      } catch (_) {
        r = {'statusCode': 0};
      }
      if (!context.mounted) return;
      final code = r['statusCode'];
      final d = code == 200 && r['body']?['data'] is Map
          ? r['body']!['data'] as Map
          : const <String, dynamic>{};
      final pid = (d['post_id'] ?? '').toString();
      final cid = (d['comment_id'] ?? '').toString();
      final img = (d['image'] ?? '').toString();
      /* the resolve payload lists the whole post's photos in order, so the
         viewer opens on the photo the notification named and can swipe the rest */
      final urls = [
        for (final ph in (d['photos'] as List? ?? const []))
          if (ph is Map && '${ph['source'] ?? ''}'.isNotEmpty) '${ph['source']}'
      ];
      if (urls.isEmpty && img.isNotEmpty) urls.add(img);
      /* a comment notification keeps its post and comment focus; every other
         photo notification opens the viewer itself */
      final at = () {
        final raw = int.tryParse('${d['index'] ?? ''}');
        return raw != null && raw >= 0 && raw < urls.length ? raw : 0;
      }();
      final toPost = cid.isNotEmpty && RegExp(r'^\d+$').hasMatch(pid);
      if (urls.isNotEmpty && !toPost) {
        /* the notification names the post, so the viewer carries the same post
           bar the feed's viewer does: comments and the reaction list, there */
        final WidgetBuilder? footer = RegExp(r'^\d+$').hasMatch(pid)
            ? (_) => ResolvedGalleryFooter(postId: pid)
            : null;
        _push(
            context,
            (_) => PhotoGalleryScreen(
                urls: urls, initialIndex: at, footerBuilder: footer));
      } else if (RegExp(r'^\d+$').hasMatch(pid)) {
        _push(
            context,
            (_) => PostDetailScreen(
                postId: pid,
                openComments: t.openComments || cid.isNotEmpty,
                focusCommentId: cid.isEmpty ? null : cid));
      } else if (code == 404 || code == 400) {
        say('This photo is not available');
      } else {
        say('Could not open this notification');
      }
      return;
    case NotifTarget.forumThread:
      _push(context, (_) => ThreadScreen(threadId: t.id));
      return;
    /* Explore carries no wallet or merits tab: the site answers 400 for those filters and both
       have their own screens. A notification that opened Explore landed on its first tab, which
       is a different page from the one the notice is about. */
    case NotifTarget.wallet:
      _push(context, (_) => const WalletSummaryScreen());
      return;
    case NotifTarget.merits:
      /* merits have a tab, not a screen of their own: it gets the app bar it needs to stand alone */
      _push(
          context,
          (_) => Scaffold(
                appBar: AppBar(title: Text(tr('Merits'))),
                body: const MeritsTab(),
              ));
      return;
    case NotifTarget.points:
      _push(context, (_) => const PointsScreen());
      return;
    case NotifTarget.affiliates:
      _push(context, (_) => const AffiliatesScreen());
      return;
    case NotifTarget.liveStream:
      _push(context, (_) => LiveRoomScreen(postId: t.id));
      return;
    case NotifTarget.marketOrder:
      _push(context, (_) => OrderDetailScreen(orderId: t.id));
      return;
    case NotifTarget.marketOrders:
      _push(context, (_) => t.id == 'sales' ? const MySalesScreen() : const MyOrdersScreen());
      return;
    case NotifTarget.unsupported:
      _push(context, (_) => UnsupportedNotificationScreen(action: t.id));
      return;
    case NotifTarget.adsCampaign:
      _push(context, (_) => AdCampaignScreen(campaignId: t.id));
      return;
    case NotifTarget.adsCampaigns:
      _push(context, (_) => const AdsCampaignsScreen());
      return;
    case NotifTarget.verification:
      _push(context, (_) => const VerificationScreen());
      return;
    case NotifTarget.support:
      _push(context, (_) => const SupportScreen());
      return;
    case NotifTarget.ticket:
      final ticketId = int.tryParse(t.id) ?? 0;
      if (ticketId <= 0) {
        say("This notification can't be opened in the app yet");
        return;
      }
      _push(context, (_) => TicketScreen(ticketId: ticketId));
      return;
    case NotifTarget.spaceByName:
      Map<String, dynamic> r;
      try {
        r = await _api(
            'feed/space/resolve', {'type': t.spaceType, 'name': t.id});
      } catch (_) {
        r = {'statusCode': 0};
      }
      if (!context.mounted) return;
      final code = r['statusCode'];
      final id =
          code == 200 ? (r['body']?['data']?['id'] ?? '').toString() : '';
      if (id.isNotEmpty) {
        _push(context, (_) => SpaceScreen(type: t.spaceType, id: id));
      } else if (code == 404) {
        say(t.spaceType == 'page'
            ? 'This page is not available'
            : 'This group is not available');
      } else {
        say('Could not open this notification');
      }
      return;
  }
}

@RoutePage()
class NotificationsScreen extends ConsumerWidget {
  static const routeName = 'notifications';

  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return TabNavigator(
      navigatorKey: notificationsNavigatorKey,
      trackSection: false,
      root: (_) => const NotificationsRoot(),
    );
  }
}

class NotificationsRoot extends ConsumerStatefulWidget {
  const NotificationsRoot();
  @override
  ConsumerState<NotificationsRoot> createState() => NotificationsRootState();
}

class NotificationsRootState extends ConsumerState<NotificationsRoot> {
  final List<dynamic> _more = [];

  /// A tap on a push parks its payload here; the list opens it as soon as it is
  /// on screen, with exactly the routing a tapped row uses.
  void _onPendingPush() {
    final pending = pendingPushNotification.value;
    if (pending == null || !mounted) return;
    pendingPushNotification.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await openNotification(context, ref, pending);
    });
  }

  @override
  void initState() {
    super.initState();
    pendingPushNotification.addListener(_onPendingPush);
    _onPendingPush();
  }

  @override
  void dispose() {
    pendingPushNotification.removeListener(_onPendingPush);
    super.dispose();
  }
  int _page = 1;
  String _filter = 'all';
  bool _deleting = false;
  bool _loading = false, _failed = false;
  bool? _hasMore; /* null = follow the first page's has_more */

  Future<void> _loadMore() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    var failed = false;
    bool? more;
    try {
      final r = await notificationsPageFetcher(_page);
      final b = r['body'];
      if (r['statusCode'] == 200 && b is Map) {
        final got = List<dynamic>.from(b['data'] ?? []);
        final known = {
          for (final e in _more)
            if (e is Map && e['id'] != null) '${e['id']}'
        };
        for (final e in got) {
          if (e is Map && e['id'] != null && known.contains('${e['id']}'))
            continue;
          _more.add(e);
        }
        _page++;
        more = b['has_more'] != null
            ? (b['has_more'] == true || b['has_more'] == 1)
            : got.isNotEmpty;
      } else {
        failed = true;
      }
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = failed;
      if (!failed) _hasMore = more;
    });
  }

  /// Delete All is irreversible, so it asks first and only clears the list
  /// after the site says the delete happened.
  Future<void> _deleteAllFlow() async {
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Delete all notifications?')),
        content: Text(tr('This cannot be undone.')),
        actions: [
          TextButton(
              key: const ValueKey('notif-delete-cancel'),
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('Cancel'))),
          TextButton(
              key: const ValueKey('notif-delete-confirm'),
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('Delete'))),
        ],
      ),
    );
    if (go != true || !mounted) return;
    setState(() => _deleting = true);
    Map<String, dynamic> r;
    try {
      r = await deleteAllNotifications();
    } catch (_) {
      r = {'statusCode': 0};
    }
    if (!mounted) return;
    setState(() => _deleting = false);
    final messenger = ScaffoldMessenger.of(context);
    final done =
        r['statusCode'] == 200 && (r['body']?['data']?['deleted'] == true);
    if (done) {
      _more.clear();
      _page = 1;
      _hasMore = null;
      ref.refresh(notificationsProvider.future);
      messenger.showSnackBar(
          SnackBar(content: Text(tr('All notifications deleted'))));
    } else {
      messenger.showSnackBar(
          SnackBar(content: Text(tr('Could not delete the notifications'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final notifications = ref.watch(notificationsProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Notifications'),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 26)),
        actions: [
          TextButton(
            key: const ValueKey('notif_delete_all'),
            onPressed: _deleting ? null : _deleteAllFlow,
            child: Text(tr('Delete All')),
          ),
        ],
      ),
      body: notifications.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        /* the member reads a sentence, not a Dart exception: whatever goes wrong inside the
           list, the phone showed `'type 'Null' is not a subtype of type 'bool'` */
        error: (e, _) => Center(child: Text(tr('Could not load'))),
        data: (items) {
          if (items.isEmpty) return Center(child: Text(tr('No notifications')));
          final first = notificationsFirstHasMore.value;
          final more = _hasMore ?? first ?? false;
          /* the identity filter runs over both the first page and the pages loaded after it, in
             one place: the rows carry page_id, and whoever is speaking decides which of them are
             theirs */
          final shown = notificationsForIdentity(
              filterNotifications([...items, ..._more], _filter));
          if (shown.isEmpty) {
            return Column(children: [
              NotifFilterBar(
                  value: _filter,
                  onChanged: (f) => setState(() => _filter = f)),
              Expanded(
                  child: Center(
                      child: Text(tr('No notifications'),
                          key: const ValueKey('notif-filter-empty')))),
            ]);
          }
          return Column(children: [
            NotifFilterBar(
                value: _filter, onChanged: (f) => setState(() => _filter = f)),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  _more.clear();
                  _page = 1;
                  _hasMore = null;
                  ref.refresh(notificationsProvider.future);
                },
                child: NotificationsList(
                  items: shown,
                  onOpen: (n) => openNotification(context, ref, n),
                  footer: _loading
                      ? const Padding(
                          padding: EdgeInsets.all(16),
                          child: Center(child: CircularProgressIndicator()))
                      : (more || _failed)
                          ? Center(
                              child: TextButton(
                                  key: const Key('notif_more'),
                                  onPressed: _loadMore,
                                  child: Text(
                                      _failed ? tr('Retry') : tr('Load more'))))
                          : null,
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }
}
