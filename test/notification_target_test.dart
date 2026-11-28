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
    expect(r({'action': 'react_like', 'node_type': 'photo', 'url': 'https://x.test/photos/3'}).kind, NotifTarget.none);
    expect(r({'action': 'pending_user', 'url': 'https://x.test/admincp/users/pending'}).kind, NotifTarget.none);
    expect(r({'action': 'comment', 'node_type': 'post', 'url': 'https://x.test/posts/abc'}).kind, NotifTarget.none);
    expect(r({}).kind, NotifTarget.none);
  });
}
