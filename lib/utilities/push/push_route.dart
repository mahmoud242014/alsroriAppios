import '../../routes/router.dart';
import '../../routes/router.gr.dart';

enum PushTargetKind { conversation, notifications, none }

/// Where a tapped notification goes.
class PushTarget {
  final PushTargetKind kind;

  /// Conversation id, when [kind] is [PushTargetKind.conversation].
  final String id;

  const PushTarget(this.kind, [this.id = '']);

  static const none = PushTarget(PushTargetKind.none);

  @override
  bool operator ==(Object other) =>
      other is PushTarget && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);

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
    case PushTargetKind.notifications:
      await router.root.replaceAll([
        MainRoute(children: [NotificationsRoute()]),
      ]);
    case PushTargetKind.none:
      return;
  }
}
