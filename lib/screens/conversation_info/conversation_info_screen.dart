import '../feed/profile_screen.dart' show profileBlockApi;
import 'package:flutter/material.dart';

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Import App Files
import '../../providers/chats_provider.dart';
import '../../utilities/functions.dart';
import '../../utilities/profile_about.dart';
import '../../widgets/profile_avatars_overlapping.dart';
import '../../widgets/family_badge.dart';
import '../../widgets/snackbar.dart';
import '../../modals/report_modal.dart';
import '../settings/components/menu_tile.dart';

/// Test seam: every conversation action on this screen (block, leave, delete, and the colour picker
/// that follows). Real calls go through sendAPIRequest.
Future<Map<String, dynamic>> Function(String endpoint,
    {String method, Map<String, dynamic>? body}) chatActionsApi = (endpoint,
        {method = 'GET', body}) =>
    sendAPIRequest(endpoint, method: method, body: body);

/// The conversation colours the site accepts on POST chat/actions/color. Anything else is a 400,
/// so the picker only ever offers these.
const List<String> conversationColors = [
  '#008484',
  '#01a5a5',
  '#056bba',
  '#0ba05d',
  '#0e71ea',
  '#2b87ce',
  '#51bcbc',
  '#5462a5',
  '#56c4c5',
  '#5e72e4',
  '#609b41',
  '#70a0e0',
  '#8ec96c',
  '#a085e2',
  '#a1ce79',
  '#aa2294',
  '#b582af',
  '#c9605e',
  '#ed9e6a',
  '#f2812b',
  '#f33d4c',
  '#f9a722',
  '#f9c270',
  '#fc9cde',
  '#ff72d2',
];

@RoutePage()
class ConversationInfoScreen extends ConsumerStatefulWidget {
  static const routeName = '/conversation-info';

  final Map<String, dynamic> conversation;

  const ConversationInfoScreen({super.key, required this.conversation});

  @override
  ConsumerState<ConversationInfoScreen> createState() =>
      _ConversationInfoScreenState();
}

class _ConversationInfoScreenState
    extends ConsumerState<ConversationInfoScreen> {
  bool isBlocking = false;
  bool isDeleting = false;
  bool isLeaving = false;
  String? conversationColor;

  /// The other person's public profile details, from the same route the profile page uses. It is
  /// what gives this screen a handle and a bio; a group has none, and a failed load leaves the
  /// screen exactly as it was rather than showing an error on a settings list.
  ProfileAbout? about;

  @override
  void initState() {
    super.initState();
    final raw = widget.conversation['color'];
    if (raw is String && raw.isNotEmpty) conversationColor = raw.toLowerCase();
    loadAbout();
  }

  Future<void> loadAbout() async {
    if (isTrue(widget.conversation['multiple_recipients'])) return;
    final id = int.tryParse('${widget.conversation['user_id'] ?? ''}') ?? 0;
    if (id <= 0) return;
    final r = await ProfileAboutClient().load(userId: id);
    if (!mounted || !r.loaded || r.about == null) return;
    setState(() => about = r.about);
  }

  /// The handle under the name: the profile's when it loaded, the conversation's otherwise.
  String get handle {
    final loaded = about?.userName ?? '';
    if (loaded.trim().isNotEmpty) return loaded.trim();
    final raw = widget.conversation['user_name'] ??
        widget.conversation['username'] ??
        '';
    return raw.toString().trim();
  }

  /// The bio: the profile's, or whatever the conversation payload carries.
  /// A bio the site may have stored with markup, as one plain paragraph.
  static String plainBio(String raw) {
    final noTags = raw
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ');
    return decodeHtmlEntities(noTags).trim();
  }

  String get biography {
    final loaded = about?.about.biography ?? '';
    if (loaded.trim().isNotEmpty) return plainBio(loaded);
    final raw = widget.conversation['user_biography'] ??
        widget.conversation['user_about'] ??
        '';
    return plainBio(raw.toString());
  }

  /// Posts, friends and followers in one line, only when the profile answered.
  String get countsLine {
    final c = about?.counts;
    if (c == null) return '';
    if (c.posts == 0 && c.friends == 0 && c.followers == 0) return '';
    return '${c.posts} ${tr('Posts')} · ${c.friends} ${tr('Friends')} · ${c.followers} ${tr('Followers')}';
  }

  Future<void> blockUser() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Block User')),
        content: Text(tr('Are you sure you want to block this user?')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancel'))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Block'))),
        ],
      ),
    );
    if (confirmed != true) return;
    final rawUserId = widget.conversation['user_id'];
    if (rawUserId == null) {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(snackBarError(tr('Unable to block: user not found')));
      return;
    }
    setState(() => isBlocking = true);
    final ok = await profileBlockApi(rawUserId.toString());
    setState(() => isBlocking = false);
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(snackBarMessage(tr('User blocked')));
    } else {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(snackBarError(tr('Could not complete the action')));
    }
  }

  Future<void> deleteChat() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Delete Conversation')),
        content: Text(tr(
            'This permanently deletes this conversation for you and the other person. It cannot be undone.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancel'))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Delete'))),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => isDeleting = true);
    // DELETE chat/conversation/<id> is the real mobile route. It is a hard delete for both people and
    // 1:1 only (groups get 'not authorized'), which is why the tile is hidden for groups above.
    final response = await chatActionsApi(
      'chat/conversation/${widget.conversation['conversation_id']}',
      method: 'DELETE',
    );
    setState(() => isDeleting = false);
    if (!mounted) return;
    if (response['statusCode'] == 200) {
      ref.read(chatsRefreshProvider.notifier).refresh();
      context.router.popUntilRoot();
    } else {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(snackBarError(response['body']['message']));
    }
  }

  void reportConversation() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (_, controller) => ReportContentModal(
          id: widget.conversation['conversation_id'].toString(),
          handle: 'conversation',
        ),
      ),
    );
  }

  Future<void> leaveGroup() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Leave Group')),
        content: Text(tr('Are you sure you want to leave this group?')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancel'))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Leave'))),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => isLeaving = true);
    final response = await chatActionsApi(
      'chat/actions/leave',
      method: 'POST',
      body: {
        'conversation_id': widget.conversation['conversation_id'],
      },
    );
    setState(() => isLeaving = false);
    if (!mounted) return;
    if (response['statusCode'] == 200) {
      ref.read(chatsRefreshProvider.notifier).refresh();
      context.router.popUntilRoot();
    } else {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(snackBarError(response['body']['message']));
    }
  }

  Future<void> pickColor() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Chat Colour'),
                  style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(tr('Shared with everyone in this conversation')),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final color in conversationColors)
                    InkWell(
                      key: ValueKey<String>('chat-color-$color'),
                      onTap: () => Navigator.pop(ctx, color),
                      customBorder: const CircleBorder(),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: _parseColor(color),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: conversationColor == color
                                ? Theme.of(ctx).colorScheme.primary
                                : Colors.transparent,
                            width: 3,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (picked != null) await setColor(picked);
  }

  Future<void> setColor(String color) async {
    final response = await chatActionsApi(
      'chat/actions/color',
      method: 'POST',
      body: {
        'conversation_id': widget.conversation['conversation_id'],
        'color': color,
      },
    );
    if (!mounted) return;
    if (response['statusCode'] == 200) {
      final data = response['body'] is Map ? response['body']['data'] : null;
      final saved = (data is Map && data['color'] is String)
          ? data['color'] as String
          : color;
      setState(() => conversationColor = saved.toLowerCase());
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(snackBarMessage(tr('Conversation colour updated')));
    } else {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(snackBarError(response['body']['message']));
    }
  }

  static Color _parseColor(String hex) {
    final value = int.parse(hex.replaceFirst('#', ''), radix: 16);
    return Color(0xFF000000 | value);
  }

  @override
  Widget build(BuildContext context) {
    final isGroup = isTrue(widget.conversation['multiple_recipients']);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        backgroundColor:
            conversationColor == null ? null : _parseColor(conversationColor!),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 30),
              // Profile section
              Center(
                child: Column(
                  children: [
                    if (isGroup &&
                        widget.conversation['picture_left'] != null &&
                        widget.conversation['picture_right'] != null)
                      ProfileAvatarsOverlapping(
                        leftImageUrl: widget.conversation['picture_left'],
                        rightImageUrl: widget.conversation['picture_right'],
                        radius: 40,
                      )
                    else
                      CircleAvatar(
                        radius: 60,
                        backgroundImage:
                            NetworkImage(widget.conversation['picture'] ?? ''),
                      ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            decodeHtmlEntities(widget.conversation['name']),
                            style: Theme.of(context).textTheme.titleLarge,
                            textAlign: TextAlign.center,
                          ),
                        ),
                        if (!isGroup &&
                            (isTrue(widget.conversation['user_verified']) ||
                                familyFlagOf(widget.conversation))) ...[
                          const SizedBox(width: 6),
                          VerifiedMarks(
                              verified:
                                  isTrue(widget.conversation['user_verified']),
                              family: familyFlagOf(widget.conversation),
                              size: 18),
                        ],
                      ],
                    ),
                    if (!isGroup && handle.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          '@$handle',
                          key: const ValueKey('chat_info_handle'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark
                                ? Colors.grey.shade400
                                : Colors.grey.shade600,
                          ),
                        ),
                      ),
                    if (!isGroup && biography.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
                        child: Text(
                          biography,
                          key: const ValueKey('chat_info_bio'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 14, height: 1.4),
                        ),
                      ),
                    if (!isGroup && countsLine.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          countsLine,
                          key: const ValueKey('chat_info_counts'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark
                                ? Colors.grey.shade400
                                : Colors.grey.shade600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 40),
              // Privacy section label
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 10),
                child: Text(
                  tr('Privacy'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                  ),
                ),
              ),
              // Privacy actions
              if (!isGroup)
                MenuTile(
                  onTab: isBlocking ? () {} : blockUser,
                  title: isBlocking ? tr('Blocking...') : tr('Block User'),
                  icon: Icon(
                    Icons.block_rounded,
                    size: 24,
                    color: isDark ? Colors.white : Colors.black,
                  ),
                ),
              if (isGroup)
                MenuTile(
                  onTab: isLeaving ? () {} : leaveGroup,
                  title: isLeaving ? tr('Leaving...') : tr('Leave Group'),
                  icon: Icon(
                    Icons.logout_rounded,
                    size: 24,
                    color: isDark ? Colors.white : Colors.black,
                  ),
                ),
              MenuTile(
                onTab: reportConversation,
                title: tr('Report Conversation'),
                icon: Icon(
                  Icons.report_outlined,
                  size: 24,
                  color: isDark ? Colors.white : Colors.black,
                ),
              ),
              MenuTile(
                onTab: pickColor,
                title: tr('Chat Colour'),
                icon: Icon(
                  Icons.palette_outlined,
                  size: 24,
                  color: isDark ? Colors.white : Colors.black,
                ),
              ),
              if (!isGroup)
                MenuTile(
                  onTab: isDeleting ? () {} : deleteChat,
                  title: isDeleting ? tr('Deleting...') : tr('Delete Chat'),
                  textColor: Colors.red,
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    size: 24,
                    color: Colors.red,
                  ),
                ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}
