import 'package:flutter/material.dart';

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_slidable/flutter_slidable.dart';

// Import App Files
import '../../../common/themes.dart';
import '../../../utilities/chat_live.dart';
import '../../../utilities/functions.dart';
import '../../../utilities/presence.dart';
import '../../../utilities/relative_time.dart';
import '../../../routes/router.gr.dart';
import '../../../widgets/profile_avatar.dart';
import '../../../widgets/profile_avatars_overlapping.dart';
import '../../../modals/report_modal.dart';
import '../../../widgets/family_badge.dart';
import '../../../widgets/message_ticks.dart';

class ConversationItem extends StatelessWidget {
  final Map<String, dynamic> conversation;
  final Function? onDelete;
  final Function? onLeave;

  const ConversationItem({
    super.key,
    required this.conversation,
    this.onDelete,
    this.onLeave,
    this.routeUser,
  });

  /// What the thread needs to open on the right route. A page's conversation opens through the
  /// page's own messages route, so the row carries the page with it.
  final Map<String, dynamic>? routeUser;

  /// The last message's receipt state, or null when the site sent none.
  ///
  /// The site annotates a row only when the viewer wrote the last message, so an absent status
  /// means the other person spoke last and no tick belongs on this row.
  _LastTick? get _lastTick {
    final last = conversation['last_message'];
    if (last is! Map) return null;
    final row = Map<String, dynamic>.from(last);
    final word = '${row['status'] ?? row['message_status'] ?? ''}'.trim().toLowerCase();
    final counts = MessageReceiptCounts.of(row);
    if (word.isEmpty && counts == null) return null;
    return _LastTick(state: messageTickStateOf(row), counts: counts);
  }

  @override
  Widget build(BuildContext context) {
    final languageCode = Localizations.localeOf(context).languageCode;
    /* A conversation can arrive with no last message at all (a chat opened but never written in)
       and the site has sent rows where a key is missing. Reading them straight off the map threw,
       and in a release build one such row paints Flutter's grey error box over everything below
       it. Every read below goes through these two, so a thin row draws as an empty row. */
    final rawLast = conversation['last_message'];
    final last = rawLast is Map
        ? Map<String, dynamic>.from(rawLast)
        : const <String, dynamic>{};
    String lastText(String key) => '${last[key] ?? ''}'.trim();
    final picture = '${conversation['picture'] ?? ''}'.trim();
    return Slidable(
      key: ValueKey(conversation['conversation_id']),
      endActionPane: ActionPane(
        motion: const DrawerMotion(),
        extentRatio: 0.40,
        children: [
          SlidableAction(
            onPressed: (context) {
              showModalBottomSheet(
                context: context,
                builder: (context) {
                  return ReportContentModal(
                      id: conversation['conversation_id'],
                      handle: 'conversation');
                },
              );
            },
            backgroundColor: Colors.orange,
            icon: Icons.report,
            label: tr("Report"),
          ),
          (isTrue(conversation['is_chatbox']))
              ? SlidableAction(
                  onPressed: (context) async {
                    bool? confirm = await showDialog(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: Text(tr('Leave Conversation')),
                        content: Text(tr(
                            'Are you sure you want to leave this conversation?')),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(context).pop(false),
                            child: Text(tr('Cancel')),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(context).pop(true),
                            child: Text(tr('Leave'),
                                style: TextStyle(color: Colors.red)),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true && onLeave != null) {
                      onLeave!(conversation['conversation_id']);
                    }
                  },
                  backgroundColor: Colors.red,
                  icon: Icons.exit_to_app,
                  label: tr("Leave"),
                )
              : SlidableAction(
                  onPressed: (context) async {
                    bool? confirm = await showDialog(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: Text(tr('Delete Conversation')),
                        content: Text(tr(
                            'Are you sure you want to delete this conversation?')),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(context).pop(false),
                            child: Text(tr("Cancel")),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(context).pop(true),
                            child: Text(tr("Delete"),
                                style: TextStyle(color: Colors.red)),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true && onDelete != null) {
                      onDelete!(conversation['conversation_id']);
                    }
                  },
                  backgroundColor: Colors.red,
                  icon: Icons.delete,
                  label: tr("Delete"),
                ),
        ],
      ),
      child: InkWell(
        onTap: () {
          context.router.push(ConversationRoute(
              conversationId: conversation['conversation_id'], user: routeUser));
        },
        child: ListTile(
          leading: (conversation['multiple_recipients'] == true &&
                  conversation['picture_left'] != null &&
                  conversation['picture_right'] != null)
              ? ProfileAvatarsOverlapping(
                  leftImageUrl: conversation['picture_left'],
                  rightImageUrl: conversation['picture_right'],
                )
              : ProfileAvatar(
                  imageUrl: picture,
                  isOnline: isOnlineNow(conversation),
                ),
          title: Row(
            children: [
              Flexible(
                child: Text(
                  conversation['name'],
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: (!isTrue(conversation['seen']))
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
              ),
              if (isTrue(conversation['user_verified']) ||
                  familyFlagOf(conversation)) ...[
                const SizedBox(width: 4),
                VerifiedMarks(
                    verified: isTrue(conversation['user_verified']),
                    family: familyFlagOf(conversation),
                    size: 15,
                    color: const Color(0xFF1877F2)),
              ],
              if (!isTrue(conversation['seen'])) ...[
                const SizedBox(width: 5),
                Icon(Icons.circle, size: 10, color: xPrimaryColor),
              ],
            ],
          ),
          /* the last message's own receipt state, when the site sends one: it annotates the row
             only when the viewer wrote that message, so a missing status means the other person
             spoke last and no tick belongs here */
          subtitle: Row(children: [
            Flexible(
              child: Builder(builder: (context) {
                final weight = (!isTrue(conversation['seen']))
                    ? FontWeight.bold
                    : FontWeight.normal;
                if (lastText('image').isNotEmpty) {
                  return Text(tr('Sent a photo'), style: TextStyle(fontWeight: weight));
                }
                if (lastText('video').isNotEmpty) {
                  return Text(tr('Sent a video'), style: TextStyle(fontWeight: weight));
                }
                if (lastText('voice_note').isNotEmpty) {
                  return Text(tr('Sent a voice message'), style: TextStyle(fontWeight: weight));
                }
                if (last['post'] != null && '${last['post']}'.isNotEmpty) {
                  return Text(tr('Sent a product'), style: TextStyle(fontWeight: weight));
                }
                if (last.isEmpty) {
                  /* a conversation the site opened before anyone wrote in it: say so in the row
                     rather than leaving the line blank */
                  return Text(
                    tr('No messages yet'),
                    style: TextStyle(
                      fontWeight: weight,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  );
                }
                return Text(
                  '${last['message_orginal_decoded'] ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: weight),
                );
              }),
            ),
            if (_lastTick != null) ...[
              const SizedBox(width: 4),
              MessageTicks(
                state: _lastTick!.state,
                counts: _lastTick!.counts,
                size: 14,
              ),
            ],
          ]),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                conversationRowTime(conversation, languageCode),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (conversationUnread(conversation) > 0)
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Theme.of(context).primaryColor,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    /* the count the site sent, whichever field it used: reading one field
                       straight printed "ull" in the badge when that field was missing */
                    '${conversationUnread(conversation)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The time printed on a chat row. The site sends the conversation's own time;
/// when that is missing the last message's time is the same fact, so the row
/// still carries a timestamp instead of an empty corner.
String conversationRowTime(Map conversation, String locale) {
  final last = conversation['last_message'];
  final raw = conversation['time'] ?? (last is Map ? last['time'] : null);
  if (raw == null) return '';
  final text = raw.toString().trim();
  if (text.isEmpty) return '';
  try {
    return formatRelativeTime(convertedTime(raw), locale: locale);
  } catch (_) {
    return '';
  }
}

class _LastTick {
  final MessageTickState state;
  final MessageReceiptCounts? counts;
  const _LastTick({required this.state, this.counts});
}
