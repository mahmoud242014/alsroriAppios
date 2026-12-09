import '../../routes/router.dart';
import '../../routes/router.gr.dart';
import '../notification_target.dart' show resolveNotificationTarget;

enum PushTargetKind { conversation, notification, notifications, none }

/// Where a tapped notification goes.
class PushTarget {
  final PushTargetKind kind;

  /// Conversation id, when [kind] is [PushTargetKind.conversation].
  final String id;

  /// The notification the tap was about, when [kind] is
  /// [PushTargetKind.notification]. It is resolved with the same rules the
  /// in-app list uses, so a push and a row lead to the same screen.
  final Map<String, dynamic> payload;

  const PushTarget(this.kind, [this.id = '', this.payload = const {}]);

  static const none = PushTarget(PushTargetKind.none);

  @override
  bool operator ==(Object other) =>
      other is PushTarget &&
      other.kind == kind &&
      other.id == id &&
      other.payload.length == payload.length;

  @override
  int get hashCode => Object.hash(kind, id, payload.length);

  @override
  String toString() => 'PushTarget(${kind.name}${id.isEmpty ? '' : ':$id'})';
}

/// Where a tapped notification leads, decided from the payload alone so it can
/// be tested without a device, a router or a live server.
///
/// Order: the site's own deep link, then the conversation id the site puts in
/// the payload, then the notifications list. The list is a correct landing place
/// for every notification the site sends, and it shows the item the tap was
/// about, so an unrecognised payload never drops the tap on the floor.
PushTarget routeForPush({
  String? launchUrl,
  Map<String, dynamic> data = const <String, dynamic>{},
}) {
  final url = (launchUrl ?? '').trim();
  if (url.isNotEmpty) {
    final path = url.replaceFirst('sngine_messenger://', '');
    final parts = path.split('/').where((p) => p.isNotEmpty).toList();
    final i = parts.indexOf('messages');
    if (i != -1 && i < parts.length - 1 && parts[i + 1].isNotEmpty) {
      return PushTarget(PushTargetKind.conversation, parts[i + 1]);
    }
  }
  final conv = (data['conversation_id'] ?? '').toString().trim();
  if (conv.isNotEmpty && int.tryParse(conv) != null) {
    return PushTarget(PushTargetKind.conversation, conv);
  }
  /* anything else the payload can place (a post, a profile, a story, a photo,
     a space, a wallet page) opens that screen, not the list it happens to be
     listed in: the same resolver the in-app list uses decides. */
  if (resolveNotificationTarget(data).opens) {
    return PushTarget(PushTargetKind.notification, '', data);
  }
  return const PushTarget(PushTargetKind.notifications);
}

/// Opens [target]. The chat tab stays underneath a conversation so Back returns
/// to the messages list rather than to whatever was open before the tap.
Future<void> applyPushTarget(AppRouter router, PushTarget target) async {
  switch (target.kind) {
    case PushTargetKind.conversation:
      await router.root.replaceAll([
        MainRoute(children: [ChatsRoute()]),
      ]);
      await router.push(ConversationRoute(conversationId: target.id));
    case PushTargetKind.notification:
    case PushTargetKind.notifications:
      /* a named notification lands on its list first: the list opens the parked
         payload itself, so the screen it opens is pushed on top of the list and
         Back returns to the list rather than to whatever was open before. */
      await router.root.replaceAll([
        MainRoute(children: [NotificationsRoute()]),
      ]);
    case PushTargetKind.none:
      return;
  }
}
