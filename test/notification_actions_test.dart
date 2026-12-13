import 'package:flutter_test/flutter_test.dart';
import 'package:alsrori_app/utilities/notification_target.dart';

NotificationTarget r(Map<String, dynamic> m) => resolveNotificationTarget(m);

/// The action strings the site writes, from its own code and from the rows in its table.
/// The rule under test: the action decides first, nothing ever lands on the website's page, and
/// anything with no native screen says so with the action kept verbatim.
void main() {
  test('live rows from the site land on native screens', () {
    expect(r({'action': 'video_converted', 'url': 'https://x.test/posts/9'}).kind, NotifTarget.none);
    expect(r({'action': 'chat_message', 'conversation_id': '12', 'url': 'https://x.test/messages/12'}).kind,
        NotifTarget.conversation);
    expect(r({'action': 'comment', 'node_type': 'post', 'url': 'https://x.test/posts/39'}).kind, NotifTarget.post);
    expect(r({'action': 'follow', 'url': 'https://x.test/mahmoudali'}).kind, NotifTarget.profile);
    expect(r({'action': 'profile_visit', 'url': 'https://x.test/mahmoudali'}).kind, NotifTarget.profile);
    expect(r({'action': 'poke', 'url': 'https://x.test/mahmoudali'}).kind, NotifTarget.profile);
    expect(r({'action': 'gift', 'url': 'https://x.test/mahmoudali'}).kind, NotifTarget.profile);
    expect(r({'action': 'live_stream', 'node_url': '21', 'url': 'https://x.test/live/21'}).kind, NotifTarget.liveStream);
    expect([r({'action': 'live_stream', 'node_url': '21', 'url': 'https://x.test/live/21'}).id], ['21']);
    expect(r({'action': 'money_sent', 'node_type': '5', 'url': 'https://x.test/wallet'}).kind, NotifTarget.wallet);
    expect(r({'action': 'tip_sent', 'node_type': '100', 'url': 'https://x.test/wallet'}).kind, NotifTarget.wallet);
    expect(r({'action': 'page_review', 'node_type': 'Alsrori', 'url': 'https://x.test/pages/alsrori'}).kind,
        NotifTarget.spaceByName);
    expect(r({'action': 'post_review', 'node_url': '4', 'url': 'https://x.test/posts/4'}).kind, NotifTarget.post);
    expect(r({'action': 'support_ticket_created', 'node_url': '7', 'url': 'https://x.test/support/tickets/7'}).kind,
        NotifTarget.ticket);
    expect(r({'action': 'wallet_pin_reset_approved', 'url': 'https://x.test/settings/security'}).kind,
        NotifTarget.wallet);
    expect(r({'action': 'ads_campaign_approved', 'node_url': '16', 'url': 'https://x.test/ads/16'}).kind,
        NotifTarget.adsCampaign);
    expect(r({'action': 'ads_campaign_declined', 'node_url': '1', 'url': 'https://x.test/ads/1'}).kind,
        NotifTarget.adsCampaign);
    expect(r({'action': 'react_love', 'node_type': 'story', 'node_url': '41', 'url': 'https://x.test/'}).kind,
        NotifTarget.story);
    expect(r({'action': 'react_angry', 'node_type': 'story', 'node_url': '7', 'url': 'https://x.test/'}).kind,
        NotifTarget.story);
    expect(r({'action': 'react_love', 'node_type': 'post_comment', 'url': 'https://x.test/posts/5?notify_id=comment_2'}).kind,
        NotifTarget.post);
    expect(r({'action': 'share', 'node_type': 'post', 'url': 'https://x.test/posts/1'}).kind, NotifTarget.post);
  });

  test('marketplace, withdrawals and the review family are placed by action', () {
    for (final action in [
      'market_order',
      'market_order_status_updated',
      'market_order_tracking_updated',
      'market_order_delivered',
      'market_order_delivered_buyer_system',
      'market_order_delivered_seller_system',
      'market_outofstock',
    ]) {
      final t = r({'action': action, 'node_url': '44', 'url': 'https://x.test/market/orders'});
      expect([t.kind, t.id], [NotifTarget.marketOrder, '44'], reason: action);
    }
    expect(r({'action': 'bank_transfer_approved', 'url': 'https://x.test/wallet'}).kind, NotifTarget.wallet);
    expect(r({'action': 'wallet_withdrawal_declined', 'url': 'https://x.test/wallet'}).kind, NotifTarget.wallet);
    expect(r({'action': 'funding_withdrawal_approved', 'url': 'https://x.test/wallet'}).kind, NotifTarget.wallet);
    expect(r({'action': 'monetization_withdrawal_approved', 'url': 'https://x.test/wallet'}).kind, NotifTarget.wallet);
    expect(r({'action': 'affiliates_withdrawal_approved', 'url': 'https://x.test/settings/affiliates'}).kind,
        NotifTarget.affiliates);
    expect(r({'action': 'points_withdrawal_declined', 'url': 'https://x.test/settings/points'}).kind, NotifTarget.points);
    expect(r({'action': 'verification_request_page_approved', 'url': 'https://x.test/settings/verification'}).kind,
        NotifTarget.verification);
    for (final action in ['group_review', 'event_review', 'group_review_reply', 'event_review_reply']) {
      final t = r({'action': action, 'url': 'https://x.test/groups/alsrori-group'});
      expect([t.kind, t.spaceType], [NotifTarget.spaceByName, 'group'], reason: action);
    }
    expect(r({'action': 'event_review', 'url': 'https://x.test/events/8'}).kind, NotifTarget.space);
  });

  test('nothing lands on the site page, and an unplaced action says which one it was', () {
    for (final action in [
      'pending_user',
      'job_application',
      'course_application',
      'funding_donation',
      'collaborative_post',
      'mass_notification',
      'wall',
      'vote',
      'async_request',
    ]) {
      final t = r({'action': action, 'url': 'https://x.test/settings/market'});
      expect(t.kind, NotifTarget.unsupported, reason: action);
      expect(t.id, action, reason: 'the action is kept so the missing screen is visible');
    }
    expect(r({'action': 'pending_user', 'url': 'https://x.test/admincp/users/pending'}).id, 'pending_user');
    expect(r({'action': 'unknown_thing', 'url': 'https://x.test/somewhere/new'}).kind, NotifTarget.unsupported);
    /* no row may land on nothing: the site's own pages are gone from the app,
       so an unplaced action has to surface itself on the native card */
    final samples = [
      {'action': 'pending_user', 'url': 'https://x.test/admincp/users/pending'},
      {'action': 'ads_campaign_approved', 'url': 'https://x.test/ads/billing'},
      {'action': 'market_withdrawal_approved', 'url': 'https://x.test/settings/market'},
    ];
    for (final s in samples) {
      expect(r(s).opens, isTrue, reason: '$s');
      expect(r(s).kind, isNot(NotifTarget.none), reason: '$s');
    }
  });

  test('a broadcast row with no conversation and no URL still resolves or says so', () {
    expect(r({'action': 'mass_notification'}).kind, NotifTarget.unsupported);
    expect(r({'action': 'merit_received'}).kind, NotifTarget.merits);
  });
}
