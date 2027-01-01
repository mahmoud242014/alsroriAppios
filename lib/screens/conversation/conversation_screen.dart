import 'dart:async';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:flutter_svg/flutter_svg.dart';

// Import App Files
import '../../common/config.dart';
import '../../routes/router.gr.dart';
import '../../common/themes.dart';
import '../../providers/system_provider.dart';
import '../../providers/user_provider.dart';
import '../../utilities/chat_identity.dart';
import '../../utilities/functions.dart';
import '../../utilities/managed_pages.dart';
import '../../utilities/chat_live.dart';
import '../../utilities/chat_socket.dart';
import '../../utilities/presence.dart';
import 'reaction_action.dart';
import 'chat_reaction_state.dart' show applyChatReaction;
import '../../utilities/load_state.dart';
import '../../utilities/relative_time.dart';
import '../../widgets/error.dart';
import '../../widgets/family_badge.dart';
import '../../widgets/message_ticks.dart';
import '../../widgets/loading.dart';
import '../../widgets/page_identity_strip.dart';
import '../../widgets/profile_avatar.dart';
import '../../widgets/profile_avatars_overlapping.dart';
import '../../widgets/snackbar.dart';
import 'components/chat_message.dart';
import 'components/chat_composer.dart';
import 'call_flow_screen.dart' show startChatCall, callPeer;
import 'refresh_gate.dart';
import '../../utilities/voice_clips.dart';

/// A message is a repeat only when it has a valid id (non-empty, not "null") that is already in the
/// list. Messages with a missing/empty id are never collapsed; same text with different ids stays.
/// The drawn message with the highest id, which is what the poll advances from.
///
/// Never simply the last row: a reaction or a status write can reorder the list, and asking the
/// site past an id the thread never showed would skip messages for good.
Map<String, dynamic>? highestIdMessage(dynamic raw) {
  if (raw is! List || raw.isEmpty) return null;
  Map<String, dynamic>? best;
  int bestId = -1;
  for (final row in raw) {
    if (row is! Map) continue;
    final id = int.tryParse('${row['message_id'] ?? ''}'.trim());
    if (id == null) {
      best ??= Map<String, dynamic>.from(row);
      continue;
    }
    if (id > bestId) {
      bestId = id;
      best = Map<String, dynamic>.from(row);
    }
  }
  return best;
}

bool chatHasMessage(List messages, dynamic m) {
  if (m is! Map) return false;
  final raw = m['message_id'];
  final id = raw == null ? '' : '$raw'.trim();
  if (id.isEmpty || id == 'null') return false;
  return messages.any((x) => x is Map && x['message_id'] != null && '${x['message_id']}'.trim() == id);
}

@RoutePage()

/// How often an open thread asks the site for what changed. The site's chat poll runs at 0.7s
/// against an endpoint that takes the highest message id and returns only what is newer, so the
/// app asks on the same tick: new messages, typing and read state all land without a refresh.
const Duration kChatPollEvery = Duration(milliseconds: 700);

/// Test seam for the two reads this screen makes (conversation load and the guarded poll).
typedef ChatScreenApi = Future<Map<String, dynamic>> Function(String endpoint,
    {Map<String, dynamic>? queryParameters});
@visibleForTesting
DateTime Function()? chatRefreshClock;
@visibleForTesting
ChatScreenApi chatScreenApi = (endpoint, {queryParameters}) =>
    sendAPIRequest(endpoint, queryParameters: queryParameters);

class ConversationScreen extends ConsumerStatefulWidget {
  static const routeName = '/conversation';

  final String? conversationId;
  final String? userId;
  final Map<String, dynamic>? user;

  const ConversationScreen({
    super.key,
    this.conversationId,
    this.userId,
    this.user,
  });

  @override
  ConsumerState<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends ConsumerState<ConversationScreen>
    with WidgetsBindingObserver {
  late final ChatRefreshGate _refreshGate =
      ChatRefreshGate(action: () => chatHeartbeat(), clock: chatRefreshClock);
  final scrollController = ScrollController();
  Timer? heartbeatTimer;
  /* the socket, when one is connected: it says "look now" and the poll still owns the
     truth, so a push can never invent a message the site's own row does not have */
  StreamSubscription<ChatPushEvent>? _pushSub;
  Duration _pollDelay = kChatPollEvery;
  Timer? receiptsTimer;
  bool receiptsBusy = false;
  Map<String, dynamic> conversation = {};

  /// Who a transfer from this conversation would go to, or null when the app cannot
  /// name exactly one person: a group, or a conversation with no user id. The money
  /// control stays hidden then instead of paying the wrong person.
  Map<String, dynamic>? get _moneyRecipient {
    if (isTrue(conversation['multiple_recipients'])) return null;
    final u = widget.user;
    final id = u?['user_id'] ?? conversation['user_id'] ?? widget.userId;
    if (id == null || '\$id'.trim().isEmpty) return null;
    final handle = u?['user_name'] ?? conversation['user_name'] ?? '';
    final name = u?['user_fullname'] ?? conversation['name'] ?? '';
    return {
      'user_id': id,
      'user_name': handle,
      'user_fullname': name,
    };
  }

  /// What he just sent, drawn before the server answers. The server's own
  /// message replaces the row when it arrives.
  final List<Map<String, dynamic>> _pending = [];
  bool isRecipientsTyping = false;
  String isRecipientsTypingName = '';
  bool isRecipientsSeen = false;
  String isRecipientsSeenName = '';
  LoadState loadState = LoadState.loading;
  int offset = 1;
  bool isLoading = false;
  bool hasMore = true;

  /// The page whose inbox this thread belongs to, when it is a page's conversation. The site keeps
  /// a page's messages on the page's own routes, so the thread is read and written there.
  String get _pageId => '${widget.user?['page_id'] ?? ''}'.trim();
  bool get _pageConversation => _pageId.isNotEmpty;

  /// The page the person is writing to, when this thread is theirs with a page. It is the mirror
  /// of [_pageId]: that one is the page speaking, this one is the person writing to it.
  String get _pagePeerId => '${widget.user?['page_peer_id'] ?? ''}'.trim();
  bool get _pagePeerThread => _pagePeerId.isNotEmpty;

  /// A page's thread, read into the shape the screen already draws: the peer's name and picture
  /// come from the row that opened it, the messages from the page's own route.
  Map<String, dynamic> _pageConversationFrom(List messages, bool hasMore) {
    final memberName = '${widget.user?['user_fullname'] ?? ''}'.trim();
    final pageName = '${widget.user?['page_name'] ?? ''}'.trim();
    /* `chat/page/messages` carries who wrote each row (user_id, is_page) but no name on either
       side, so every bubble fell back to a generic word. The thread knows both names already: the
       member from the row that opened it, the page from the same row or from the active identity. */
    final rows = pageMessagesWithNames(messages,
        memberName: memberName, pageName: pageName);
    return {
      'conversation_id': widget.conversationId,
      'user_id': widget.user?['user_id'],
      'name': memberName,
      'user_fullname': memberName,
      'picture': '${widget.user?['user_picture'] ?? ''}',
      'page_id': _pageId,
      /* a page's thread is between the page and one member */
      'multiple_recipients': false,
      /* newest first from the page route, oldest first for the screen: see pageThreadFromApi */
      'messages': rows.reversed.toList(),
      'has_more': hasMore,
    };
  }

  // API Call: getConversation
  Future<void> getConversation() async {
    final $user = ref.read(userProvider);
    try {
      if (_pagePeerThread) {
        final peerResponse = await chatScreenApi(
          'chat/page/thread',
          queryParameters: {'page_id': _pagePeerId, 'offset': '0'},
        );
        if (peerResponse['statusCode'] == 200) {
          final body = peerResponse['body'];
          final data = body is Map ? body['data'] : null;
          setState(() {
            /* no conversation yet is a new thread, not a failure: the first word creates it */
            conversation = pageThreadFromApi(
                data,
                ManagedPage(
                  id: _pagePeerId,
                  name: '${widget.user?['user_fullname'] ?? ''}',
                  picture: '${widget.user?['user_picture'] ?? ''}',
                ));
            hasMore = isTrue(conversation['has_more']);
            loadState = LoadState.loaded;
          });
        } else {
          setState(() => loadState = LoadState.error);
        }
        return;
      }
      if (_pageConversation) {
        final pageResponse = await chatScreenApi(
          'chat/page/messages',
          queryParameters: {
            'page_id': _pageId,
            'conversation_id': widget.conversationId,
            'offset': '0',
          },
        );
        if (pageResponse['statusCode'] == 200) {
          final body = pageResponse['body'];
          final data = body is Map ? body['data'] : null;
          final messages = data is List ? data : const [];
          setState(() {
            conversation = _pageConversationFrom(messages, isTrue(body is Map ? body['has_more'] : false));
            hasMore = isTrue(conversation['has_more']);
            loadState = LoadState.loaded;
          });
        } else {
          setState(() => loadState = LoadState.error);
        }
        return;
      }
      final response = await chatScreenApi(
        'chat/conversation',
        queryParameters: {
          'user_id': widget.userId,
          'conversation_id': widget.conversationId,
        },
      );
      if (response['statusCode'] == 200) {
        if (response['body']['data'] is Map &&
            response['body']['data'].isNotEmpty) {
          setState(() {
            conversation = response['body']['data'];
            hasMore = isTrue(conversation['has_more']);
            if (conversation['seen_name_list'] != null &&
                lastMessage?['user_id'] == $user['user_id']) {
              isRecipientsSeen = true;
              isRecipientsSeenName = conversation['seen_name_list'];
            }
            loadState = LoadState.loaded;
          });
          markDelivered();
        } else {
          setState(() {
            loadState = LoadState.loaded;
          });
          markDelivered();
        }
      } else {
        setState(() {
          loadState = LoadState.error;
        });
      }
    } catch (e) {
      setState(() {
        loadState = LoadState.error;
      });
    }
  }

  // API Call: getMessages
  Future<void> getMessages() async {
    if (isLoading) return;
    if (conversation.isEmpty) return;
    setState(() {
      isLoading = true;
    });
    final response = await sendAPIRequest(
      _pagePeerThread
          ? 'chat/page/thread'
          : _pageConversation
              ? 'chat/page/messages'
              : 'chat/messages',
      queryParameters: {
        if (_pagePeerThread) 'page_id': _pagePeerId,
        if (_pageConversation) 'page_id': _pageId,
        'conversation_id': widget.conversationId,
        'offset': offset.toString(),
      },
    );
    if (response['statusCode'] == 200) {
      if (response['body']['data'] is Map &&
          response['body']['data'].isNotEmpty) {
        final rawMessages = response['body']['data']['messages'] ?? [];
        /* the page routes answer newest first; this list is oldest first */
        final newMessages =
            (_pageConversation || _pagePeerThread) && rawMessages is List
                ? rawMessages.reversed.toList()
                : rawMessages;
        if (newMessages.isNotEmpty) {
          setState(() {
            conversation['messages'].insertAll(0, newMessages);
            offset++;
            hasMore = isTrue(response['body']['data']['has_more']);
          });
        } else {
          setState(() {
            hasMore = false;
          });
        }
      }
    } else {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(tr("There is something that went wrong!")),
          ),
        );
    }
    setState(() {
      isLoading = false;
    });
  }

  // API Call: chatHeartbeat
  bool _heartbeatBusy = false;
  Future<void> chatHeartbeat() async {
    if (conversation.isEmpty || _heartbeatBusy) return;
    _heartbeatBusy = true;
    try {
      await _chatHeartbeat();
    } finally {
      _heartbeatBusy = false;
    }
  }

  /// Join the thread on the realtime socket, when one is connected, and turn its events
  /// into an immediate look at the thread. The poll is not removed: a message relayed
  /// while this phone was asleep never reaches the socket, so the tick stays as the
  /// backstop and the socket only removes the wait.
  void _startPush() {
    final push = chatPush;
    if (push == null) return;
    final cid = '${conversation['conversation_id'] ?? ''}';
    if (cid.isEmpty) return;
    push.open();
    push.join(cid);
    _pushSub = push.events.listen((event) {
      if (event.conversationId.isNotEmpty && event.conversationId != cid) return;
      if (event.kind == ChatPushKind.presence) return;
      _refreshGate.request(minGap: Duration.zero);
    });
  }

  void _stopPush() {
    _pushSub?.cancel();
    _pushSub = null;
    final push = chatPush;
    final cid = '${conversation['conversation_id'] ?? ''}';
    if (push != null && cid.isNotEmpty) push.leave(cid);
  }

  Future<void> _chatHeartbeat() async {
    if (conversation.isEmpty) return;
    final $user = ref.read(userProvider);
    try {
      final newest = lastMessage;
      if (newest == null) return;
      /* through the live seam, so the realtime client can replace the poll without this screen
         knowing */
      final live = PollingChatLive(
          api: (endpoint, {queryParameters}) =>
              chatScreenApi(endpoint, queryParameters: queryParameters));
      final result = await live.thread(
        conversationId: '${conversation['conversation_id']}',
        lastMessageId: '${newest['message_id']}',
      );
      /* a throttle stretches the wait instead of hammering the site; a clean answer resets it */
      if (result.throttled) {
        _pollDelay = nextPollDelay(
            current: _pollDelay, base: kChatPollEvery, status: result.status);
      } else if (result.ok) {
        _pollDelay = kChatPollEvery;
      }
      final data = result.data;
      {
        if (data.isNotEmpty) {
          final newMessages = data['messages'] ?? [];
          final typingNameList = data['typing_name_list'] ?? '';
          final seenNameList = data['seen_name_list'] ?? '';
          final userIsOnline = data['user_is_online'];
          final userLastSeen = data['user_last_seen'];
          setState(() {
            /* check for a new messages for this conversation */
            if (newMessages.isNotEmpty) {
              // a poll that was in flight while a send appended its message can repeat it
              for (final m in newMessages) {
                if (m is Map && !chatHasMessage(conversation['messages'], m)) conversation['messages'].add(m);
              }
              /* tell the other side how far this thread has been read, so its ticks move
                 without it asking: the site's own read receipt, carried on the socket */
              final newest = lastMessage;
              final id = newest == null ? 0 : int.tryParse('${newest['message_id']}') ?? 0;
              if (id > 0) {
                chatPush?.read('${conversation['conversation_id']}', id);
              }
            }
            /* check single user's chat status (online|offline) */
            /* presence is the site's own user_is_online flag (utilities/presence.dart), carried on
               every poll of this conversation; the last seen still moves with it so a surface that
               has no flag can fall back to the real time he was last here */
            if (!isTrue(conversation['multiple_recipients'])) {
              if (userIsOnline != null) {
                conversation['user_is_online'] = userIsOnline;
              }
              if (userLastSeen != null) {
                conversation['user_last_seen'] = userLastSeen;
              }
            }
            /* check for typing status */
            if (typingNameList != '') {
              isRecipientsTyping = true;
              isRecipientsTypingName = typingNameList;
            } else {
              isRecipientsTyping = false;
              isRecipientsTypingName = '';
            }
            /* check for seen status */
            if (seenNameList != '' &&
                lastMessage?['user_id'] == $user['user_id']) {
              isRecipientsSeen = true;
              isRecipientsSeenName = seenNameList;
            } else {
              isRecipientsSeen = false;
              isRecipientsSeenName = '';
            }
            updateSeenStatus();
          });
        }
      }
    } catch (e) {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(tr("There is something that went wrong!")),
          ),
        );
    }
  }

  // API Call: updateSeenStatus
  Future<void> updateSeenStatus() async {
    final $system = ref.read(systemProvider);
    if (!isTrue($system['chat_seen_enabled'])) return;
    if (conversation.isEmpty) return;
    try {
      if (_pageConversation) {
        /* a page's conversation is marked read on the page's own route, by the page */
        await sendAPIRequest('chat/page/seen',
            method: 'POST',
            body: {'page_id': _pageId, 'conversation_id': conversation['conversation_id']});
        return;
      }
      await sendAPIRequest(
        'chat/actions/seen',
        method: 'POST',
        /* the contract takes a list of conversation ids */
        body: {
          'ids': [conversation['conversation_id']],
        },
      );
    } catch (e) {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(tr("There is something that went wrong!")),
          ),
        );
    }
  }

  /// Newest message, or null when the conversation has none yet (a brand-new chat, or every
  /// message deleted). Reading `.last` directly on an empty list threw and took the screen down.
  Map<String, dynamic>? get lastMessage =>
      highestIdMessage(conversation['messages']);

  // API Call: deleteMessage
  Future<void> deleteMessage(String messageId) async {
    final response = await sendAPIRequest(
      'chat/message/$messageId',
      method: 'DELETE',
    );
    if (!mounted) return;
    if (response['statusCode'] == 200) {
      setState(() {
        conversation['messages']
            .removeWhere((message) => message['message_id'] == messageId);
      });
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          snackBarMessage(tr("Message deleted")),
        );
    } else {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          snackBarError(response['body']['message']),
        );
    }
  }

  // copy message
  void copyMessage(String message) {
    Clipboard.setData(ClipboardData(text: message));
    showMessageOverlay(context, tr("Copied"));
  }

  // API Call: react message
  Future<void> reactMessage(
      String messageId, Map<String, dynamic> reaction) async {
    int messageIndex = conversation['messages']
        .indexWhere((message) => message['message_id'] == messageId);
    String reactionType = reaction['reaction'];
    if (messageIndex != -1) {
      var message = conversation['messages'][messageIndex];
      var action = reactionActionFor(
        iReact: message['i_react'] == true,
        iReaction: message['i_reaction'] is String ? message['i_reaction'] as String : null,
        reaction: reactionType,
      );
      final response = await sendAPIRequest(
        'chat/reactions/react',
        method: 'POST',
        body: {
          'do': action,
          'message_id': messageId,
          'reaction': reactionType,
        },
      );
      if (response['statusCode'] == 200) {
        /* the counts and the person's own reaction, applied once. Every type is
           read through the payload's own columns, so a type it never counted
           updates cleanly instead of throwing in the middle of the write. */
        setState(() {
          conversation['messages'][messageIndex] = applyChatReaction(
              Map<String, dynamic>.from(message as Map), reactionType);
        });
      } else {
        ScaffoldMessenger.of(context)
          ..removeCurrentSnackBar()
          ..showSnackBar(
            snackBarError(response['body']['message']),
          );
      }
    }
  }

  // Heartbeat: initHeartbeat
  void initHeartbeat() {
    heartbeatTimer?.cancel();
    _schedulePoll();
  }

  /// One tick at a time, so a slow answer can never overlap the next tick, and the wait follows
  /// the site's own answer through [_pollDelay].
  void _schedulePoll() {
    heartbeatTimer?.cancel();
    heartbeatTimer = Timer(_pollDelay, () async {
      if (!mounted) return;
      await chatHeartbeat();
      if (mounted) _schedulePoll();
    });
  }

  /// Tells the site this phone has the thread, for a thread opened without a fetch (a push, or a
  /// thread already in memory). The site's own rule is that fetching marks delivered; this covers
  /// the case where nothing was fetched. Safe to repeat: the site keeps a per-recipient watermark.
  Future<void> markDelivered() async {
    final id = conversation['conversation_id'];
    if (id == null || _pageConversation) return;
    try {
      await sendAPIRequest('chat/actions/delivered',
          method: 'POST', body: {'conversation_id': id});
    } catch (_) {
      /* a receipt the site did not take is not something to show the person */
    }
  }

  // Receipts: the status of my own messages, and how many people have each one.
  /* The app has no socket, so the site is asked while the thread is open. The site's own rule
     decides the tick: read when every recipient has read, delivered when every recipient has it. */
  void initReceipts() {
    receiptsTimer?.cancel();
    receiptsTimer = Timer.periodic(kChatReceiptsEvery, (_) => refreshReceipts());
  }

  Future<void> refreshReceipts() async {
    if (receiptsBusy || !mounted) return;
    final id = conversation['conversation_id'];
    if (id == null) return;
    receiptsBusy = true;
    try {
      final response = await chatScreenApi(
        'chat/receipts',
        queryParameters: {'conversation_id': id},
      );
      if (response['statusCode'] == 200 && mounted) applyReceipts(response);
    } catch (_) {
      /* a receipt that does not arrive is not something to show the person: the ticks stay where
         they were and the next poll asks again */
    } finally {
      receiptsBusy = false;
    }
  }

  /// Merges a receipts answer into the thread. Status only advances, so a late answer can never
  /// take a blue tick back to grey.
  void applyReceipts(Map<String, dynamic> response) {
    final data = response['body'] is Map ? response['body']['data'] : null;
    final rows = data is Map ? data['messages'] : null;
    final messages = conversation['messages'];
    if (rows is! Map || messages is! List) return;
    var changed = false;
    for (final m in messages) {
      if (m is! Map) continue;
      final row = rows['${m['message_id']}'];
      if (row is! Map) continue;
      if (applyReceiptRow(m, row)) changed = true;
    }
    if (changed) setState(() {});
  }

  // Scroll Listener
  void onScroll() {
    if ((scrollController.position.maxScrollExtent -
            scrollController.position.pixels) <=
        50) {
      if (!isLoading && hasMore) {
        getMessages();
      }
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    getConversation();
    initHeartbeat();
    initReceipts();
    _startPush();
    scrollController.addListener(onScroll);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _refreshGate.request();
      /* the poll is 0.7s: nothing should run it while the phone is in a pocket */
      if (heartbeatTimer == null || !heartbeatTimer!.isActive) {
        chatHeartbeat();
        initHeartbeat();
      }
      _startPush();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _stopPush();
      heartbeatTimer?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshGate.dispose();
    _stopPush();
    super.dispose();
    heartbeatTimer?.cancel();
    receiptsTimer?.cancel();
    scrollController.removeListener(onScroll);
    scrollController.dispose();
    VoiceClips.disposeAll();
  }

  /// The header's handset and camera. Both go through the site first: it decides whether the call
  /// is allowed at all (busy, balance, switches) and hands back the room and the token.
  Future<void> _startCall(bool video) async {
    /* the same resolution the money control uses, so the call screen names the same person a
       transfer would: the chat carries the peer's name as `name`, not as `user_fullname` */
    final peer = callPeer(conversation: conversation, user: widget.user, fallbackId: widget.userId);
    if (peer.id.isEmpty) return;
    /* the tick the chat already shows, so the call screen shows the same one */
    final verified = isTrue(conversation['user_verified']) || isTrue(widget.user?['user_verified']);
    await startChatCall(
      context,
      peerUserId: peer.id,
      peerName: peer.name,
      peerAvatar: peer.avatar,
      selfUid: '${ref.read(userProvider)['user_id'] ?? ''}',
      video: video,
      peerVerified: verified,
    );
  }

  @override
  Widget build(BuildContext context) {
    final $system = ref.read(systemProvider);
    final $user = ref.read(userProvider);
    switch (loadState) {
      case LoadState.loading:
        return Loading();
      case LoadState.error:
        return Error(
          callback: () {
            setState(() {
              loadState = LoadState.loading;
            });
            getConversation();
          },
        );
      case LoadState.loaded:
        return Scaffold(
          appBar: AppBar(
            title: GestureDetector(
              onTap: conversation.isNotEmpty
                  ? () => context.router.push(
                        ConversationInfoRoute(
                          conversation: {
                            ...conversation,
                            if (widget.userId != null &&
                                conversation['user_id'] == null)
                              'user_id': widget.userId,
                          },
                        ),
                      )
                  : null,
              child: (conversation.isEmpty)
                  ? Row(
                      children: [
                        ProfileAvatar(
                          imageUrl: widget.user!['user_picture']!,
                          isOnline: isOnlineNow(widget.user!),
                        ),
                        SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    decodeHtmlEntities(
                                        widget.user!['user_fullname']),
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                /* the family badge and the blue tick, beside the name, the
                                   way the site draws them */
                                if (isTrue(widget.user!['user_verified']) ||
                                    familyFlagOf(widget.user!)) ...[
                                  const SizedBox(width: 4),
                                  VerifiedMarks(
                                      verified: isTrue(
                                          widget.user!['user_verified']),
                                      family: familyFlagOf(widget.user!),
                                      size: 15),
                                ],
                              ],
                            ),
                            Text(
                              (isOnlineNow(widget.user!))
                                  ? context.tr("Online")
                                  : ('${widget.user!['user_last_seen'] ?? ''}'.isEmpty
                                      ? '' /* opened from a profile that has no last-seen: show nothing, not a made-up time */
                                      : relativeTime(context, convertedTime(
                                              widget.user!['user_last_seen']))),
                              style: TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.normal),
                            ),
                          ],
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        (isTrue(conversation['multiple_recipients']) &&
                                conversation['picture_left'] != null &&
                                conversation['picture_right'] != null)
                            ? ProfileAvatarsOverlapping(
                                leftImageUrl: conversation['picture_left'],
                                rightImageUrl: conversation['picture_right'],
                              )
                            : ProfileAvatar(
                                imageUrl: conversation['picture']!,
                                isOnline: isOnlineNow(conversation),
                              ),
                        SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    '${conversation['name'] ?? ''}',
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                /* a group has no single person to mark, so the marks only
                                   appear on a one-to-one conversation */
                                if (!isTrue(conversation['multiple_recipients']) &&
                                    (isTrue(conversation['user_verified']) ||
                                        familyFlagOf(conversation))) ...[
                                  const SizedBox(width: 4),
                                  VerifiedMarks(
                                      verified:
                                          isTrue(conversation['user_verified']),
                                      family: familyFlagOf(conversation),
                                      size: 15),
                                ],
                              ],
                            ),
                            (!isTrue(conversation['multiple_recipients']))
                                ? Text(
                                    (isOnlineNow(conversation))
                                        ? context.tr("Online")
                                        : ('${conversation['user_last_seen'] ?? ''}'.isEmpty
                                            ? '' /* no last-seen from the server: show nothing */
                                            : relativeTime(context, convertedTime(
                                                    conversation['user_last_seen']))),
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.normal),
                                  )
                                : SizedBox(width: 0),
                          ],
                        ),
                      ],
                    ),
            ),
            actions: [
              if ((conversation.isNotEmpty &&
                      !isTrue(conversation['multiple_recipients'])) ||
                  widget.user != null) ...[
                if (audioVideoCallEnabled &&
                    isTrue($system['audio_call_enabled']) &&
                    isTrue($user['can_start_audio_call']))
                  IconButton(
                    key: const Key('chat_call_voice'),
                    tooltip: tr('Voice call'),
                    onPressed: () => _startCall(false),
                    icon: SvgPicture.asset(
                      "assets/images/icons/chat/call_audio.svg",
                      width: 24,
                      height: 24,
                      colorFilter:
                          ColorFilter.mode(xPrimaryColor, BlendMode.srcIn),
                    ),
                  ),
                if (audioVideoCallEnabled &&
                    isTrue($system['video_call_enabled']) &&
                    isTrue($user['can_start_video_call']))
                  IconButton(
                    key: const Key('chat_call_video'),
                    tooltip: tr('Video call'),
                    onPressed: () => _startCall(true),
                    icon: SvgPicture.asset(
                      "assets/images/icons/chat/call_video.svg",
                      width: 24,
                      height: 24,
                      colorFilter:
                          ColorFilter.mode(xPrimaryColor, BlendMode.srcIn),
                    ),
                  ),
              ],
            ],
          ),
          body: Column(
            children: [
              /* written as a page: the conversation says so at the top, with the page's own picture
                 and the way back to the person, the same two sentences the site puts there */
              PageIdentityStrip(
                stripKey: 'chat_page_strip',
                textKey: 'chat_page_strip_text',
                backKey: 'chat_back_to_me',
                showAvatar: true,
                dense: true,
                margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              ),
              // Messages
              Expanded(
                child: (conversation.isEmpty && _pending.isEmpty)
                    ? ListView.builder(
                        reverse: true,
                        itemCount: 0,
                        itemBuilder: (context, index) {
                          return SizedBox(width: 0);
                        },
                      )
                    : ListView.builder(
                        controller: scrollController,
                        padding: EdgeInsets.only(bottom: 20),
                        reverse: true,
                        itemCount: conversation['messages'].length +
                            _pending.length +
                            (isLoading && hasMore ? 1 : 0),
                        itemBuilder: (context, index) {
                          /* What he just sent, drawn before the server answers:
                             newest first, so it sits at the bottom of the thread. */
                          if (index < _pending.length) {
                            final pending = _pending[_pending.length - 1 - index];
                            return ChatMessage(
                              showSenderName: _pageConversation || _pagePeerThread,
                              /* an id is a key, not a fact about its type: the site answers ints on
                                 some routes and strings on others, and casting threw the whole list */
                              key: ValueKey<String>('${pending['message_id']}'),
                              message: pending,
                              isCurrentUser: true,
                              isMultipleRecipients: false,
                              recipientSeen: isRecipientsSeen,
                              onReact: (_) {},
                            );
                          }
                          if (index ==
                              _pending.length + conversation['messages'].length) {
                            return Center(
                              child: Padding(
                                padding: const EdgeInsets.all(8.0),
                                child: CircularProgressIndicator(),
                              ),
                            );
                          }
                          final message = conversation['messages'][
                              conversation['messages'].length -
                                  1 -
                                  (index - _pending.length)];
                          return ChatMessage(
                            /* the page's inbox names both sides: its member and itself */
                            showSenderName: _pageConversation || _pagePeerThread,
                            key: ValueKey<String>('${message['message_id']}'),
                            message: message,
                            /* whose bubble sits on whose side is decided by who is reading:
                               a member's thread puts the page's words on the left, the page's own
                               inbox puts them on the right. The page row's user_id is the admin who
                               wrote it, so it cannot decide this on its own. */
                            isCurrentUser: _pagePeerThread
                                ? !messageIsFromPage(message)
                                : _pageConversation
                                    ? messageIsFromPage(message)
                                    : message['user_id'] == $user['user_id'],
                            /* a thread with no answer to "is this a group" is one-to-one: reading
                               it as a bool straight off the map threw when the key was missing */
                            isMultipleRecipients:
                                isTrue(conversation['multiple_recipients']),
                            recipientSeen: isRecipientsSeen,
                            onCall: _startCall,
                            onReact: reactMessage,
                            onCopy: copyMessage,
                            onDelete: deleteMessage,
                          );
                        },
                      ),
              ),
              // Seen Status
              if (isRecipientsSeen)
                Padding(
                  padding:
                      const EdgeInsets.only(bottom: 10, left: 10, right: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      SvgPicture.asset(
                        "assets/images/icons/chat/seen.svg",
                        width: 16,
                        height: 16,
                        colorFilter:
                            ColorFilter.mode(xPrimaryColor, BlendMode.srcIn),
                      ),
                      SizedBox(width: 5),
                      Text(context.tr("Seen by"),
                          style: TextStyle(fontSize: 12)),
                      SizedBox(width: 5),
                      Text(isRecipientsSeenName),
                    ],
                  ),
                ),
              // Typing Indicator
              if (isRecipientsTyping)
                Row(
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding:
                            EdgeInsets.symmetric(horizontal: 15, vertical: 5),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 10, vertical: 10),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.all(Radius.circular(40)),
                          ),
                          child: IntrinsicWidth(
                            child: SpinKitThreeBounce(
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                              size: 16,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Text(
                      isRecipientsTypingName,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(width: 5),
                    Text(context.tr("typing")),
                  ],
                ),
              // Chat Composer
              ChatComposer(
                pagePeerId: _pagePeerId,
                conversationId: widget.conversationId,
                conversation: conversation as Map<String, dynamic>?,
                user: widget.user,
                moneyRecipient: _moneyRecipient,
                onCheckDelivery: chatHeartbeat,
                onPendingMessage: (message) {
                  if (!mounted) return;
                  setState(() => _pending.add(message));
                },
                onPendingResolved: (localId, real) {
                  if (!mounted) return;
                  setState(() => _pending
                      .removeWhere((p) => p['message_id'] == localId));
                },
                onNewMessage: (data) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _refreshGate.request();
                  });
                  if (conversation.isEmpty) {
                    setState(() {
                      conversation = data;
                      conversation['messages'] = [];
                      conversation['messages'].add(data['last_message']);
                      isRecipientsSeen = false;
                      isRecipientsSeenName = '';
                    });
                  } else {
                    setState(() {
                      if (!chatHasMessage(conversation['messages'], data['last_message'])) {
                        conversation['messages'].add(data['last_message']);
                      }
                      isRecipientsSeen = false;
                      isRecipientsSeenName = '';
                    });
                  }
                },
              ),
            ],
          ),
        );
    }
  }
}
