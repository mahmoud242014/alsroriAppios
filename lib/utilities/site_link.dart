import 'package:flutter/material.dart';

import '../screens/conversation/conversation_screen.dart' show ConversationScreen;
import '../screens/feed/forums_screen.dart' show ThreadScreen;
import '../screens/feed/post_detail_screen.dart' show PostDetailScreen;
import '../screens/feed/profile_screen.dart' show ProfileScreen;
import '../screens/feed/site_link_unavailable_screen.dart';
import '../screens/feed/space_screen.dart' show SpaceScreen;
import '../widgets/gallery_post_footer.dart' show ResolvedGalleryFooter;
import '../widgets/photo_gallery.dart' show PhotoGalleryScreen;
import 'external_link.dart';
import 'functions.dart' show sendAPIRequest;
import 'notification_target.dart';

/// Links to the site's own pages, opened on the app's own screens.
///
/// The rule the app is built on is that nothing opens a page of alsrori.com: not the browser, not a
/// web view. A link somebody pastes into a chat is the one place a site address still arrives, so
/// this recognises the shapes the site uses, sends the ones the app has a screen for to that
/// screen, and for the rest shows a card that names the address instead of pretending to open it.
///
/// The path grammar is not re-invented here: [resolveNotificationTarget] already reads it for
/// notifications, so the same reading is used for both and the two cannot drift apart.

/// True for the site's own addresses, including the www host.
bool isSiteLink(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null) return false;
  if (uri.scheme != 'http' && uri.scheme != 'https') return false;
  final host = uri.host.toLowerCase();
  return host == 'alsrori.com' || host == 'www.alsrori.com';
}

List<String> _segments(String raw) {
  try {
    return Uri.parse(raw.trim()).pathSegments.where((s) => s.isNotEmpty).toList();
  } catch (_) {
    return const [];
  }
}

/// The screen a site link should open, or null when the link is not the site's.
///
/// An address the app has no screen for comes back as [NotifTarget.unsupported] carrying the path,
/// so the caller can show it rather than guess.
NotificationTarget? resolveSiteLink(String raw) {
  if (!isSiteLink(raw)) return null;
  final target = resolveNotificationTarget({'url': raw.trim()});
  if (target.kind != NotifTarget.unsupported) return target;

  /* /username is how the site writes a profile, and a bare link has no action to say so the way a
     notification does. A single safe segment that the path grammar above did not already claim is
     a username. */
  final seg = _segments(raw);
  if (seg.length == 1 && RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(seg[0])) {
    return NotificationTarget(NotifTarget.profile, seg[0]);
  }
  return target;
}

void _push(BuildContext context, WidgetBuilder builder) {
  Navigator.of(context).push(MaterialPageRoute(builder: builder));
}

/// Opens a site link on the app's own screen, or says honestly that it has none.
Future<void> openSiteLink(BuildContext context, String raw) async {
  final target = resolveSiteLink(raw);
  if (target == null) return;
  switch (target.kind) {
    case NotifTarget.post:
      _push(
          context,
          (_) => PostDetailScreen(
              postId: target.id,
              openComments: target.openComments,
              focusCommentId: target.commentId.isEmpty ? null : target.commentId));
      return;
    case NotifTarget.profile:
      _push(context, (_) => ProfileScreen(username: target.id));
      return;
    case NotifTarget.space:
      _push(context, (_) => SpaceScreen(type: target.spaceType, id: target.id));
      return;
    case NotifTarget.forumThread:
      _push(context, (_) => ThreadScreen(threadId: target.id));
      return;
    case NotifTarget.conversation:
      _push(context, (_) => ConversationScreen(conversationId: target.id));
      return;
    case NotifTarget.spaceByName:
      await _openSpaceByName(context, target);
      return;
    case NotifTarget.photo:
      await _openPhoto(context, target.id);
      return;
    default:
      _push(context, (_) => SiteLinkUnavailableScreen(url: raw.trim()));
      return;
  }
}

/// A page, group or event link carries the name slug; the app's screen needs the id, and the site
/// answers it through the same resolve the notifications use.
Future<void> _openSpaceByName(BuildContext context, NotificationTarget target) async {
  Map<String, dynamic> r;
  try {
    r = await sendAPIRequest('feed/space/resolve',
        queryParameters: {'type': target.spaceType, 'name': target.id});
  } catch (_) {
    r = {'statusCode': 0};
  }
  if (!context.mounted) return;
  final body = r['body'];
  final data = body is Map ? body['data'] : null;
  final id = data is Map ? '${data['id'] ?? ''}' : '';
  if (r['statusCode'] == 200 && RegExp(r'^\d+$').hasMatch(id)) {
    _push(context, (_) => SpaceScreen(type: target.spaceType, id: id));
    return;
  }
  _push(context, (_) => SiteLinkUnavailableScreen(url: 'alsrori.com/${target.spaceType}s/${target.id}'));
}

/// A photo link resolves to the post that owns it, or to the photo itself, exactly as a photo
/// notification does.
Future<void> _openPhoto(BuildContext context, String photoId) async {
  Map<String, dynamic> r;
  try {
    r = await sendAPIRequest('feed/photo/resolve', queryParameters: {'id': photoId});
  } catch (_) {
    r = {'statusCode': 0};
  }
  if (!context.mounted) return;
  final body = r['body'];
  final data = r['statusCode'] == 200 && body is Map && body['data'] is Map
      ? body['data'] as Map
      : const <String, dynamic>{};
  final postId = '${data['post_id'] ?? ''}';
  final image = '${data['image'] ?? ''}';
  final urls = [
    for (final ph in (data['photos'] as List? ?? const []))
      if (ph is Map && '${ph['source'] ?? ''}'.isNotEmpty) '${ph['source']}'
  ];
  if (urls.isEmpty && image.isNotEmpty) urls.add(image);
  final at = () {
    final raw = int.tryParse('${data['index'] ?? ''}');
    return raw != null && raw >= 0 && raw < urls.length ? raw : 0;
  }();
  if (urls.isNotEmpty) {
    final footer = RegExp(r'^\d+$').hasMatch(postId)
        ? (_) => ResolvedGalleryFooter(postId: postId)
        : null;
    _push(context, (_) => PhotoGalleryScreen(urls: urls, initialIndex: at, footerBuilder: footer));
    return;
  }
  if (RegExp(r'^\d+$').hasMatch(postId)) {
    _push(context, (_) => PostDetailScreen(postId: postId));
    return;
  }
  _push(context, (_) => SiteLinkUnavailableScreen(url: 'alsrori.com/photos/$photoId'));
}

/// The one way a tapped link leaves a text.
///
/// The site's own pages stay in the app. Somebody else's address opens in the browser, after the
/// person is told where it goes. A mail or phone address goes to the system app that handles it.
/// Anything else says what it cannot do, with the address on screen.
Future<void> openAnyLink(BuildContext context, String raw) async {
  final url = raw.trim();
  if (url.isEmpty) return;
  if (isSiteLink(url)) {
    await openSiteLink(context, url);
    return;
  }
  if (isExternalWebLink(url)) {
    await openExternalLink(context, url);
    return;
  }
  final uri = Uri.tryParse(url);
  if (uri != null && (uri.scheme == 'mailto' || uri.scheme == 'tel')) {
    try {
      await externalLauncher(uri);
    } catch (_) {/* nothing on the phone handles it: the text stays as it is */}
    return;
  }
  _push(context, (_) => SiteLinkUnavailableScreen(url: url));
}
