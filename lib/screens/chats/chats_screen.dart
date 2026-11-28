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
import '../../providers/system_provider.dart';
import '../../utilities/functions.dart';
import 'components/conversation_item.dart';
import 'components/new_message_modal.dart';

@RoutePage()
class ChatsScreen extends ConsumerStatefulWidget {
  static const routeName = 'chats';

  const ChatsScreen({super.key});

  @override
  ConsumerState<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends ConsumerState<ChatsScreen> {
  final scrollController = ScrollController();
  final refreshKey = GlobalKey<RefreshIndicatorState>();
  Timer? heartbeatTimer;
  var conversations = [];
  int offset = 0;
  bool isLoading = false;
  bool initialLoadDone = false;
  bool hasMore = true;
  bool isUpdating = false;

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

  // Heartbeat: initHeartbeat
  void initHeartbeat() {
    final $system = ref.read(systemProvider);
    final heartbeatSeconds = ($system['chat_heartbeat'] != null) ? int.parse($system['chat_heartbeat']) : 5;
    heartbeatTimer = Timer.periodic(Duration(seconds: heartbeatSeconds), (timer) {
      if (mounted) {
        refreshConversations();
      } else {
        timer.cancel();
      }
    });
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
    getConversations();
    initHeartbeat();
    scrollController.addListener(onScroll);
  }

  @override
  void dispose() {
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
