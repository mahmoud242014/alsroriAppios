import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/notification_target.dart';

NotificationTarget r(Map<String, dynamic> m) => resolveNotificationTarget(m);

void main() {
  test('notification targets', () {
    var t = r({'action': 'react_love', 'node_type': 'post', 'node_url': '28', 'url': 'https://x.test/posts/28'});
    expect([t.kind, t.id, t.openComments], [NotifTarget.post, '28', false]);
    t = r({'action': 'comment', 'node_type': 'post', 'node_url': '5', 'url': 'https://x.test/posts/5?notify_id=comment_9'});
    expect([t.kind, t.id, t.openComments], [NotifTarget.post, '5', true]);
    t = r({'action': 'reply', 'node_type': 'post', 'url': 'https://x.test/posts/5?notify_id=comment_9'});
    expect(t.openComments, true);
    t = r({'action': 'react_wow', 'node_type': 'post_comment', 'url': 'https://x.test/posts/7?notify_id=comment_1'});
    expect([t.kind, t.openComments], [NotifTarget.post, true]);
    t = r({'action': 'share', 'node_type': 'post', 'url': 'https://x.test/posts/9'});
    expect([t.kind, t.id], [NotifTarget.post, '9']);
    t = r({'action': 'chat_message', 'node_url': '3', 'url': 'https://x.test/messages/3'});
    expect([t.kind, t.id], [NotifTarget.conversation, '3']);
    t = r({'action': 'story_reply', 'conversation_id': 12, 'url': 'https://x.test/messages/12'});
    expect([t.kind, t.id], [NotifTarget.conversation, '12']);
    t = r({'action': 'story_reply', 'url': 'https://x.test/messages/new?uid=4'});
    expect(t.kind, NotifTarget.none);
    t = r({'action': 'react_story', 'node_type': 'story', 'node_url': '41', 'url': 'https://x.test/?story_id=41'});
    expect([t.kind, t.id], [NotifTarget.story, '41']);
    t = r({'action': 'friend_add', 'url': 'https://x.test/some.user'});
    expect([t.kind, t.id], [NotifTarget.profile, 'some.user']);
    t = r({'action': 'event_invitation', 'url': 'https://x.test/events/8'});
    expect([t.kind, t.id, t.spaceType], [NotifTarget.space, '8', 'event']);
    // no native route / unknown: never guess
    var g = r({'action': 'group_join', 'url': 'https://x.test/groups/some-name'});
    expect([g.kind, g.id, g.spaceType], [NotifTarget.spaceByName, 'some-name', 'group']);
    g = r({'action': 'page_invitation', 'url': 'https://x.test/pages/shop_1'});
    expect([g.kind, g.id, g.spaceType], [NotifTarget.spaceByName, 'shop_1', 'page']);
    expect(r({'action': 'group_join', 'url': 'https://x.test/groups/'}).kind, NotifTarget.none);
    t = r({'action': 'comment', 'node_type': 'post', 'url': 'https://x.test/posts/5?notify_id=comment_9'});
    expect(t.commentId, '9');
    expect(r({'action': 'comment', 'node_type': 'post', 'url': 'https://x.test/posts/5'}).commentId, '');
    expect(r({'action': 'react_like', 'node_type': 'photo', 'url': 'https://x.test/photos/3'}).kind, NotifTarget.photo);
    /* admin moderation has no native screen yet: it says so, and keeps the action verbatim */
    final admin = r({'action': 'pending_user', 'url': 'https://x.test/admincp/users/pending'});
    expect([admin.kind, admin.id], [NotifTarget.unsupported, 'pending_user']);
    expect(r({'action': 'comment', 'node_type': 'post', 'url': 'https://x.test/posts/abc'}).kind, NotifTarget.none);
    expect(r({}).kind, NotifTarget.none);
  });

  test('notification targets: wallet/money, merits, forums, settings, ads routes', () {
    var t = r({'action': 'money_sent', 'url': 'https://x.test/wallet'});
    expect(t.kind, NotifTarget.wallet);
    t = r({'action': 'wallet_withdrawal_approved', 'url': 'https://x.test/wallet/payments'});
    expect(t.kind, NotifTarget.wallet);
    t = r({'action': 'tip_sent', 'url': 'https://x.test/wallet'});
    expect(t.kind, NotifTarget.wallet);
    t = r({'action': 'wallet_pin_reset_approved', 'url': 'https://x.test/wallet'});
    expect(t.kind, NotifTarget.wallet);
    t = r({'action': 'merit_sent', 'url': 'https://x.test'});
    expect(t.kind, NotifTarget.merits);
    t = r({'action': 'merits_reminder', 'url': 'https://x.test'});
    expect(t.kind, NotifTarget.merits);
    t = r({'action': 'forum_reply', 'url': 'https://x.test/forums/thread/12'});
    expect([t.kind, t.id], [NotifTarget.forumThread, '12']);
    t = r({'action': 'points_withdrawal_approved', 'url': 'https://x.test/settings/points/payments'});
    expect(t.kind, NotifTarget.points);
    t = r({'action': 'affiliates_withdrawal_declined', 'url': 'https://x.test/settings/affiliates/payments'});
    expect(t.kind, NotifTarget.affiliates);
    t = r({'action': 'ads_campaign_approved', 'url': 'https://x.test/ads'});
    expect(t.kind, NotifTarget.adsCampaigns);
    t = r({'action': 'profile_visit', 'url': 'https://x.test/some.user'});
    expect([t.kind, t.id], [NotifTarget.profile, 'some.user']);
    t = r({'action': 'mention', 'node_type': 'story', 'node_url': 'u2', 'url': 'https://x.test/u2'});
    expect([t.kind, t.id], [NotifTarget.profile, 'u2']);
    // even with a numeric story id, the site routes story mentions to the profile
    t = r({'action': 'mention', 'node_type': 'story', 'node_url': '41', 'url': 'https://x.test/u2'});
    expect([t.kind, t.id], [NotifTarget.profile, 'u2']);
    // guards: no over-routing
    expect(r({'action': 'mention', 'node_type': 'post', 'node_url': '5', 'url': 'https://x.test/posts/5'}).kind, NotifTarget.post);
    expect(r({'action': 'merit_sent', 'url': 'https://x.test/posts/5'}).kind, NotifTarget.post);
    /* no native screen: the notification opens the site's own read-only page for its path */
    var s1 = r({'action': 'market_withdrawal_approved', 'url': 'https://x.test/settings/market'});
    expect([s1.kind, s1.id], [NotifTarget.unsupported, 'market_withdrawal_approved']);
    /* verification has a native screen too */
    s1 = r({'action': 'verification_request_approved', 'url': 'https://x.test/settings/verification'});
    expect(s1.kind, NotifTarget.verification);
    s1 = r({'action': 'verification_request_declined', 'url': 'https://x.test/settings/verification'});
    expect(s1.kind, NotifTarget.verification);
    s1 = r({'action': 'market_order', 'url': 'https://x.test/market/sales?query=9'});
    expect([s1.kind, s1.id], [NotifTarget.marketOrders, 'sales']);
    s1 = r({'action': 'market_order', 'url': 'https://x.test/market/orders'});
    expect([s1.kind, s1.id], [NotifTarget.marketOrders, '']);
    s1 = r({'action': 'market_order', 'node_url': '12', 'url': 'https://x.test/market/orders?order=12'});
    expect([s1.kind, s1.id], [NotifTarget.marketOrder, '12']);
    /* support has native screens, so its notifications no longer open the site page */
    s1 = r({'action': 'support_ticket_updated', 'url': 'https://x.test/support/tickets/4'});
    expect([s1.kind, s1.id], [NotifTarget.ticket, '4']);
    s1 = r({'action': 'support_ticket_added', 'url': 'https://x.test/support'});
    expect(s1.kind, NotifTarget.support);
    s1 = r({'action': 'support_ticket_updated', 'url': 'https://x.test/support/tickets'});
    expect(s1.kind, NotifTarget.support);
    s1 = r({'action': 'support_ticket_updated', 'url': 'https://x.test/support/tickets/abc'});
    expect(s1.kind, NotifTarget.support);
    expect(r({'action': 'support_ticket_updated', 'url': 'https://x.test/support/tickets/7'}).id, '7');
    s1 = r({'action': 'ads_campaign_added', 'url': 'https://x.test/admincp/ads/users_ads'});
    expect(s1.kind, NotifTarget.adsCampaigns);
    s1 = r({'action': 'ads_campaign_approved', 'node_url': '31', 'url': 'https://x.test/ads/31'});
    expect([s1.kind, s1.id], [NotifTarget.adsCampaign, '31']);
    /* the app has a native thread screen, so an unparseable thread id stays closed */
    expect(r({'action': 'forum_reply', 'url': 'https://x.test/forums/thread/abc'}).kind, NotifTarget.none);
    s1 = r({'action': 'ads_campaign_approved', 'url': 'https://x.test/ads/billing'});
    expect(s1.kind, NotifTarget.adsCampaigns);
    /* nothing to open stays closed: no URL, or a path the viewer must not load */
    expect([r({'action': 'x'}).kind, r({'action': 'x'}).id], [NotifTarget.unsupported, 'x']);
    /* the URL parser normalises the traversal away; only the plain segment is left */
    final trav = r({'action': 'x', 'url': 'https://x.test/a/../../etc'});
    expect([trav.kind, trav.id], [NotifTarget.unsupported, 'x']);
    expect(r({'action': 'x', 'url': 'https://x.test/'}).kind, NotifTarget.unsupported);
  });

  test('notification targets: photo notifications resolve to photo kind', () {
    var t = r({'action': 'react_like', 'node_type': 'photo', 'node_url': '3', 'url': 'https://x.test/photos/3'});
    expect([t.kind, t.id, t.openComments, t.commentId], [NotifTarget.photo, '3', false, '']);
    t = r({'action': 'comment', 'node_type': 'photo', 'node_url': '5', 'url': 'https://x.test/photos/5?notify_id=comment_9'});
    expect([t.kind, t.id, t.openComments, t.commentId], [NotifTarget.photo, '5', true, '9']);
    t = r({'action': 'react_angry', 'node_type': 'photo_comment', 'node_url': '7', 'url': 'https://x.test/photos/7?notify_id=comment_1'});
    expect([t.kind, t.openComments, t.commentId], [NotifTarget.photo, true, '1']);
    t = r({'action': 'reply', 'node_type': 'photo', 'node_url': '8', 'url': 'https://x.test/photos/8?notify_id=comment_44'});
    expect([t.kind, t.openComments, t.commentId], [NotifTarget.photo, true, '44']);
    t = r({'action': 'mention', 'node_type': 'comment_photo', 'node_url': '11', 'url': 'https://x.test/photos/11?notify_id=comment_2'});
    expect([t.kind, t.commentId], [NotifTarget.photo, '2']);
    expect(r({'action': 'react_like', 'node_type': 'photo', 'url': 'https://x.test/photos/abc'}).kind, NotifTarget.none);
  });
}
