import 'package:flutter/material.dart';

// Import Third Party Packages
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';

// Import App Files
import 'message/message_bubble.dart';
import '../../../common/themes.dart';
import '../message_values.dart';
import '../../../providers/system_provider.dart';
import '../../../utilities/functions.dart';
import '../../../utilities/relative_time.dart';
import '../../../widgets/profile_avatar.dart';
import '../../../widgets/family_badge.dart';
import '../../../widgets/message_ticks.dart';
import '../../../widgets/stickers.dart';
import '../../../widgets/video_preview.dart';
import '../../../widgets/story_ref_card.dart';
import '../../../widgets/voice_note_player.dart';
import '../../../widgets/chat_call_row.dart';
import '../../../utilities/call_message.dart';
import '../../../widgets/product_preview.dart';
import '../../../widgets/image_preview.dart';
import '../../../modals/who_reacts_modal.dart';
import '../../../widgets/chat_reaction_face.dart' show chatReactionFace;

/// The colour a page's name carries over its own words: the site's blue, the same one it paints a
/// page's comment with, so a page reads as a page in both places without a badge saying so.
const Color kPageNameInk = Color(0xFF1877F2);

class ChatMessage extends ConsumerWidget {
  final Map<String, dynamic> message;
  final bool isCurrentUser;
  final bool isMultipleRecipients;

  /// Whether this row should name its sender even in a one-to-one thread.
  ///
  /// A page's inbox is a one-to-one thread between the page and one member, but the two sides are
  /// different identities: a bubble with only a letter for a face left the member unnamed.
  final bool showSenderName;

  /// Whether the other person has seen this conversation, from the site's seen_name_list. It is
  /// what lets my messages show the read ticks before the site sends a status on each message.
  final bool recipientSeen;
  final Function onReact;
  final Function? onCopy;
  final Function? onDelete;

  /// Calling back from a call row. Given the kind the row was made with.
  final void Function(bool video)? onCall;

  const ChatMessage({
    super.key,
    required this.message,
    required this.isCurrentUser,
    required this.isMultipleRecipients,
    this.showSenderName = false,
    this.recipientSeen = false,
    required this.onReact,
    this.onCopy,
    this.onDelete,
    this.onCall,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    /* one reader for the message body: the site fills message_decoded, text or neither, and a
       preview field must never stand in for the message itself */
    /* a call is its own row, not an empty bubble: the site writes one for every call it places,
       answered or not, and the row says how it ended */
    final call = CallLog.from(message, outgoing: isCurrentUser);
    if (call != null) {
      return ChatCallRow(
        log: call,
        isCurrentUser: isCurrentUser,
        onCall: onCall == null ? null : () => onCall!(call.kind == CallKind.video),
      );
    }
    final chatBody = chatMessageText(Map<String, dynamic>.from(message));
    /* a message written as a page carries the page's own snapshot: the site answers sender_name and
       sender_picture for both kinds, and the page fields are the fallback for an older row */
    /* the row says a page wrote it in whichever way the site filled it: a sender type, a flag, or
       just the page's own id and snapshot (conversations_messages.page_id/page_name/page_picture,
       which the site writes on every as_page message) */
    final pageId = '${message['page_id'] ?? ''}'.trim();
    final asPage = '${message['sender_type'] ?? ''}' == 'page' ||
        isTrue(message['is_page']) ||
        (pageId.isNotEmpty && pageId != '0') ||
        '${message['page_name'] ?? ''}'.trim().isNotEmpty;
    final senderName = '${message['sender_name'] ?? ''}'.trim().isNotEmpty
        ? '${message['sender_name']}'
        : ('${message['page_name'] ?? ''}'.trim().isNotEmpty
            ? '${message['page_name']}'
            : '${message['user_fullname'] ?? ''}');
    final senderPicture = '${message['sender_picture'] ?? ''}'.trim().isNotEmpty
        ? '${message['sender_picture']}'
        : ('${message['page_picture'] ?? ''}'.trim().isNotEmpty
            ? '${message['page_picture']}'
            : '${message['user_picture'] ?? ''}');
    final $system = ref.read(systemProvider);
    final double avatarRadius = 20;
    final double avatarDiameter = avatarRadius * 2;
    return Padding(
      // 12 a side: the bubble used to sit 8 from the edge, which read as glued
      // to the screen once the row mirrored for RTL.
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Column(
        crossAxisAlignment:
            isCurrentUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (!isCurrentUser && (isMultipleRecipients || asPage || showSenderName))
            Padding(
              padding: EdgeInsets.only(bottom: 2, left: avatarDiameter + 10),
              child: Column(
                children: [
                  /* the sender's name carries the same marks it carries everywhere else: the blue
                     check for a verified account and the A for a verified family member */
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Flexible(
                      child: Text(
                        senderName,
                        key: const Key('chat_sender_name'),
                        overflow: TextOverflow.ellipsis,
                        /* a page's name sits in the site's own blue over its message, the way the
                           site draws a page's comment: the same word in the same colour in both
                           places, and no badge repeating that it is a page */
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: asPage
                                ? kPageNameInk
                                : Theme.of(context).colorScheme.onSurface),
                      ),
                    ),
                    if (isTrue(message['user_verified']) ||
                        familyFlagOf(message)) ...[
                      const SizedBox(width: 3),
                      VerifiedMarks(
                        verified: isTrue(message['user_verified']),
                        family: familyFlagOf(message),
                        size: 13,
                        color: const Color(0xFF1877F2),
                      ),
                    ],
                  ]),
                  SizedBox(height: 4),
                ],
              ),
            ),
          if (isCurrentUser && asPage)
            Padding(
              padding: const EdgeInsets.only(bottom: 2, right: 4),
              child: Text(
                senderName,
                key: const Key('chat_own_page_name'),
                textAlign: TextAlign.end,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 12, color: kPageNameInk),
              ),
            ),
          Row(
            mainAxisAlignment:
                isCurrentUser ? MainAxisAlignment.end : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isCurrentUser) ...[
                ProfileAvatar(
                  imageUrl: senderPicture,
                  radius: avatarRadius,
                  name: senderName,
                ),
                SizedBox(width: 10),
              ],
              Flexible(
                child: Column(
                  crossAxisAlignment: isCurrentUser
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  children: [
                    // Message Bubble
                    MessageBubble(
                      message: message,
                      isCurrentUser: isCurrentUser,
                      onReact: onReact,
                      onCopy: onCopy,
                      onDelete: onDelete,
                      reactions: $system['reactions_enabled'],
                      hasReactions: message['reactions_total_count'] > 0,
                      child: Material(
                        color: Colors.transparent,
                        child: Column(
                          crossAxisAlignment: isCurrentUser
                              ? CrossAxisAlignment.end
                              : CrossAxisAlignment.start,
                          children: [
                            // The story this message answers, drawn above the reply exactly as
                            // the site draws it. An expired story leaves no card at all.
                            if (storyCardOf(message) != null)
                              Container(
                                margin: EdgeInsets.only(
                                    bottom: chatBody.isNotEmpty ? 5 : 0),
                                child: StoryRefCard(
                                  card: storyCardOf(message)!,
                                  uploads: "${$system['system_uploads']}",
                                  isCurrentUser: isCurrentUser,
                                ),
                              ),
                            // Text Message
                            if (chatBody.isNotEmpty)
                              Container(
                                // constraints: (message['reactions_total_count'] > 0) ? BoxConstraints(minWidth: 140) : null,
                                padding: EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 10),
                                decoration: BoxDecoration(
                                  color: isCurrentUser
                                      ? xPrimaryColor
                                      : Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? const Color(0xFF3a3b3b)
                                          : Colors.grey.shade200,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: stickerAwareChatMessage(
                                    context,
                                    chatBody,
                                    isCurrentUser,
                                    17),
                              ),
                            // Image Message
                            if (message['image'].isNotEmpty)
                              Container(
                                margin: EdgeInsets.only(
                                    top: (chatBody.isNotEmpty)
                                        ? 5
                                        : 0),
                                child: GestureDetector(
                                  onTap: () {
                                    showDialog(
                                      context: context,
                                      builder: (context) => Dialog(
                                        insetPadding: EdgeInsets.zero,
                                        child: ImagePreview(
                                            imageUrl:
                                                "${$system['system_uploads']}/${message['image']}"),
                                      ),
                                    );
                                  },
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(18),
                                    child: CachedNetworkImage(
                                      imageUrl:
                                          "${$system['system_uploads']}/${message['image']}",
                                      width: 200,
                                      fit: BoxFit.cover,
                                      placeholder: (context, url) => Container(
                                        padding: EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 50),
                                        color: Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? const Color(0xFF3a3b3b)
                                            : Colors.grey.shade200,
                                        child: Center(
                                          child: CircularProgressIndicator(),
                                        ),
                                      ),
                                      errorWidget: (context, url, error) =>
                                          const Icon(Icons.error),
                                    ),
                                  ),
                                ),
                              ),
                            // Video Message
                            if (message['video'].isNotEmpty)
                              Container(
                                margin: EdgeInsets.only(
                                    top: (chatBody.isNotEmpty)
                                        ? 5
                                        : 0),
                                child: VideoPreview(
                                  videoUrl:
                                      "${$system['system_uploads']}/${message['video']}",
                                ),
                              ),
                            // Voice Message
                            if (message['voice_note'].isNotEmpty)
                              Container(
                                margin: EdgeInsets.only(
                                    top: (chatBody.isNotEmpty)
                                        ? 5
                                        : 0),
                                child: VoiceNotePlayer(
                                  audioSrc:
                                      "${$system['system_uploads']}/${message['voice_note']}",
                                  isCurrentUser: isCurrentUser,
                                  background: isCurrentUser
                                      ? xPrimaryColor
                                      : Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? const Color(0xFF3a3b3b)
                                          : Colors.grey.shade200,
                                  /* the bubble's own text: white on the coloured outgoing bubble,
                                     the theme's ink on the incoming one */
                                  foreground: isCurrentUser
                                      ? Colors.white
                                      : Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                            // Product Message
                            if (message['post'] != null &&
                                message['post'].isNotEmpty)
                              Container(
                                margin: EdgeInsets.only(
                                    top: (chatBody.isNotEmpty)
                                        ? 5
                                        : 0),
                                child: ProductPreview(
                                  title: message['post']['product']['name'],
                                  imageUrl:
                                      "${$system['system_uploads']}/${message['post']['photos'][0]['source']}",
                                  price: message['post']['product']
                                      ['price_formatted'],
                                ),
                              ),
                            if (message['reactions_total_count'] > 0)
                              Transform.translate(
                                offset: Offset(0, -5),
                                child: InkWell(
                                  onTap: () {
                                    showModalBottomSheet(
                                      context: context,
                                      builder: (context) {
                                        return WhoReactsModal(
                                            messageId: message['message_id']);
                                      },
                                    );
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? const Color(0xFF3a3b3b)
                                          : Colors.grey.shade200,
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                        width: 2,
                                        color: Theme.of(context).colorScheme.surface,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        ...message['reactions']
                                            .entries
                                            .where((reaction) =>
                                                reactionCountOf(
                                                    reaction.value) >
                                                0)
                                            .take(3)
                                            .map(
                                              (reaction) => Container(
                                                margin: const EdgeInsets.only(
                                                    right: 1),
                                                child: reactionChipImage(
                                                    $system[
                                                        'reactions_enabled'],
                                                    reaction.key),
                                              ),
                                            ),
                                        SizedBox(width: 2),
                                        Text(
                                          message['reactions_total_count']
                                              .toString(),
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    // Timeago, with the message ticks beside it on my own messages
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          relativeTime(context, convertedTime(message['time'])),
                          /* the theme's secondary ink: grey[600] measured 4.18:1 on the light
                             page, just under the floor, and the time is the line people read to
                             place a message */
                          style: TextStyle(
                            fontSize: 11,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (isCurrentUser) ...[
                          const SizedBox(width: 3),
                          MessageTicks(
                            state: messageTickStateOf(message,
                                mine: true, threadSeen: recipientSeen),
                            counts: MessageReceiptCounts.of(message),
                            size: 14,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The site's own reaction image for a type, or a neutral dot when the flag map
/// has no entry for it. A message can still carry a type the map dropped, and
/// that must never throw while the list is drawing.
Widget reactionChipImage(dynamic enabled, String type) =>
    chatReactionFace(enabled, type, 14);
