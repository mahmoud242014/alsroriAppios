import 'dart:async';
import 'package:flutter/material.dart';

// Import Third Party Packages
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';

// Import App Files
import '../../common/themes.dart';
import '../../providers/chats_provider.dart';
import '../../utilities/functions.dart';
import '../../utilities/chat_live.dart';
import 'components/conversation_item.dart';
import 'components/new_message_modal.dart';

@RoutePage()
class ChatsScreen extends ConsumerStatefulWidget {
  static const routeName = 'chats';

  const ChatsScreen({super.key});

  @override
  ConsumerState<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends ConsumerState<ChatsScreen>
    with WidgetsBindingObserver {
  final scrollController = ScrollController();
  final refreshKey = GlobalKey<RefreshIndicatorState>();
  Timer? heartbeatTimer;
  var conversations = [];
  int offset = 0;
  bool isLoading = false;
  bool initialLoadDone = false;
  bool hasMore = true;
  bool isUpdating = false;
  bool _tickBusy = false;
  Duration _tickDelay = kChatListEvery;
  late final ChatLive _live = chatLive;

  // API Call: getConversations
  Future<void> getConversations({bool replace = false}) async {
    if (isLoading) return;
    setState(() {
      isLoading = true;
    });
    final response = await sendAPIRequest(
      'chat/conversations',
      queryParameters: {
        'offset': offset.toString(),
      },
    );
    if (!mounted) return;
    if (response['statusCode'] == 200) {
      if (response['body']['data'] is List && response['body']['data'].isNotEmpty) {
        setState(() {
          if (replace) conversations.clear();
          conversations.addAll(response['body']['data']);
          offset++;
          hasMore = isTrue(response['body']['has_more']);
        });
      } else {
        setState(() {
          hasMore = false;
        });
      }
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..removeCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(tr("There is something that went wrong!")),
            ),
          );
      }
    }
    if (mounted) {
      setState(() {
        isLoading = false;
        initialLoadDone = true;
      });
    }
  }

  // API Call: deleteConversation
  Future<void> deleteConversation(String conversationId) async {
    final response = await sendAPIRequest(
      'chat/conversation/$conversationId',
      method: 'DELETE',
    );
    if (response['statusCode'] == 200) {
      setState(() {
        conversations.removeWhere((c) => c['conversation_id'] == conversationId);
      });
    } else {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(tr("There is something that went wrong!")),
          ),
        );
    }
  }

  // API Call: leaveConversation
  Future<void> leaveConversation(String conversationId) async {
    final response = await sendAPIRequest(
      'chat/actions/leave',
      method: 'POST',
      body: {
        'conversation_id': conversationId,
      },
    );
    if (response['statusCode'] == 200) {
      setState(() {
        conversations.removeWhere((c) => c['conversation_id'] == conversationId);
      });
    } else {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(tr("There is something that went wrong!")),
          ),
        );
    }
  }

  // refreshConversations
  Future<void> refreshConversations() async {
    if (isUpdating || isLoading) return;
    setState(() {
      offset = 0;
      isUpdating = true;
    });
    await getConversations(replace: true);
    setState(() {
      isUpdating = false;
    });
  }

  /// The list's tick. Cheap rather than fast: it sends the newest message id and the unread count
  /// the list is already holding for every conversation, and merges back only the rows that moved,
  /// so a quiet second redraws nothing and a busy one redraws a row or two.
  static const Duration kChatListEvery = Duration(seconds: 1);

  void initHeartbeat() {
    _scheduleTick();
  }

  /// One tick at a time, at a wait the site's own answer decides. A throttled client backs off to
  /// 30s at most, and one clean answer puts it back on the second.
  void _scheduleTick() {
    heartbeatTimer?.cancel();
    heartbeatTimer = Timer(_tickDelay, () async {
      if (!mounted) return;
      await pollList();
      if (mounted) _scheduleTick();
    });
  }

  /// True while this tab is the one on screen. Polling a tab nobody is looking at is exactly the
  /// load that gets a client throttled, and it is not the same question as the app being in front.
  bool get _tabVisible {
    try {
      return AutoTabsRouter.of(context).activeIndex == 1;
    } catch (_) {
      return true;
    }
  }

  Future<void> pollList() async {
    if (_tickBusy || !mounted || conversations.isEmpty) return;
    if (!_tabVisible) return;
    _tickBusy = true;
    try {
      final newest = <String, String?>{};
      final unread = <String, int>{};
      for (final row in conversations) {
        if (row is! Map) continue;
        final id = '${row['conversation_id'] ?? ''}'.trim();
        if (id.isEmpty) continue;
        newest[id] = conversationMessageId(row);
        unread[id] = conversationUnread(row);
      }
      final result = await _live.list(newestIds: newest, unread: unread);
      _tickDelay = nextPollDelay(
          current: _tickDelay, base: kChatListEvery, status: result.status);
      if (!mounted || result.rows.isEmpty) return;
      if (mergeConversations(conversations, result.rows) > 0) setState(() {});
    } catch (_) {
      /* a tick the site did not answer is not something to show the person; the next one asks
         again */
    } finally {
      _tickBusy = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      /* coming back to the app is not a reason to hammer: a wait that was stretched by a throttle
         stays stretched until an answer clears it */
      _scheduleTick();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      heartbeatTimer?.cancel();
    }
  }

  // Scroll Listener
  void onScroll() {
    if (scrollController.position.pixels >= scrollController.position.maxScrollExtent - 200) {
      if (!isLoading && hasMore) {
        getConversations();
      }
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    getConversations();
    initHeartbeat();
    scrollController.addListener(onScroll);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
    scrollController.removeListener(onScroll);
    scrollController.dispose();
    heartbeatTimer?.cancel();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(chatsRefreshProvider, (_, __) => refreshConversations());
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: Row(
          children: [
            Text(context.tr("Chats")),
            if (isUpdating) SizedBox(width: 10),
            if (isUpdating) SpinKitFadingCube(color: xPrimaryColor, size: 10),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.add),
            onPressed: () {
              showModalBottomSheet(
                context: context,
                useSafeArea: true,
                useRootNavigator: true,
                isScrollControlled: true,
                builder: (context) {
                  return NewMessageModal();
                },
              );
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        key: refreshKey,
        onRefresh: refreshConversations,
        child: Builder(
          builder: (context) {
            if (!initialLoadDone) {
              return Center(child: CircularProgressIndicator());
            } else if (conversations.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  Padding(
                    padding: EdgeInsets.only(top: 100),
                    child: Center(
                      child: Text(tr("No conversations found")),
                    ),
                  ),
                ],
              );
            } else {
              return ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 96), /* clear the floating dock */
                controller: scrollController,
                itemCount: conversations.length + (isLoading && hasMore ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index < conversations.length) {
                    return ConversationItem(
                      conversation: conversations[index],
                      onDelete: deleteConversation,
                      onLeave: leaveConversation,
                    );
                  } else {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                },
              );
            }
          },
        ),
      ),
    );
  }
}
