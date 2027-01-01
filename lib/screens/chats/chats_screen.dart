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
import '../../providers/identity_provider.dart';
import '../../utilities/chat_identity.dart';
import '../../utilities/managed_pages.dart';
import '../../utilities/functions.dart';
import '../../utilities/chat_live.dart';
import '../../widgets/empty_state.dart';
import 'components/conversation_item.dart';
import 'components/new_message_modal.dart';

/// A conversation belongs to the page only when its row says so. A row that names no page is the
/// person's, never a guess at whose it might be.
@RoutePage()
class ChatsScreen extends ConsumerStatefulWidget {
  static const routeName = 'chats';

  /// Rows handed to the screen instead of the site's list, for a render that has to show the tabs
  /// with real conversations in them. Production passes nothing.
  final List<Map<String, dynamic>>? initialConversations;

  /// Rows handed in as the page's own inbox, for the same reason. Production passes nothing.
  final List<Map<String, dynamic>>? initialPageConversations;

  const ChatsScreen({super.key, this.initialConversations, this.initialPageConversations});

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

  /// Which list the screen is showing while a page is active: the page's own conversations, or the
  /// person's. A page's mail is not the person's mail, and mixing them in one list is how a page's
  /// answer ends up read as the admin's.
  String _tab = 'page';

  /// The page's own inbox, as `GET /chat/page/conversations` answers it. It is a separate list from
  /// the person's: the site never puts a page's conversations in `chat/conversations`, so the page's
  /// list is fetched from the page's own route and kept apart.
  final List<dynamic> pageConversations = [];
  int pageOffset = 0;
  bool pageHasMore = true;
  bool pageLoading = false;
  String _loadedPageId = '';

  Future<void> getPageConversations(ManagedPage page, {bool replace = false}) async {
    if (pageLoading) return;
    setState(() => pageLoading = true);
    final response = await sendAPIRequest('chat/page/conversations',
        queryParameters: {'page_id': page.id, 'offset': pageOffset.toString()});
    if (!mounted) return;
    if (response['statusCode'] == 200) {
      final body = response['body'];
      final data = body is Map ? body['data'] : null;
      setState(() {
        if (replace) pageConversations.clear();
        if (data is List) {
          pageConversations
              .addAll(data.whereType<Map>().map((r) => conversationRowFromPageApi(r, page)));
          pageOffset++;
          pageHasMore = isTrue(body['has_more']);
        } else {
          pageHasMore = false;
        }
        pageLoading = false;
      });
    } else {
      setState(() => pageLoading = false);
    }
  }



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
      final page = ref.read(activeIdentityProvider);
      if (page != null && _tab == 'page') {
        if (!pageLoading && pageHasMore) getPageConversations(page);
        return;
      }
      if (!isLoading && hasMore) {
        getConversations();
      }
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final seededPage = widget.initialPageConversations;
    if (seededPage != null) {
      /* a page already in use, with its own inbox handed in: the screen draws it without asking
         the site, so a render shows the rows rather than an empty list */
      final page = ref.read(activeIdentityProvider);
      if (page != null) {
        pageConversations.addAll(
            seededPage.whereType<Map>().map((r) => conversationRowFromPageApi(r, page)));
        _loadedPageId = page.id;
      }
    }
    final seeded = widget.initialConversations;
    if (seeded != null) {
      conversations.addAll(seeded);
      initialLoadDone = true;
      hasMore = false;
    } else {
      getConversations();
      initHeartbeat();
    }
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
    final page = ref.watch(activeIdentityProvider);
    /* the page's own inbox is read from the page's own route the first time the screen draws with
       that page active, and again when the page changes */
    if (page != null && _loadedPageId != page.id) {
      _loadedPageId = page.id;
      pageOffset = 0;
      pageHasMore = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) getPageConversations(page, replace: true);
      });
    }
    /* a page's conversations, or the person's: while a page is active the list is the page's until
       he says otherwise, because that is the inbox he opened the app for */
    /* with no page active the page tab has nothing of its own: showing the person's conversations
       there put the account's inbox under the page's heading */
    /* no page speaking: there is no page inbox to open on, so the person's list is the one the
       screen starts on. Reading the page tab here showed "No conversations found" to a member
       who has conversations, because the tab started on a list that cannot exist without a page. */
    final tab = page == null ? 'all' : _tab;
    final rows = page == null
        ? conversations
        : (tab == 'page' ? pageConversations : conversations);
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
        bottom: page == null
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(52),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: SegmentedButton<String>(
                    key: const Key('chats_page_tabs'),
                    showSelectedIcon: false,
                    style: const ButtonStyle(visualDensity: VisualDensity.compact),
                    segments: [
                      ButtonSegment(
                          value: 'page',
                          label: Text(tr('Page messages'), key: const Key('chats_tab_page'))),
                      ButtonSegment(
                          value: 'all',
                          label: Text(tr('Chats'), key: const Key('chats_tab_mine'))),
                    ],
                    selected: {tab},
                    onSelectionChanged: (v) => setState(() => _tab = v.first),
                  ),
                ),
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
            } else if (rows.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  Padding(
                    padding: EdgeInsets.only(top: 100),
                    child: Center(
                      /* a page with no conversations yet says so in its own words: an empty list
                         that reads as "nothing found" looks broken rather than new */
                      child: EmptyState(
                          key: const Key('chats_empty'),
                          icon: page != null && tab == 'page'
                              ? Icons.mark_chat_unread_outlined
                              : Icons.chat_bubble_outline,
                          title: page != null && tab == 'page'
                              ? tr('No page messages yet')
                              : tr("No conversations found"),
                          hint: page != null && tab == 'page'
                              ? tr('Messages sent to this page land here.')
                              : null),
                    ),
                  ),
                ],
              );
            } else {
              return ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 96), /* clear the floating dock */
                controller: scrollController,
                itemCount: rows.length + (isLoading && hasMore ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index < rows.length) {
                    return ConversationItem(
                      conversation: rows[index],
                      /* a page's row opens the page's own messages route, with the member's name
                         and picture carried along for the header */
                      routeUser: (page != null && _tab == 'page')
                          ? <String, dynamic>{
                              'page_id': page.id,
                              /* the page's own name, so its bubbles in the thread are signed */
                              'page_name': page.name,
                              'user_id': (rows[index] is Map) ? rows[index]['user_id'] : null,
                              'user_fullname': (rows[index] is Map) ? rows[index]['name'] : '',
                              'user_picture': (rows[index] is Map) ? rows[index]['picture'] : '',
                            }
                          : null,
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
