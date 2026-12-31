import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:easy_localization/easy_localization.dart';

import '../../../common/config.dart' as config;
import '../../../common/themes.dart';
import '../../../providers/system_provider.dart';
import '../../../providers/identity_provider.dart';
import '../../../providers/user_provider.dart';
import '../../../utilities/chat_socket.dart';
import '../../../utilities/managed_pages.dart';
import '../../../widgets/identity_picker.dart';
import '../../../utilities/chat_identity.dart';
import '../../../utilities/functions.dart';
import '../../../widgets/mention_suggestions.dart';
import '../../../utilities/voice_recorder.dart';
import '../../../widgets/snackbar.dart';
import '../../../widgets/stickers.dart';
import '../../../widgets/timer.dart';
import '../../feed/wallet_actions.dart' show openSendMoneyTo, transferClosed;
import '../../../utilities/pay_route.dart';

/// POST chat/message. Replaceable in tests.
Future<Map<String, dynamic>> Function(Map<String, dynamic> body)
    chatSendRequest =
    (body) => sendAPIRequest('chat/message', method: 'POST', body: body);

/// POST chat/page/message: a member writing to a page. Replaceable in tests.
Future<Map<String, dynamic>> Function(Map<String, dynamic> body)
    chatPageMemberSend =
    (body) => sendAPIRequest('chat/page/message', method: 'POST', body: body);

/// POST chat/page: a message written as a page. Replaceable in tests.
Future<Map<String, dynamic>> Function(Map<String, dynamic> body)
    chatPageSend =
    (body) => sendAPIRequest('chat/page', method: 'POST', body: body);

/// POST chat/conversation: creates a conversation with one or more recipients (2+ = group chat).
/// A first message or media is required by the site. Replaceable in tests.
Future<Map<String, dynamic>> Function(Map<String, dynamic> body)
    chatConversationCreate =
    (body) => sendAPIRequest('chat/conversation', method: 'POST', body: body);

/// Debug logging for a chat send. It follows the app's debug flag, and a test can switch it on
/// to read the line. The line carries what actually goes on the wire: the exact URL, the text's
/// own length, and the byte length of the body, so a short row on the site can be compared with
/// what the phone really sent instead of guessed at.
bool chatSendDebugLog = config.debugEnabled;
void Function(String line) chatSendDebugSink = (line) => debugPrint(line);

/// How long one send may take before its outcome is treated as unknown.
Duration chatSendTimeout = const Duration(seconds: 25);

class ChatComposer extends ConsumerStatefulWidget {
  final String? conversationId;

  /// The page the person is writing to, when the other party is a page: their messages go on the
  /// member's own page route, which the site keeps apart from the page's own inbox.
  final String pagePeerId;
  final Map<String, dynamic>? conversation;
  final Map<String, dynamic>? user;
  final List<dynamic>? selectedContacts;
  final Function(Map<String, dynamic>)? onSendMessage;
  final Function(Map<String, dynamic>)? onNewMessage;

  /// Asked to re-read the conversation after a send whose outcome is unknown.
  final Future<void> Function()? onCheckDelivery;

  /// The message the user just sent, handed over before the server answers so
  /// the thread can draw it straight away.
  final Function(Map<String, dynamic> message)? onPendingMessage;

  /// That pending message is finished: [real] is the server's own message, or
  /// null when the send failed or its outcome is unknown and the row must go.
  final Function(String localId, Map<String, dynamic>? real)? onPendingResolved;

  /// Who a transfer started from this conversation would go to. Null in a group, or when
  /// the conversation does not name a single user: the money control is then not shown at
  /// all rather than guessing a recipient.
  final Map<String, dynamic>? moneyRecipient;

  const ChatComposer({
    super.key,
    this.conversationId,
    this.pagePeerId = '',
    this.conversation,
    this.user,
    this.selectedContacts,
    this.onSendMessage,
    this.onNewMessage,
    this.onCheckDelivery,
    this.onPendingMessage,
    this.onPendingResolved,
    this.moneyRecipient,
  });

  @override
  ConsumerState<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends ConsumerState<ChatComposer> {
  final textMessageController = TextEditingController();
  Timer? typingTimer;
  bool isTyping = false;
  bool uploadingImage = false;
  String imageUrl = '';
  bool uploadingVideo = false;
  String videoUrl = '';
  Uint8List? videoThumbnail;
  bool isRecording = false;
  String voiceNoteUrl = '';

  /* Site stickers (GET feed/stickers): the button stays hidden while the route is unreadable. */
  List<Sticker>? _stickers;

  @override
  void initState() {
    super.initState();
    loadStickers().then((l) {
      if (mounted && l != null && l.isNotEmpty) setState(() => _stickers = l);
    });
    if (widget.moneyRecipient != null) _loadMoneySwitch();
    _loadPages();
  }

  /// Read the pages this account administers once per composer. A failed read leaves the selector
  /// out rather than offering a page that may not exist.
  Future<void> _loadPages() async {
    /* the composer opens on the identity the app is already speaking as */
    final active = ref.read(activeIdentityProvider);
    if (mounted && active != null && _asPage == null) setState(() => _asPage = active);
    final pages = await loadManagedPages();
    if (!mounted || pages.isEmpty) return;
    setState(() => _pages = pages);
  }

  Future<void> _pickIdentity() async {
    final picked = await showIdentityPicker(
      context,
      pages: _pages,
      meName: '${ref.read(userProvider)['user_fullname'] ?? ''}',
      mePicture: '${ref.read(userProvider)['user_picture'] ?? ''}',
      current: _asPage,
    );
    if (!mounted) return;
    setState(() => _asPage = picked);
    await ref.read(activeIdentityProvider.notifier).use(picked);
  }

  /* Send money is offered only when the site's own switch says app transfers are on; an
     unreadable answer counts as off, the same rule the wallet tab uses. */
  bool _moneyOn = false;

  /// The pages this account administers, and the one the next message is sent as. Empty pages means
  /// no selector at all, exactly like the comment composer.
  List<ManagedPage> _pages = const <ManagedPage>[];
  ManagedPage? _asPage;
  Future<void> _loadMoneySwitch() async {
    final closed = await transferClosed();
    if (mounted) setState(() => _moneyOn = !closed);
  }

  /* A sticker goes into the text as its raw token; the site sends the message raw and the
     bubble renders the token as the image. A token must start the text or follow a space. */
  void _insertSticker(Sticker s) {
    final t = textMessageController.text;
    final sel = textMessageController.selection;
    final at = sel.isValid ? sel.baseOffset.clamp(0, t.length) : t.length;
    final before = t.substring(0, at);
    final after = t.substring(at);
    final pad = before.isEmpty || before.endsWith(' ') ? '' : ' ';
    final insert = '$pad${s.token} ';
    textMessageController.value = TextEditingValue(
      text: '$before$insert$after',
      selection: TextSelection.collapsed(offset: before.length + insert.length),
    );
    handleTyping(textMessageController.text);
  }

  // API Call: sendMessage
  bool _sending = false;
  bool _unsure = false;

  /* No answer, a 5xx or a 200 without the message does not prove the message was not delivered: keep the
     text, never resend by itself, and ask the conversation to re-read so a delivered message shows up
     before the user retries. */
  /* The text goes back into the box only when he has not started writing
     something else, so a failure never eats a newer message. */
  void _giveTextBack(String text) {
    if (!mounted) return;
    if (text.trim().isEmpty) return;
    if (textMessageController.text.trim().isNotEmpty) return;
    textMessageController.text = text;
    setState(() => isTyping = text.isNotEmpty);
  }

  Future<void> _outcomeUnknown() async {
    if (!mounted) return;
    /* The send's fate is unknown, so it is not a duplicate: clearing the same-text guard
       here is what lets the user's own "send again" actually go out. It used to keep the
       guard, and a confirmation within 1.5 seconds of the first attempt was swallowed
       silently - the text came back, the dialog was answered, and nothing was sent. */
    _lastSent = '';
    _lastSentAt = null;
    setState(() {
      _sending = false;
      _unsure = true;
    });
    /* no snackbar: it would float over the composer. The inline notice (a live region) carries the warning. */
    try {
      await widget.onCheckDelivery?.call();
    } catch (_) {}
  }

  /* After an unknown outcome the same text may already be delivered: sending again can show it twice. */
  /* a rejection body may be missing, a list or HTML-free text: never throw while reporting it */
  /// First tap on the mic: ask for the mic once, then start. The recorder reports a refusal
  /// itself, so a tap never ends silently.
  Future<void> _startRecording() async {
    await VoiceRecorder().startRecording(
      context: context,
      setRecordingState: (v) => setState(() => isRecording = v),
    );
  }

  /// Stop and send: the upload happens in the recorder, and the note goes out like any message.
  Future<void> _finishRecording() async {
    final response = await VoiceRecorder().stopRecording(
      context: context,
      setRecordingState: (v) => setState(() => isRecording = v),
    );
    if (response == null) return;
    setState(() => voiceNoteUrl = response);
    await sendMessage();
  }

  String _serverMessage(dynamic body) {
    final m = body is Map ? body['message'] : null;
    return m is String && m.trim().isNotEmpty ? m : tr('There is something that went wrong!');
  }

  Future<bool> _confirmResend() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('chat_resend_dialog'),
        content: Text(tr(
            'This message may already have been delivered. Sending it again could show it twice. Send it again?')),
        actions: [
          TextButton(
              key: const Key('chat_resend_cancel'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(tr('Cancel'))),
          TextButton(
              key: const Key('chat_resend_confirm'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(tr('Send again'))),
        ],
      ),
    );
    return ok == true;
  }

  /* The last body this composer posted, and when: a repeated submit of the same text inside a
     second and a half is the same message arriving twice, not a new one. */
  String _lastSent = '';
  DateTime? _lastSentAt;

  Future<void> sendMessage() async {
    if (_sending) return;
    if (_unsure && !await _confirmResend()) return;
    if (!mounted || _sending) return;
    final sentText = textMessageController.text;
    final hasMedia = imageUrl.isNotEmpty || videoUrl.isNotEmpty || voiceNoteUrl.isNotEmpty;
    /* an empty box with nothing attached is not a message, in any conversation */
    if (sentText.trim().isEmpty && !hasMedia) return;
    if (sentText.trim().isNotEmpty) {
      final last = _lastSentAt;
      if (last != null &&
          sentText == _lastSent &&
          DateTime.now().difference(last) < const Duration(milliseconds: 1500)) {
        return;
      }
    }
    /* the page's own route carries the words only: the site has no attachment field on it, and a
       picture that looks sent and never arrives is worse than a sentence saying so */
    if (_asPage != null && (imageUrl.isNotEmpty || videoUrl.isNotEmpty || voiceNoteUrl.isNotEmpty)) {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(snackBarMessage(tr('Page messages are text only for now')));
      return;
    }
    final isNew = (widget.conversation == null || widget.conversation!.isEmpty) &&
        (widget.user != null || (widget.selectedContacts?.isNotEmpty ?? false));
    /* the site refuses an empty first message: no text, photo, video or voice note, no request */
    if (isNew && sentText.trim().isEmpty && imageUrl.isEmpty && videoUrl.isEmpty && voiceNoteUrl.isEmpty) return;
    /* the body comes from one builder: the identity fields and the recipients are the site's
       contract, and a contract that lives in one function is a contract a change can follow */
    final request = chatSendFor(
      message: sentText,
      photo: imageUrl,
      video: videoUrl,
      voiceNote: voiceNoteUrl,
      asPageId: _asPage?.id ?? '',
      pagePeerId: widget.pagePeerId,
      conversationId: isNew ? '' : '${widget.conversation!['conversation_id']}',
      recipients: isNew
          ? (widget.selectedContacts != null && widget.selectedContacts!.isNotEmpty
              ? widget.selectedContacts!.map((e) => e['user_id']).toList()
              : (widget.user != null ? <Object?>[widget.user!['user_id']] : const <Object?>[]))
          : const <Object?>[],
    );
    final body = request.body;
    /* The box empties and the bubble appears the moment he sends. Waiting for
       the server to answer before either happened is what made a send feel like
       nothing was happening. */
    final localId = 'local-${DateTime.now().microsecondsSinceEpoch}';
    final nowUtc = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceFirst('T', ' ')
        .substring(0, 19);
    widget.onPendingMessage?.call({
      'message_id': localId,
      'message_decoded': sentText,
      'image': imageUrl,
      'video': videoUrl,
      'voice_note': voiceNoteUrl,
      'time': nowUtc,
      'reactions': const [],
      'reactions_total_count': 0,
      'user_picture': '',
      'user_fullname': '',
      'pending': true,
    });
    _lastSent = sentText;
    _lastSentAt = DateTime.now();
    if (textMessageController.text == sentText) textMessageController.clear();
    setState(() {
      _sending = true;
      _unsure = false;
    });
    if (chatSendDebugLog) {
      final wire = jsonEncode(body);
      chatSendDebugSink(
          'chat send ➜ ${config.apiBaseURL}/${request.path}'
          ' · text ${sentText.runes.length} runes'
          ' · body ${utf8.encode(wire).length} bytes');
    }
    Map<String, dynamic> response;
    try {
      response = await (request.createsConversation
              ? chatConversationCreate(body)
              : request.isPage
                  ? chatPageSend(body)
                  : request.path == 'chat/page/message'
                      ? chatPageMemberSend(body)
                      : chatSendRequest(body))
          .timeout(chatSendTimeout);
    } catch (_) {
      widget.onPendingResolved?.call(localId, null);
      _giveTextBack(sentText);
      await _outcomeUnknown();
      return;
    }
    if (chatSendDebugLog) {
      chatSendDebugSink('chat send answer ➜ ${response['statusCode']} · ${jsonEncode(response['body'])}');
    }
    if (!mounted) return;
    final code = response['statusCode'];
    final data = response['body'] is Map ? response['body']['data'] : null;
    if (code is int && code >= 500 || (code == 200 && !(data is Map && data.isNotEmpty))) {
      widget.onPendingResolved?.call(localId, null);
      _giveTextBack(sentText);
      await _outcomeUnknown();
      return;
    }
    setState(() => _sending = false);
    if (response['statusCode'] == 200) {
      if (response['body']['data'] is Map &&
          response['body']['data'].isNotEmpty) {
        widget.onPendingResolved
            ?.call(localId, response['body']['data']['last_message']);
        widget.onNewMessage?.call(response['body']['data']);
        widget.onSendMessage?.call(response['body']['data']);
        setState(() {
          isTyping = false;
          imageUrl = '';
          videoUrl = '';
          uploadingImage = false;
          uploadingVideo = false;
          voiceNoteUrl = '';
          isRecording = false;
          if (textMessageController.text == sentText)
            textMessageController.clear();
        });
      }
    } else if (response['statusCode'] != 500) {
      /* The site refused it: the row goes and the text comes back, so a
         rejection never eats what he wrote. */
      widget.onPendingResolved?.call(localId, null);
      _giveTextBack(sentText);
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          snackBarWarning(_serverMessage(response['body'])),
        );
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

  // API Call: updateTypingStatus
  Future<void> updateTypingStatus(bool isTyping) async {
    final $system = ref.read(systemProvider);
    if (!isTrue($system['chat_typing_enabled'])) return;
    if (widget.conversation == null || widget.conversation!.isEmpty) return;
    /* the socket carries the same signal without a request: the other side sees the dots
       in about as long as it takes a frame to cross, not as long as a poll tick */
    chatPush?.typing('${widget.conversation!['conversation_id']}', on: isTyping);
    await sendAPIRequest(
      'chat/actions/typing',
      method: 'POST',
      body: {
        'is_typing': isTyping,
        'conversation_id': widget.conversation!['conversation_id'],
      },
    );
  }

  // Handle typing status
  void handleTyping(String value) {
    setState(() {
      isTyping = value.isNotEmpty;
    });
    /* cancel existing timer if any */
    typingTimer?.cancel();
    /* set new timer */
    typingTimer = Timer(const Duration(milliseconds: 500), () {
      updateTypingStatus(value.isNotEmpty);
    });
  }

  // Handle Delete Image
  Future<void> handleDeleteImage() async {
    var src = imageUrl;
    setState(() {
      imageUrl = '';
    });
    await sendAPIRequest(
      'data/delete',
      method: 'POST',
      body: {
        'src': src,
      },
    );
  }

  // Handle Delete Video
  Future<void> handleDeleteVideo() async {
    var src = videoUrl;
    setState(() {
      videoUrl = '';
      videoThumbnail = null;
    });
    await sendAPIRequest(
      'data/delete',
      method: 'POST',
      body: {
        'src': src,
      },
    );
  }

  @override
  void dispose() {
    super.dispose();
    typingTimer?.cancel();
    textMessageController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final $system = ref.read(systemProvider);
    return SafeArea(
      child: Container(
        padding: EdgeInsets.only(left: 10, right: 10, bottom: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_unsure)
              Builder(builder: (context) {
                final dark = Theme.of(context).brightness == Brightness.dark;
                final fg = dark ? const Color(0xFFFFE08A) : const Color(0xFF664D03);
                final bg = dark ? const Color(0xFF3D2F0A) : const Color(0xFFFFF3CD);
                return Semantics(
                  liveRegion: true,
                  container: true,
                  child: Container(
                    key: const Key('chat_unsure_box'),
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
                    child: Text(
                        tr('Not confirmed as sent. Your text is kept. Check the conversation before sending it again.'),
                        key: const Key('chat_unsure_notice'),
                        style: TextStyle(fontSize: 12.5, height: 1.4, color: fg)),
                  ),
                );
              }),
            /* the list sits above the box, where the keyboard leaves room for it: typing @ and a
               couple of letters opens the site's own members, and a tap puts the handle in */
            MentionSuggestions(controller: textMessageController),
            if (_pages.isNotEmpty)
              IdentityBar(
                pages: _pages,
                current: _asPage,
                meName: '${ref.read(userProvider)['user_fullname'] ?? ''}',
                mePicture: '${ref.read(userProvider)['user_picture'] ?? ''}',
                onTap: _sending ? null : _pickIdentity,
              ),
            Row(
              children: [
                /* Stickers Button (hidden unless the site answered the sticker list) */
                if (_stickers != null)
                  IconButton(
                    key: const Key('sticker-btn'),
                    onPressed: () => showStickerPicker(context, _stickers!, _insertSticker),
                    icon: const Icon(Icons.emoji_emotions_outlined),
                  ),
                /* Attach Image Button. A page's route carries the words only, so the picture and
                   the video and the microphone are not offered at all while a page is speaking: a
                   control that opens a picker and cannot send is worse than a control that is not
                   there. */
                if (isTrue($system['chat_photos_enabled']) && _asPage == null)
                  if ((imageUrl.isEmpty && !uploadingImage) &&
                      (videoUrl.isEmpty && !uploadingVideo))
                    IconButton(
                      onPressed: () async {
                        final response = await showImageUploadOptions(
                          context: context,
                          setUploadingState: (isUploading) {
                            setState(() {
                              uploadingImage = isUploading;
                            });
                          },
                        );
                        if (response != null) {
                          setState(() {
                            imageUrl = response;
                          });
                        }
                      },
                      icon: SvgPicture.asset(
                        "assets/images/icons/chat/image.svg",
                        colorFilter:
                            ColorFilter.mode(xPrimaryColor, BlendMode.srcIn),
                      ),
                    ),
                if (imageUrl.isNotEmpty)
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(2),
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(40),
                          border: Border.all(color: xPrimaryColor, width: 1),
                        ),
                        child: CircleAvatar(
                          backgroundImage: NetworkImage(
                              "${$system['system_uploads']}/$imageUrl"),
                        ),
                      ),
                      IconButton(
                        onPressed: handleDeleteImage,
                        icon: Icon(
                          Icons.delete,
                          color: Colors.red,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                if (uploadingImage)
                  Container(
                    margin: const EdgeInsets.only(right: 10),
                    child: SpinKitDoubleBounce(
                      color: xPrimaryColor,
                      size: 40,
                    ),
                  ),
                /* Attach Video Button */
                if (isTrue($system['chat_videos_enabled']) && _asPage == null)
                  if ((imageUrl.isEmpty && !uploadingImage) &&
                      (videoUrl.isEmpty && !uploadingVideo))
                    IconButton(
                      onPressed: () async {
                        final response = await showVideoUploadOptions(
                          context: context,
                          setUploadingState: (isUploading) {
                            setState(() {
                              uploadingVideo = isUploading;
                            });
                          },
                        );
                        if (response != null) {
                          setState(() {
                            videoUrl = response['videoUrl'];
                            videoThumbnail =
                                Uint8List.fromList(response['videoThumbnail']);
                          });
                        }
                      },
                      icon: SvgPicture.asset(
                        "assets/images/icons/chat/video.svg",
                        colorFilter:
                            ColorFilter.mode(xPrimaryColor, BlendMode.srcIn),
                      ),
                    ),
                if (videoUrl.isNotEmpty)
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(2),
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(40),
                          border: Border.all(color: xPrimaryColor, width: 1),
                        ),
                        child: CircleAvatar(
                          backgroundImage: (videoThumbnail != null &&
                                      videoThumbnail!.isNotEmpty
                                  ? MemoryImage(videoThumbnail!)
                                  : const AssetImage(
                                      "assets/images/icons/video_placeholder.png"))
                              as ImageProvider<Object>,
                        ),
                      ),
                      IconButton(
                        onPressed: handleDeleteVideo,
                        icon: Icon(
                          Icons.delete,
                          color: Colors.red,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                if (uploadingVideo)
                  Container(
                    margin: const EdgeInsets.only(right: 10),
                    child: SpinKitDoubleBounce(
                      color: xPrimaryColor,
                      size: 40,
                    ),
                  ),
                /* Text Message Input */
                Expanded(
                  child: Container(
                    padding: EdgeInsets.all(0),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(40),
                    ),
                    child: TextField(
                      controller: textMessageController,
                      /* The phone keyboard's own send key sends the message, exactly
                         like the arrow does. One composer, one behaviour, whichever
                         way he sends it. */
                      /* The keyboard's own send key is gone on purpose. With an Arabic keyboard
                         that key fires while the word is still composing, and every one of those
                         commits posted a fragment of a word as its own message. The arrow beside
                         the box is now the only way text goes out, so nothing is sent that he did
                         not finish typing. */
                      textInputAction: TextInputAction.newline,
                      keyboardType: TextInputType.multiline,
                      minLines: 1,
                      maxLines: 4,
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        errorBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 20, vertical: 0),
                        hintText: context.tr("Write a message"),
                        /* the theme's secondary ink: a flat grey is a ghost on a light field */
                        hintStyle: TextStyle(
                            color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                      onChanged: handleTyping,
                    ),
                  ),
                ),
                /* Send money to the person in this conversation. It opens the app's
                   existing transfer flow with the recipient already chosen; the flow
                   keeps its own PIN, amount and closed-transfer checks. */
                if (kWalletTransferEnabled && widget.moneyRecipient != null && _moneyOn && _asPage == null)
                  IconButton(
                    key: const Key('chat_money'),
                    tooltip: tr('Send money'),
                    onPressed: () =>
                        openSendMoneyTo(context, widget.moneyRecipient!),
                    icon: Icon(Icons.attach_money_rounded,
                        color: xPrimaryColor),
                  ),
                /* Send Message Button */
                if (isTyping || imageUrl.isNotEmpty || videoUrl.isNotEmpty)
                  IconButton(
                    onPressed: sendMessage,
                    icon: SvgPicture.asset(
                      "assets/images/icons/chat/send.svg",
                      colorFilter:
                          ColorFilter.mode(xPrimaryColor, BlendMode.srcIn),
                    ),
                  ),
                /* One record control, where a chat app puts it: the mic stands in the
                   send button's place while the box is empty, and during a recording that
                   same spot becomes cancel, the running timer and send. Nothing else in the
                   composer records, so two record controls can never be on screen at once. */
                if (_asPage == null &&
                    isTrue($system['voice_notes_chat_enabled']) &&
                    (isRecording ||
                        (!isTyping &&
                            imageUrl.isEmpty &&
                            videoUrl.isEmpty))) ...[
                  if (isRecording) ...[
                    IconButton(
                      key: const Key('chat_record_cancel'),
                      tooltip: tr('Cancel'),
                      onPressed: () => VoiceRecorder().cancelRecording(
                        context: context,
                        setRecordingState: (v) =>
                            setState(() => isRecording = v),
                      ),
                      icon: const Icon(Icons.close, color: Colors.red),
                    ),
                    const TimerWidget(),
                    IconButton(
                      key: const Key('chat_record_send'),
                      tooltip: tr('Send'),
                      onPressed: _finishRecording,
                      icon: SvgPicture.asset(
                        "assets/images/icons/chat/send.svg",
                        colorFilter:
                            ColorFilter.mode(xPrimaryColor, BlendMode.srcIn),
                      ),
                    ),
                  ] else
                    IconButton(
                      key: const Key('chat_record'),
                      tooltip: tr('Record a voice note'),
                      onPressed: _startRecording,
                      icon: SvgPicture.asset(
                        "assets/images/icons/chat/mic.svg",
                        colorFilter:
                            ColorFilter.mode(xPrimaryColor, BlendMode.srcIn),
                      ),
                    ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
