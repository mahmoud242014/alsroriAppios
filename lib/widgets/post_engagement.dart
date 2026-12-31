import 'package:flutter/foundation.dart' show visibleForTesting;
import '../providers/identity_provider.dart';
import '../providers/user_provider.dart';
import 'mention_suggestions.dart';
import 'like_burst.dart';
import 'reaction_art.dart' show reactionPngBytes;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../providers/feed_provider.dart';
import '../utilities/functions.dart';
import '../utilities/managed_pages.dart';
import '../utilities/voice_recorder.dart';
import 'reaction_art.dart';
import 'site_reaction_art.dart';
import 'reaction_strip.dart';
import 'family_badge.dart';

/// Best playable URL of a reel/video object from the site: smaller renditions
/// first (mobile data), original last.
String? pickVideoSource(dynamic media) {
  if (media is! Map) return null;
  /* The site nests these under the post's reel (or video) map and offers every rendition it
     made: a post with only a 1080p or a 4K master used to come back with nothing playable,
     which the player can only draw as a black frame. source is last, never required. */
  for (final k in [
    'source_720p',
    'source_480p',
    'source_360p',
    'source_240p',
    'source_1080p',
    'source_1440p',
    'source_2160p',
    'source'
  ]) {
    final v = media[k]?.toString() ?? '';
    if (v.isNotEmpty) return v;
  }
  return null;
}

/// Every distinct playable URL of a reel/video, in the same order as [pickVideoSource]. The player tries them
/// in turn, so one missing rendition does not leave the reel unplayable.
List<String> pickVideoSources(dynamic media) {
  if (media is! Map) return const [];
  final out = <String>[];
  /* the rendition keys first, then the single-source keys the rest of the app already reads
     (a story item's src, a post's video url). A payload that only carries one of those used to
     come back empty, which the player can only read as "nothing to play". */
  for (final k in [
    'source_720p', 'source_480p', 'source_360p', 'source_240p',
    'source_1080p', 'source_1440p', 'source_2160p', 'source',
    'video_url', 'video', 'url', 'file', 'path', 'src'
  ]) {
    final u = videoUri(media[k]?.toString());
    if (u != null && !out.contains(u.toString())) out.add(u.toString());
  }
  return out;
}

/// The reel/video media map of a post, or null.
Map? postMedia(dynamic post) {
  final m = post['reel'] ?? post['video'];
  return m is Map ? m : null;
}

void showSnack(BuildContext context, String message, {VoidCallback? retry, String retryLabel = 'Retry'}) {
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    content: Text(message),
    action: retry == null
        ? null
        : SnackBarAction(label: tr(retryLabel), onPressed: retry),
  ));
}

/// How one reaction write ended. [unknown] covers a timeout, an exception, a 5xx, a malformed answer and any
/// non-API response: the server may or may not hold the reaction, so it is neither success nor rejection.
enum ReactOutcome { ok, rejected, unknown }

@visibleForTesting
Duration apiReactTimeout = const Duration(seconds: 20);

/// Test seam: re-reads one post (GET feed/post). Null when it could not be read or is not the post asked for.
Future<Map<String, dynamic>?> Function(String postId) postStateReader = (id) async {
  final r = await sendAPIRequest('feed/post', queryParameters: {'id': id});
  final b = r['body'];
  final d = b is Map ? b['data'] : null;
  if (r['statusCode'] == 200 && d is Map && d['post_id']?.toString() == id) return Map<String, dynamic>.from(d);
  return null;
};

/// Test seam: the reaction write (default: POST to the site API).
@visibleForTesting
Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body) reactSender =
    (path, body) => sendAPIRequest(path, method: 'POST', body: body);

Future<ReactOutcome> apiReactOutcome(String postId, {required bool remove, String reaction = 'like'}) async {
  try {
    final r = await (remove
            ? reactSender('feed/post/unreact', {'id': postId, ...identityFields()})
            : reactSender('feed/post/react', {'id': postId, 'reaction': reaction, ...identityFields()}))
        .timeout(apiReactTimeout);
    final code = r['statusCode'];
    final b = r['body'];
    final st = b is Map ? b['status'] : null;
    if (code == 200 && st == 'success') return ReactOutcome.ok;
    if (code is int && const [400, 401, 403, 404].contains(code) && st == 'error') return ReactOutcome.rejected;
    return ReactOutcome.unknown;
  } catch (_) {
    return ReactOutcome.unknown;
  }
}

/// The viewer's real reaction on a post, read after an unknown outcome. Null when it could not be read.
Future<({bool reacted, String? reaction, int count})?> readReactionTruth(String postId) async {
  try {
    final p = await postStateReader(postId).timeout(apiReactTimeout);
    if (p == null) return null;
    final reacted = p['i_react'] == true;
    return (
      reacted: reacted,
      reaction: reacted ? (p['i_reaction']?.toString() ?? 'like') : null,
      count: int.tryParse('${p['reactions_total_count'] ?? 0}') ?? 0
    );
  } catch (_) {
    return null;
  }
}

/// A place a post can be shared to besides the viewer's timeline.
class ShareTarget {
  final String type; // page | group | event
  final String id;
  final String title;
  final String picture;
  const ShareTarget({required this.type, required this.id, required this.title, this.picture = ''});
}

/// Test seam for sharing a post (default: POST feed/post/share {id,message,target,target_id}).
@visibleForTesting
Future<Map<String, dynamic>> Function(String postId, {String message, String target, String targetId}) shareSender =
    (id, {message = '', target = 'timeline', targetId = ''}) =>
        sendAPIRequest('feed/post/share',
            method: 'POST',
            body: {'id': id, 'message': message, 'target': target, if (targetId.isNotEmpty) 'target_id': targetId});

/// Test seam for reading the viewer's share targets (GET feed/share/targets ->
/// data{pages:[{id,title,picture,picture_thumb?}], groups:[same], events:[same]}, up to 200 each,
/// sorted by title; a disabled module returns an empty list). Anything but a clean success lists
/// no targets: the choice stays hidden until the route answers.
@visibleForTesting
Future<Map<String, dynamic>> Function() shareTargetsReader = () => sendAPIRequest('feed/share/targets');

/// The viewer's pages they admin and groups/events they can publish to. Empty on any failure.
Future<List<ShareTarget>> loadShareTargets() async {
  try {
    final r = await shareTargetsReader().timeout(shareTimeout);
    final b = r['body'];
    final d = b is Map ? b['data'] : null;
    if (r['statusCode'] == 200 && b is Map && b['status'] == 'success' && d is Map) {
      return [
        for (final type in const ['page', 'group', 'event'])
          if (d['${type}s'] is List)
            for (final e in (d['${type}s'] as List))
              if (e is Map && '${e['id'] ?? ''}'.isNotEmpty)
                ShareTarget(type: type, id: '${e['id']}', title: decodeHtml('${e['title'] ?? e['name'] ?? ''}'), picture: '${e['picture'] ?? ''}')
      ];
    }
  } catch (_) {}
  return const [];
}

@visibleForTesting
Duration shareTimeout = const Duration(seconds: 20);

/// Shares whose outcome is unknown this session, keyed by post AND destination: sharing is not
/// idempotent, so a re-share to the same destination warns first.
@visibleForTesting
final Set<String> shareUnsurePosts = {};

/// Key for one share destination of a post.
String shareKey(String postId, [String target = 'timeline', String targetId = '']) => '$postId|$target|$targetId';

/// The confirm text: a plain question, or the duplicate warning after an unknown outcome.
String shareConfirmText(String postId, {String target = 'timeline', String targetId = '', String name = ''}) =>
    shareUnsurePosts.contains(shareKey(postId, target, targetId))
        ? tr('This post may already have been shared. Sharing it again could show it twice. Share it again?')
        : target == 'timeline'
            ? tr('Share this post to your timeline?')
            : tr('Share this post to {name}?', namedArgs: {'name': name});

/// 'ok' (200 + status success), 'rejected' (the API's own 400/401/403/404 error), or 'unknown'
/// (timeout, exception, 5xx, malformed or non-API response: it may already have been shared).
Future<String> shareOutcome(String postId, {String message = '', String target = 'timeline', String targetId = ''}) async {
  String outcome;
  try {
    final r = await shareSender(postId, message: message, target: target, targetId: targetId).timeout(shareTimeout);
    final code = r['statusCode'];
    final b = r['body'];
    final st = b is Map ? b['status'] : null;
    if (code == 200 && st == 'success') {
      outcome = 'ok';
    } else if (code is int && const [400, 401, 403, 404].contains(code) && st == 'error') {
      outcome = 'rejected';
    } else {
      outcome = 'unknown';
    }
  } catch (_) {
    outcome = 'unknown';
  }
  final key = shareKey(postId, target, targetId);
  if (outcome == 'unknown') {
    shareUnsurePosts.add(key);
  } else if (outcome == 'ok') {
    shareUnsurePosts.remove(key);
  }
  return outcome;
}

/// The share sheet: an optional message and a destination (the timeline, or a page the viewer
/// admins / group or event they can publish to when the targets route answers). Returns the
/// outcome ('ok'|'rejected'|'unknown'), or null when cancelled.
/// The share sheet body. Owns the message field and the selected destination; pops with the
/// chosen target (timeline when none) and the typed message, or null when cancelled.
class ShareSheet extends StatefulWidget {
  final String postId;
  final List<ShareTarget> targets;
  const ShareSheet({super.key, required this.postId, required this.targets});
  @override
  State<ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<ShareSheet> {
  final _message = TextEditingController();
  String _selected = 'timeline';

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext ctx) {
    ShareTarget? current;
    for (final st in widget.targets) {
      if ('${st.type}:${st.id}' == _selected) current = st;
    }
    final q = shareConfirmText(widget.postId, target: current?.type ?? 'timeline', targetId: current?.id ?? '', name: current?.title ?? '');
    final unsure = shareUnsurePosts.contains(shareKey(widget.postId, current?.type ?? 'timeline', current?.id ?? ''));
    return Padding(
      padding: EdgeInsets.only(left: 16, right: 16, bottom: MediaQuery.of(ctx).viewInsets.bottom + MediaQuery.of(ctx).padding.bottom + 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('Share'), style: Theme.of(ctx).textTheme.titleMedium),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('share-msg'),
          controller: _message,
          maxLines: 2,
          decoration: InputDecoration(hintText: tr('Add a message (optional)'), border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 8),
        RadioListTile<String>(
          key: const ValueKey('share-target-timeline'),
          value: 'timeline',
          groupValue: _selected,
          onChanged: (v) => setState(() => _selected = v!),
          title: Text(tr('Your timeline')),
          contentPadding: EdgeInsets.zero,
        ),
        for (final st in widget.targets)
          RadioListTile<String>(
            key: ValueKey('share-target-${st.type}-${st.id}'),
            value: '${st.type}:${st.id}',
            groupValue: _selected,
            onChanged: (v) => setState(() => _selected = v!),
            title: Text(st.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr(st.type == 'page' ? 'Page' : st.type == 'group' ? 'Group' : 'Event')),
              if (st.type != 'page')
                Text(tr('May wait for admin approval'),
                    key: ValueKey('share-approval-${st.type}-${st.id}'), style: Theme.of(ctx).textTheme.bodySmall),
            ]),
            contentPadding: EdgeInsets.zero,
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(q, key: unsure ? const ValueKey('share-warn') : const ValueKey('share-q')),
        ),
        Row(children: [
          Expanded(child: TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel')))),
          Expanded(
            child: FilledButton(
              key: const ValueKey('share-go'),
              onPressed: () => Navigator.pop(ctx, (current ?? const ShareTarget(type: 'timeline', id: '', title: ''), _message.text.trim())),
              child: Text(tr('Share')),
            ),
          ),
        ]),
      ]),
    );
  }
}

Future<String?> sharePostFlow(BuildContext context, String postId) async {
  final targets = await loadShareTargets();
  if (!context.mounted) return null;
  final picked = await showModalBottomSheet<(ShareTarget, String)>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => ShareSheet(postId: postId, targets: targets),
  );
  if (picked == null || !context.mounted) return null;
  final outcome = await shareOutcome(postId,
      message: picked.$2, target: picked.$1.type, targetId: picked.$1.id);
  if (!context.mounted) return outcome;
  showSnack(
      context,
      outcome == 'ok'
          ? (picked.$1.type == 'timeline' ? tr('Post shared to your timeline') : tr('Post shared'))
          : outcome == 'unknown'
              ? tr('Not confirmed as shared. Check your timeline before sharing again.')
              : tr('Could not share the post'),
      retry: outcome == 'rejected' ? () => sharePostFlow(context, postId) : null);
  return outcome;
}

/// Built once: the entity pattern is on the hot path of every post/comment render.
final RegExp _htmlEntityRe = RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);');

String decodeHtml(String t) {
  const named = {
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
    'hearts': '\u2665',
    'nbsp': ' '
  };
  return t.replaceAllMapped(_htmlEntityRe, (m) {
    final e = m.group(1)!;
    if (e.startsWith('#x') || e.startsWith('#X')) {
      final v = int.tryParse(e.substring(2), radix: 16);
      return v == null ? m.group(0)! : String.fromCharCode(v);
    }
    if (e.startsWith('#')) {
      final v = int.tryParse(e.substring(1));
      return v == null ? m.group(0)! : String.fromCharCode(v);
    }
    return named[e] ?? m.group(0)!;
  });
}

/// Test seam for the replies read (default: the site API).
@visibleForTesting
Future<Map<String, dynamic>> Function(String commentId) commentRepliesFetcher =
    (id) => sendAPIRequest('feed/replies', queryParameters: {'id': id});

/// Later reply pages. offset is a PAGE INDEX (1, 2, ...). Replaceable in tests.
@visibleForTesting
Future<Map<String, dynamic>> Function(String commentId, int page) commentRepliesPageFetcher =
    (id, page) => sendAPIRequest('feed/replies', queryParameters: {'id': id, 'offset': '$page'});

/// GET feed/composer/options: comments_photos_enabled and comment_voice_enabled gate the
/// comment attach buttons. Unreadable or missing counts as closed. Replaceable in tests.
@visibleForTesting
Future<Map<String, dynamic>> Function() commentOptionsFetcher = () => sendAPIRequest('feed/composer/options');

/// Test seam for writing a comment (default: POST to the site API).
@visibleForTesting
Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body)
    commentSender =
    (path, body) => sendAPIRequest(path, method: 'POST', body: body);

/// GET feed/comments for one post, used only to learn whether the post is still converting.
/// Replaceable in tests.
@visibleForTesting
Future<Map<String, dynamic>> Function(String postId) commentProcessingProbe =
    (id) => sendAPIRequest('feed/comments', queryParameters: {'id': id});

/// How long one comment write may take before its outcome is treated as unknown.
@visibleForTesting
Duration commentSendTimeout = const Duration(seconds: 20);

/// Comments bottom sheet for any post id: read, write, replies, like,
/// edit and delete (own comments, as the server allows).
void showCommentsSheet(BuildContext context, String postId,
    {VoidCallback? onPosted,
    String? focusCommentId,
    /* how much of the screen the sheet takes at first: a photo viewer passes a smaller share so
       the picture is not left as a strip above the sheet (device report, M71-O) */
    double initialSize = 0.7,
    /* the post's own comment count, when the caller has the post payload. The sheet needs it to
       know whether the first page it was handed is the whole list: without it the "Load more"
       button is drawn for every post, including one with a single comment. */
    int? totalComments}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    /* above the shell's floating dock, so the composer is never covered by it */
    useRootNavigator: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    clipBehavior: Clip.antiAlias,
    builder: (_) => _CommentsSheet(
        postId: postId,
        onPosted: onPosted,
        focusCommentId: focusCommentId,
        initialSize: initialSize,
        totalComments: totalComments),
  );
}

/// Comment photo attach: pick and upload, return the caller's own pending source. Replaceable in tests.
@visibleForTesting
Future<String?> Function(BuildContext context)? commentPhotoUploader;

/// Comment voice note attach: first call starts recording, the second stops and uploads,
/// returning the caller's own pending source. Replaceable in tests.
@visibleForTesting
Future<String?> Function(BuildContext context)? commentVoiceUploader;

class _CommentsSheet extends ConsumerStatefulWidget {
  final String postId;

  /// The post's own comment count when the caller knows it; null means unknown.
  final int? totalComments;
  final VoidCallback? onPosted;

  /// Comment a notification pointed at: shown first and highlighted when it is in the loaded page.
  final String? focusCommentId;

  /// Share of the screen the sheet takes when it opens.
  final double initialSize;
  const _CommentsSheet(
      {required this.postId,
      this.onPosted,
      this.focusCommentId,
      this.initialSize = 0.7,
      this.totalComments});

  @override
  ConsumerState<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<_CommentsSheet> {
  final TextEditingController _text = TextEditingController();
  bool _sending = false;
  /* new comments (reply target + text) whose outcome is unknown: each may already be posted */
  final Set<String> _unsureKeys = {};
  String? _error;
  String? _notice; /* unconfirmed-outcome warning (accessible amber box), separate from known failures */
  String? _replyToId; /* parent comment id when replying */
  String? _replyToName;
  String? _editId; /* comment id being edited */
  String _photo = ''; /* own pending upload source attached to the next comment */
  String _voice = '';
  bool _recording = false;
  /* confirmed sends shown instantly, before the quiet re-read lands (M48 lag):
     cleared when the refreshed server list arrives - the rows are stored by then */
  final List<Map<String, dynamic>> _sentLocal = [];
  List<dynamic>? _lastItems; /* last loaded list: kept on screen during a refresh */
  final Map<String, List<dynamic>> _replies = {};
  final Set<String> _loadingReplies = {};
  final Map<String, bool> _repliesHasMore = {};
  final Map<String, int> _repliesPage = {};
  bool _photosOk = false, _voiceOk = false;

  /// True when the site says this post is still being converted. Its comments come back empty while
  /// that is so, and an empty list would read as "nobody commented" - which is a different thing.
  bool _processing = false;
  bool _processingChecked = false;

  /// The pages this account administers. Empty means the person writes as themselves only, and the
  /// selector is not drawn at all.
  List<ManagedPage> _pages = const <ManagedPage>[];

  /// The page this comment is written as, when one is chosen. Null is the person themselves.
  ManagedPage? _asPage;

  Future<void> _loadGates() async {
    try {
      final r = await commentOptionsFetcher();
      final b = r['body'];
      final d = b is Map ? b['data'] : null;
      if (r['statusCode'] == 200 && d is Map && mounted) {
        bool on(dynamic v) => v == true || v == 1 || v == '1';
        setState(() {
          _photosOk = on(d['comments_photos_enabled']);
          _voiceOk = on(d['comment_voice_enabled']);
        });
      }
    } catch (_) {}
  }

  /// Read the pages this account administers, once per sheet. A failed read leaves the selector
  /// out rather than showing a page that may not exist.
  Future<void> _loadPages() async {
    /* the app-wide identity is where a composer starts: a page chosen here is the page the app is
       speaking as until it is changed, not a choice that dies with this sheet */
    final active = ref.read(activeIdentityProvider);
    if (mounted && active != null && _asPage == null) setState(() => _asPage = active);
    final pages = await loadManagedPages();
    if (!mounted || pages.isEmpty) return;
    setState(() => _pages = pages);
  }

  /// The identity picker: the person themselves, or any page they administer. The choice holds for
  /// this sheet and can be changed at any time, including between two comments.
  Future<void> _pickIdentity() async {
    final picked = await showModalBottomSheet<_IdentityPick>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return SafeArea(
          child: ListView(shrinkWrap: true, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(tr('Comment as'),
                  style: theme.textTheme.titleMedium),
            ),
            ListTile(
              key: const ValueKey('comment_identity_me'),
              leading: _IdentityAvatar(picture: _mePicture, name: _meName),
              title: Text(_meName.isEmpty ? tr('You') : _meName),
              subtitle: Text(tr('Account')),
              trailing: _asPage == null ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(ctx, const _IdentityPick(null)),
            ),
            const Divider(height: 1),
            for (final page in _pages)
              ListTile(
                key: ValueKey('comment_identity_page_${page.id}'),
                leading: _IdentityAvatar(picture: page.picture, name: page.name),
                title: Text(page.name),
                subtitle: Text(tr('Page')),
                trailing: _asPage?.id == page.id ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(ctx, _IdentityPick(page)),
              ),
          ]),
        );
      },
    );
    if (picked == null || !mounted) return;
    setState(() => _asPage = picked.page);
    await ref.read(activeIdentityProvider.notifier).use(picked.page);
  }

  /// The line above the composer: who this comment will be written as. Drawn only when there is a
  /// page to choose, so a person with no pages sees the composer exactly as before.
  Widget _identityBar() {
    final theme = Theme.of(context);
    final page = _asPage;
    final name = page?.name ?? (_meName.isEmpty ? tr('You') : _meName);
    return InkWell(
      key: const ValueKey('comment_identity_bar'),
      onTap: _sending ? null : _pickIdentity,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
        child: Row(children: [
          _IdentityAvatar(picture: page?.picture ?? _mePicture, name: name, size: 22),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              '${tr('Comment as')} $name',
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          const Icon(Icons.expand_more, size: 18),
        ]),
      ),
    );
  }

  Future<void> _moreReplies(String commentId) async {
    if (_loadingReplies.contains(commentId)) return;
    setState(() => _loadingReplies.add(commentId));
    final page = (_repliesPage[commentId] ?? 0) + 1;
    try {
      final r = await commentRepliesPageFetcher(commentId, page);
      final b = r['body'];
      if (r['statusCode'] == 200 && b is Map && mounted) {
        final got = List<dynamic>.from(b['data'] ?? []);
        final cur = _replies[commentId] ??= [];
        final known = {for (final e in cur) if (e is Map) '${e['comment_id']}'};
        for (final e in got) {
          if (e is Map && known.contains('${e['comment_id']}')) continue;
          cur.add(e);
        }
        _repliesPage[commentId] = page;
        _repliesHasMore[commentId] = b['has_more'] != null ? (b['has_more'] == true || b['has_more'] == 1) : got.isNotEmpty;
      } else if (mounted) {
        showSnack(context, tr('Could not load replies'), retry: () => _moreReplies(commentId));
      }
    } catch (_) {
      if (mounted) showSnack(context, tr('Could not load replies'), retry: () => _moreReplies(commentId));
    }
    if (mounted) setState(() => _loadingReplies.remove(commentId));
  }
  final DraggableScrollableController _sheetCtl =
      DraggableScrollableController();
  bool _kbOpen = false;

  @override
  void initState() {
    super.initState();
    /* the provider is kept alive: a reopen shows the cached list instantly and this
       revalidates in the background; the first open just fetches (M48 lag).
       Deferred past the first frame: invalidating inside initState marks the
       provider scope dirty while the sheet is still mounting (build phase).
       Only a reopen revalidates: when the provider still has no value the
       first fetch is already in flight, so invalidating would just double it. */
    _loadGates();
    _loadPages();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(postCommentsProvider(widget.postId)).hasValue) {
        ref.invalidate(postCommentsProvider(widget.postId));
      }
    });
  }

  @override
  void dispose() {
    _sheetCtl.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _loadReplies(String commentId, {bool quiet = false}) async {
    setState(() => _loadingReplies.add(commentId));
    try {
      final r = await commentRepliesFetcher(commentId);
      if (r['statusCode'] == 200 && mounted) {
        _replies[commentId] = List<dynamic>.from(r['body']['data'] ?? []);
        _repliesPage[commentId] = 0;
        final hm = r['body']['has_more'];
        _repliesHasMore[commentId] = hm == true || hm == 1;
      } else if (mounted && !quiet) {
        showSnack(context, tr('Could not load replies'),
            retry: () => _loadReplies(commentId));
      }
    } catch (_) {
      if (mounted && !quiet)
        showSnack(context, tr('Could not load replies'),
            retry: () => _loadReplies(commentId));
    }
    if (mounted) setState(() => _loadingReplies.remove(commentId));
  }

  Future<bool> _confirmResend() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('comment_resend_dialog'),
        content: Text(tr(
            'This comment may already have been posted. Sending it again could show it twice. Send it again?')),
        actions: [
          TextButton(
              key: const Key('comment_resend_cancel'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(tr('Cancel'))),
          TextButton(
              key: const Key('comment_resend_confirm'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(tr('Send again'))),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _attachPhoto() async {
    final up = commentPhotoUploader ??
        (ctx) async {
          final x = await ImagePicker().pickImage(source: ImageSource.gallery);
          if (x == null) return null;
          return uploadImage(context: ctx, file: x, handle: 'comment', multiple: false, setUploadingState: (_) {});
        };
    final src = await up(context);
    if (src != null && src.isNotEmpty && mounted) setState(() => _photo = src);
  }

  Future<void> _attachVoice() async {
    final up = commentVoiceUploader ??
        (ctx) async {
          final rec = VoiceRecorder();
          if (!rec.isRecording) {
            await rec.startRecording(context: ctx, setRecordingState: (v) {
              if (mounted) setState(() => _recording = v);
            });
            return null;
          }
          return rec.stopRecording(context: ctx, setRecordingState: (v) {
            if (mounted) setState(() => _recording = v);
          });
        };
    final src = await up(context);
    if (src != null && src.isNotEmpty && mounted) setState(() => _voice = src);
  }

  Future<void> _send() async {
    final message = _text.text.trim();
    final editing = _editId != null;
    /* the site asks for text or media: no empty comment leaves the phone; an edit stays text-only */
    if (_sending || (message.isEmpty && (editing || (_photo.isEmpty && _voice.isEmpty)))) return;
    final key = '${_replyToId ?? ''}|$message|$_photo|$_voice';
    if (!editing && _unsureKeys.contains(key) && !await _confirmResend()) return;
    if (!mounted || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
      _notice = null;
    });
    var ok = false;
    var unknown = false;
    /* the answer's body and status, kept past the try so the row drawn for a posted comment can
       use them */
    Map? serverBody;
    int? code;
    try {
      final r = await (editing
              ? commentSender('feed/comment/edit', {'id': _editId!, 'message': message})
              : commentSender(
                  'feed/comment',
                  _replyToId != null
                      ? {'id': widget.postId, 'reply_to': _replyToId!, 'message': message, if (_photo.isNotEmpty) 'photo': _photo, if (_voice.isNotEmpty) 'voice_note': _voice, if (_asPage != null) 'as_page': _asPage!.id}
                      : {'id': widget.postId, 'message': message, if (_photo.isNotEmpty) 'photo': _photo, if (_voice.isNotEmpty) 'voice_note': _voice, if (_asPage != null) 'as_page': _asPage!.id}))
          .timeout(commentSendTimeout);
      code = r['statusCode'];
      final body = r['body'];
      serverBody = body is Map ? body : null;
      /* grounded contract: success is HTTP 200 with status "success"; the API's own rejections are
         400/401/403/404 with status "error" (anything else the server throws is a 500, which may come
         after the row was stored). A 200 without that body, a 5xx, or a 4xx that is not the API's own
         error shape (proxy, rate limit, HTML) proves nothing about whether it was stored. */
      ok = code == 200 && serverBody?['status'] == 'success';
      final knownRejection = code is int &&
          const [400, 401, 403, 404].contains(code) &&
          serverBody?['status'] == 'error';
      unknown = !ok && !knownRejection;
    } catch (_) {
      unknown = true;
    }
    if (!mounted) return;
    if (ok) {
      final parent = _replyToId;
      _text.clear();
      setState(() {
        _sending = false;
        _unsureKeys.remove(key);
        _replyToId = null;
        _replyToName = null;
        _editId = null;
        _photo = '';
        _voice = '';
      });
      if (parent == null) {
        final me = ref.read(userProvider);
        /* what the server wrote back wins: it is the row that exists, with the name and picture the
           site stored for it - which is the page's when this was written as a page. Only when the
           answer carries no comment is the chosen identity drawn, and never a guess of the other
           one. */
        final answered = _answeredComment(serverBody);
        final asPage = _asPage;
        setState(() => _sentLocal.insert(0, {
              'comment_id': 'local-${DateTime.now().microsecondsSinceEpoch}',
              'author_name': (me['user_fullname'] ?? '').toString(),
              'author_picture': (me['user_picture'] ?? '').toString(),
              'author_id': (me['user_id'] ?? '').toString(),
              'user_id': (me['user_id'] ?? '').toString(),
              'author_verified': me['user_verified'],
              /* written as a page: the row carries the page until the server's own row replaces it */
              ...?(asPage?.asAuthor),
              'text_plain': message,
              'text': message,
              'replies': '0',
              'reactions_total_count': '0',
              'edit_comment': true,
              'delete_comment': true,
              /* and the server's row wins over both when the answer carries it */
              ...?answered,
            }));
      }
      /* quiet re-read: the cached list stays on screen while it refreshes */
      ref.invalidate(postCommentsProvider(widget.postId));
      if (parent != null) _loadReplies(parent);
      widget.onPosted?.call();
    } else if (unknown) {
      /* no answer or a server error does not prove the comment was not stored: keep the text, never
         resend by itself, and re-read the comments so a stored one shows up before the user retries */
      setState(() {
        _sending = false;
        if (!editing) _unsureKeys.add(key);
        _notice = editing
            ? tr('Not confirmed as saved. Your edit is kept. Check the comment before saving again. People mentioned in it might be notified twice.')
            : tr('Not confirmed as posted. Your text is kept. Check the comments before sending it again.');
      });
      ref.invalidate(postCommentsProvider(widget.postId));
      if (_replyToId != null) _loadReplies(_replyToId!, quiet: true);
    } else {
      /* 403 is the site refusing the page: he is not an admin of it (any more). Saying so beats a
         generic failure, and the identity goes back to himself so the retry is one tap. */
      final refusedPage = !editing && _asPage != null && serverBody?['code'] == 403;
      final refusedPageByStatus = !editing && _asPage != null && code == 403;
      setState(() {
        _sending = false;
        if (refusedPage || refusedPageByStatus) {
          _asPage = null;
          _error = tr('You cannot comment as this page. Your text is kept; it will be posted as you.');
        } else {
          _error = tr(
              'Could not post your comment. Your text is kept, tap send to retry.');
        }
      });
    }
  }

  Future<void> _delete(Map c, {String? parentId}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(tr('Delete this comment?')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Delete'))),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    var ok = false;
    try {
      final r = await sendAPIRequest('feed/comment/delete',
          method: 'POST', body: {'id': c['comment_id'].toString()});
      ok = r['statusCode'] == 200;
    } catch (_) {}
    if (!mounted) return;
    if (ok) {
      if (parentId != null) {
        setState(() => _replies[parentId]?.removeWhere(
            (e) => e['comment_id'].toString() == c['comment_id'].toString()));
      }
      ref.invalidate(postCommentsProvider(widget.postId));
    } else {
      showSnack(context, tr('Could not delete the comment'),
          retry: () => _delete(c, parentId: parentId));
    }
  }

  Widget _tile(Map c, {String? parentId}) {
    final id = c['comment_id'].toString();
    final name =
        (c['author_name'] ?? c['comment_author_name'] ?? '').toString();
    final pic =
        (c['author_picture'] ?? c['comment_author_picture'] ?? '').toString();
    final body = decodeHtml((c['text_plain'] ?? c['text'] ?? '').toString());
    final repliesCount = int.tryParse('${c['replies'] ?? 0}') ?? 0;
    final loaded = _replies[id];
    final lineColor = Theme.of(context).colorScheme.outlineVariant;
    Widget threaded(Widget w) => parentId == null
        ? w
        : Container(
            key: ValueKey('thread-$id'),
            margin: const EdgeInsetsDirectional.only(start: 34),
            decoration: BoxDecoration(
                border: BorderDirectional(
                    start: BorderSide(color: lineColor, width: 2))),
            child: w);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      threaded(Padding(
        padding:
            EdgeInsetsDirectional.fromSTEB(parentId == null ? 12 : 14, 6, 4, 0),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(
              radius: parentId == null ? 18 : 14,
              backgroundImage:
                  pic.isEmpty
                      ? null
                      : CachedNetworkImageProvider(pic,
                          maxWidth: 192)), /* decode at avatar size, not at the photo's full size */
          const SizedBox(width: 8),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Flexible(
                    child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                      color:
                          Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14)),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          Flexible(
                              child: Text(name,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13))),
                          if (isTrue(c['author_verified']) ||
                              familyFlagOf(c)) ...[
                            const SizedBox(width: 3),
                            VerifiedMarks(
                                verified: isTrue(c['author_verified']),
                                family: familyFlagOf(c),
                                size: 13,
                                color: const Color(0xFF1877F2)),
                          ],
                        ]),
                        if (body.isNotEmpty) Text(body),
                      ]),
                )),
                if (!id.startsWith('local-') &&
                    (isTrue(c['edit_comment']) || isTrue(c['delete_comment'])))
                  IconButton(
                    key: ValueKey('cm-$id'),
                    visualDensity: VisualDensity.compact,
                    constraints:
                        const BoxConstraints.tightFor(width: 36, height: 36),
                    padding: EdgeInsets.zero,
                    icon: const Icon(Icons.more_horiz, size: 22),
                    onPressed: () async {
                      final choice = await showModalBottomSheet<String>(
                        context: context,
                        builder: (ctx) => SafeArea(
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            if (isTrue(c['edit_comment']))
                              ListTile(
                                  key: const ValueKey('cm-edit'),
                                  leading: const Icon(Icons.edit_outlined),
                                  title: Text(tr('Edit')),
                                  onTap: () => Navigator.pop(ctx, 'edit')),
                            if (isTrue(c['delete_comment']))
                              ListTile(
                                  key: const ValueKey('cm-delete'),
                                  leading: const Icon(Icons.delete_outline),
                                  title: Text(tr('Delete')),
                                  onTap: () => Navigator.pop(ctx, 'delete')),
                          ]),
                        ),
                      );
                      if (!mounted || choice == null) return;
                      if (choice == 'edit') {
                        setState(() {
                          _editId = id;
                          _replyToId = null;
                          _replyToName = null;
                          _text.text = body;
                        });
                      } else {
                        _delete(c, parentId: parentId);
                      }
                    },
                  ),
              ]),
              if (!id.startsWith('local-'))
                CommentActions(
                  key: ValueKey('ca-$id'),
                comment: c,
                onReply: () => setState(() {
                  _replyToId = parentId ??
                      id; /* replies are one level deep, as on the site */
                  _replyToName = name;
                  _editId = null;
                }),
              ),
            ]),
          ),
        ]),
      )),
      if (parentId == null && repliesCount > 0 && loaded == null)
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 66),
          child: TextButton(
            key: ValueKey('vr-$id'),
            onPressed:
                _loadingReplies.contains(id) ? null : () => _loadReplies(id),
            child: Text('${tr('View replies')} ($repliesCount)'),
          ),
        ),
      if (loaded != null)
        for (final r in loaded) _tile(Map.from(r as Map), parentId: id),
      if (loaded != null && parentId == null && _repliesHasMore[id] == true)
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 66),
          child: TextButton(
            key: ValueKey('mr-$id'),
            onPressed: _loadingReplies.contains(id) ? null : () => _moreReplies(id),
            child: Text(tr('More replies')),
          ),
        ),
    ]);
  }

  final List<dynamic> _moreComments = [];
  int _commentPage = 0;
  bool _noMoreComments = false, _loadingMoreComments = false;

  Future<void> _loadMoreComments() async {
    setState(() => _loadingMoreComments = true);
    try {
      final r = await sendAPIRequest('feed/comments', queryParameters: {
        'id': widget.postId,
        'offset': '${_commentPage + 1}'
      });
      if (r['statusCode'] == 200) {
        final got = List<dynamic>.from(r['body']['data'] ?? []);
        _commentPage += 1;
        /* the site answers its other paginated reads with has_more (replies below, reactors,
           notifications), so take its word when it sends one; an empty page still ends the list */
        final hm = r['body']['has_more'];
        if (hm != null) {
          _noMoreComments = !(hm == true || hm == 1);
        } else if (got.isEmpty) {
          _noMoreComments = true;
        }
        _moreComments.addAll(got);
      }
    } catch (_) {}
    if (mounted) setState(() => _loadingMoreComments = false);
  }

  String get _meName {
    try {
      return (ref.read(userProvider)['user_fullname'] ?? '').toString();
    } catch (_) {
      return '';
    }
  }

  String get _mePicture {
    try {
      return (ref.read(userProvider)['user_picture'] ?? '').toString();
    } catch (_) {
      return '';
    }
  }

  /// Ask once, and only when the list came back empty, whether the post is still converting.
  void _checkProcessing() {
    if (_processingChecked) return;
    _processingChecked = true;
    commentProcessingProbe(widget.postId).then((r) {
      final body = r['body'];
      final on = body is Map && (body['processing'] == true || body['processing'] == 1 || body['processing'] == '1');
      if (on && mounted) setState(() => _processing = true);
    }).catchError((_) {});
  }

  Widget _commentsList(List<dynamic> items, ScrollController scroll) {
    if (items.isEmpty && _sentLocal.isEmpty) {
      _checkProcessing();
      if (_processing) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(
                  width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(height: 12),
              Text(tr('Your post is still being converted. Its comments will show here when it is ready.'),
                  key: const ValueKey('comments_processing'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium),
            ]),
          ),
        );
      }
      return Center(child: Text(tr('No comments yet')));
    }
    final seen = items.map((e) => (e as Map)['comment_id'].toString()).toSet();
    var all = [
      ..._sentLocal,
      ...items,
      ...(_moreComments.where((e) => seen.add((e as Map)['comment_id'].toString())))
    ];
    final f = widget.focusCommentId;
    if (f != null) {
      final at = all.indexWhere((e) => (e as Map)['comment_id'].toString() == f);
      if (at > 0)
        all = [all[at], ...all.sublist(0, at), ...all.sublist(at + 1)];
    }
    return ListView.builder(
      controller: scroll,
      itemCount: all.length + 1,
      itemBuilder: (context, i) {
        if (i < all.length) {
          final t = _tile(Map.from(all[i] as Map));
          if (widget.focusCommentId != null &&
              (all[i] as Map)['comment_id'].toString() == widget.focusCommentId) {
            return Container(
                key: const ValueKey('focused-comment'),
                color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
                child: t);
          }
          return t;
        }
        /* the button is only drawn when there is something to load: the post's own comment count
           says how many exist, so a single-comment post shows no button at all */
        final total = widget.totalComments;
        if (!_noMoreComments && (total == null || all.length < total)) {
          return Center(
              child: TextButton(
                  key: const Key('comments_load_more'),
                  onPressed: _loadingMoreComments ? null : _loadMoreComments,
                  child: Text(tr('Load more'))));
        }
        return const SizedBox(height: 12);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final comments = ref.watch(postCommentsProvider(widget.postId));
    ref.listen(postCommentsProvider(widget.postId), (prev, next) {
      /* the re-read landed: stored sends are in it, drop the local copies.
         An in-flight refresh re-emits the previous data with isRefreshing
         set, so only clear once the fetch actually settles. */
      if (next is AsyncData && !next.isRefreshing && _sentLocal.isNotEmpty && mounted) {
        setState(() => _sentLocal.clear());
      }
    });
    /* The keyboard inset is taken OUTSIDE the draggable sheet and the sheet grows to fill what is left,
       so the comments stay readable above the composer instead of the 70% sheet being squeezed by the keyboard. */
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    if (keyboard > 0 != _kbOpen) {
      _kbOpen = keyboard > 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_sheetCtl.isAttached) return;
        _sheetCtl.animateTo(_kbOpen ? 1.0 : widget.initialSize,
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      });
    }
    return Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: DraggableScrollableSheet(
          controller: _sheetCtl,
          expand: false,
          initialChildSize: _kbOpen ? 1.0 : widget.initialSize,
          builder: (context, scroll) => Padding(
            padding: EdgeInsets.zero,
            child: Column(children: [
              Expanded(
                child: comments.when(
                  loading: () {
                    /* a refresh keeps the cached list on screen (M48 lag) */
                    if (_lastItems != null) return _commentsList(_lastItems!, scroll);
                    return const Center(child: CircularProgressIndicator());
                  },
                  error: (e, _) {
                    if (_lastItems != null) return _commentsList(_lastItems!, scroll);
                    return Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(tr('Could not load comments'), key: const Key('comments_load_error')),
                        const SizedBox(height: 8),
                        OutlinedButton(
                          key: const Key('comments_retry'),
                          onPressed: () => ref.invalidate(postCommentsProvider(widget.postId)),
                          child: Text(tr('Retry')),
                        ),
                      ]),
                    );
                  },
                  data: (items) {
                    _lastItems = items;
                    return _commentsList(items, scroll);
                  },
                ),
              ),
              if (_notice != null)
                Builder(builder: (context) {
                  final dark = Theme.of(context).brightness == Brightness.dark;
                  final fg = dark ? const Color(0xFFFFE08A) : const Color(0xFF664D03);
                  final bg = dark ? const Color(0xFF3D2F0A) : const Color(0xFFFFF3CD);
                  return Semantics(
                    liveRegion: true,
                    container: true,
                    child: Container(
                      key: const Key('comment_unsure_box'),
                      width: double.infinity,
                      margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
                      child: Text(_notice!,
                          key: const Key('comment_unsure_notice'),
                          style: TextStyle(fontSize: 12.5, height: 1.4, color: fg)),
                    ),
                  );
                }),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: Text(_error!,
                      style: const TextStyle(color: Colors.red, fontSize: 12)),
                ),
              if (_photo.isNotEmpty || _voice.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Row(children: [
                    if (_photo.isNotEmpty)
                      InputChip(
                          key: const Key('comment_photo_chip'),
                          avatar: const Icon(Icons.photo, size: 16),
                          label: Text(tr('Photo')),
                          onDeleted: _sending ? null : () => setState(() => _photo = '')),
                    if (_photo.isNotEmpty && _voice.isNotEmpty) const SizedBox(width: 8),
                    if (_voice.isNotEmpty)
                      InputChip(
                          key: const Key('comment_voice_chip'),
                          avatar: const Icon(Icons.mic, size: 16),
                          label: Text(tr('Voice note')),
                          onDeleted: _sending ? null : () => setState(() => _voice = '')),
                  ]),
                ),
              if (_replyToId != null || _editId != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
                  child: Row(children: [
                    Expanded(
                      child: Text(
                          _editId != null
                              ? tr('Editing comment')
                              : '${tr('Replying to')} $_replyToName',
                          style: TextStyle(
                              fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    ),
                    IconButton(
                      key: const ValueKey('cancel-compose'),
                      icon: const Icon(Icons.close, size: 16),
                      onPressed: () => setState(() {
                        _replyToId = null;
                        _replyToName = null;
                        _editId = null;
                        _text.clear();
                      }),
                    ),
                  ]),
                ),
              const Divider(height: 1),
              MentionSuggestions(controller: _text),
              if (_pages.isNotEmpty && _editId == null) _identityBar(),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(children: [
                  if (_editId == null) ...[
                    if (_photosOk) IconButton(
                      key: const ValueKey('comment_attach_photo'),
                      tooltip: tr('Add a photo'),
                      icon: const Icon(Icons.photo_camera_outlined),
                      onPressed: _sending ? null : _attachPhoto,
                    ),
                    if (_voiceOk) IconButton(
                      key: const ValueKey('comment_attach_voice'),
                      tooltip: tr('Record a voice note'),
                      icon: Icon(_recording ? Icons.stop_circle_outlined : Icons.mic_none),
                      onPressed: _sending ? null : _attachVoice,
                    ),
                  ],
                  Expanded(
                    child: TextField(
                      controller: _text,
                      onChanged: (_) {
                        if (_notice != null) setState(() => _notice = null);
                      },
                      decoration: InputDecoration(
                          /* the identity is named on the bar above when there is one, so the hint
                             does not repeat it */
                          hintText: (_pages.isNotEmpty && _editId == null) || _meName.isEmpty
                              ? tr('Write a comment')
                              : '${tr('Comment as')} $_meName',
                          filled: true,
                          fillColor: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide.none),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 10),
                          isDense: true),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('send-comment'),
                    icon: _sending
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.send),
                    onPressed: _sending ? null : _send,
                  ),
                ]),
              ),
            ]),
          ),
        ));
  }
}

/// One choice in the identity picker: null is the person themselves.
class _IdentityPick {
  final ManagedPage? page;
  const _IdentityPick(this.page);
}

/// The small round picture an identity is drawn with, with the name's initial when there is none.
class _IdentityAvatar extends StatelessWidget {
  final String picture;
  final String name;
  final double size;
  const _IdentityAvatar({required this.picture, required this.name, this.size = 28});

  @override
  Widget build(BuildContext context) {
    final url = picture.trim();
    final initial = name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: url.isEmpty
            ? ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Center(
                    child: Text(initial,
                        style: TextStyle(fontSize: size * 0.45, fontWeight: FontWeight.w600))),
              )
            : CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => ColoredBox(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: Center(child: Text(initial, style: TextStyle(fontSize: size * 0.45))),
                ),
              ),
      ),
    );
  }
}

/// The comment the server wrote back, when its answer carries one, reduced to the fields a row is
/// drawn from. Null means the answer did not say - and then nothing is claimed about it.
Map<String, dynamic>? _answeredComment(Map? body) {
  if (body == null) return null;
  final data = body['data'];
  Object? raw;
  if (data is Map) raw = data['comment'] ?? data['data'];
  raw ??= body['comment'];
  if (raw is! Map) return null;
  final row = Map<String, dynamic>.from(raw);
  final out = <String, dynamic>{};
  void take(String key, List<String> from) {
    for (final k in from) {
      final v = row[k];
      if (v != null && '$v'.isNotEmpty) {
        out[key] = v;
        return;
      }
    }
  }

  take('author_name', const ['author_name', 'user_name', 'name']);
  take('author_picture', const ['author_picture', 'user_picture', 'picture']);
  take('author_id', const ['author_id', 'user_id', 'page_id']);
  take('text_plain', const ['text_plain', 'text', 'message']);
  take('text', const ['text', 'text_plain', 'message']);
  take('author_verified', const ['author_verified', 'user_verified']);
  final id = row['comment_id'] ?? row['id'];
  if (id != null && '$id'.isNotEmpty) out['comment_id'] = id;
  return out.isEmpty ? null : out;
}

/// Like / Reply row under a comment, with an optimistic like.
/// One comment's action row: the reaction control, Reply, and the reaction summary.
/// Public so a comment can be hosted outside the list (tests do exactly that).
class CommentActions extends StatefulWidget {
  final Map comment;
  final VoidCallback onReply;
  const CommentActions(
      {super.key, required this.comment, required this.onReply});

  @override
  State<CommentActions> createState() => _CommentActionsState();
}

class _CommentActionsState extends State<CommentActions> {
  late String? _reaction =
      isTrue(widget.comment['i_react']) ? (widget.comment['i_reaction']?.toString() ?? 'like') : null;
  late int _count =
      int.tryParse('${widget.comment['reactions_total_count'] ?? 0}') ?? 0;
  bool _busy = false;
  final ReactionStripController _strip = ReactionStripController();

  @override
  void dispose() {
    _strip.dismiss();
    super.dispose();
  }

  /* The site's own set, in its order. Every one of them can be picked on a comment: a comment is
     not limited to a like just because it is a comment. */
  static const _types = siteReactionTypes;

  (IconData, String, Color) _look(String? reaction) {
    switch (reaction) {
      case 'love':
        return (Icons.favorite, reactionLabel('love'), const Color(0xFFF3425F));
      case 'haha':
        return (Icons.emoji_emotions, reactionLabel('haha'), const Color(0xFFF7B125));
      case 'yay':
        return (Icons.sentiment_very_satisfied, reactionLabel('yay'), const Color(0xFFF7B125));
      case 'wow':
        return (Icons.sentiment_very_satisfied_outlined, reactionLabel('wow'), const Color(0xFFF7B125));
      case 'sad':
        return (Icons.sentiment_dissatisfied, reactionLabel('sad'), const Color(0xFFF7B125));
      case 'angry':
        return (Icons.sentiment_very_dissatisfied, reactionLabel('angry'), const Color(0xFFE9710F));
      case 'like':
        return (Icons.thumb_up, reactionLabel('like'), const Color(0xFF1877F2));
      default:
        return (Icons.thumb_up_outlined, tr('Like'), Colors.grey);
    }
  }

  /// Where the comment's own reaction button sits, so a burst starts on the button the finger used.
  Offset? _buttonAt;

  void _openPicker(BuildContext button) {
    if (_busy) return;
    final box = button.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      _buttonAt = box.localToGlobal(box.size.center(Offset.zero));
    }
    final anchor = box == null
        ? const Rect.fromLTWH(24, 400, 48, 28)
        : Rect.fromPoints(
            box.localToGlobal(Offset.zero),
            box.localToGlobal(Offset(box.size.width, box.size.height)));
    _strip.show(
      context,
      anchor: anchor,
      types: _types,
      selected: _reaction,
      look: (t) {
        final v = _look(t);
        return (icon: v.$1, color: v.$3, label: v.$2);
      },
      onPick: (t) => _send(t == _reaction ? null : t),
    );
  }

  /// Null means the reaction comes off. Anything else is the type he picked, sent as itself.
  Future<void> _send(String? type) async {
    if (_busy) return;
    final snapR = _reaction, snapC = _count;
    if (snapR == null && type != null) {
      /* the site's own picture, from the copy this build carries: a comment's burst is a small
         mark and must not wait on a network fetch to draw */
      final bytes = reactionPngBytes(type);
      showLikeBurst(context, _buttonAt,
          size: 90,
          reacting: true,
          icon: bytes == null
              ? reactionFace(type, 90, play: true)
              : Image.memory(bytes, width: 90, height: 90, fit: BoxFit.contain));
    }
    setState(() {
      _busy = true;
      if (type == null) {
        _reaction = null;
        _count = snapC > 0 ? snapC - 1 : 0;
      } else {
        _reaction = type;
        if (snapR == null) _count = snapC + 1;
      }
    });
    var ok = false;
    try {
      final r = await reactSender('feed/comment/react', {
        'id': widget.comment['comment_id'].toString(),
        if (type != null) 'reaction': type,
        if (type == null) 'remove': '1',
      });
      final b = r['body'];
      ok = r['statusCode'] == 200 && (b is! Map || b['status'] == 'success');
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) {
        _reaction = snapR;
        _count = snapC;
      } else {
        /* The site took it. The comment row is rebuilt from the server's map on the next poll, and
           that map still says he has no reaction, so the button fell back to a blue like while the
           summary showed the heart he had just given. Writing the answer back into the map is what
           keeps the two in step. */
        widget.comment['i_react'] = type != null;
        widget.comment['i_reaction'] = type;
        widget.comment['reactions_total_count'] = _count;
      }
    });
    if (!ok) showSnack(context, tr('Could not save your reaction'), retry: () => _send(type));
  }

  @override
  Widget build(BuildContext context) {
    final look = _look(_reaction);
    final label = reactionActionLabel(_reaction);
    return Row(children: [
      Builder(builder: (bctx) => TextButton.icon(
        key: ValueKey('cl-${widget.comment['comment_id']}'),
        onPressed: _busy ? null : () => _openPicker(bctx),
        icon: _reaction == null
            ? Icon(look.$1, size: 15, color: look.$3)
            : reactionFace(_reaction!, 15,
                play: _reaction == 'like',
                fallback: Icon(look.$1, size: 15, color: look.$3)),
        style: TextButton.styleFrom(
            minimumSize: const Size(0, 28),
            padding: const EdgeInsets.symmetric(horizontal: 8)),
        label: Text(_count > 0 ? '$label · $_count' : label,
            key: ValueKey('cll-${widget.comment['comment_id']}'),
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _reaction == null ? Colors.grey : look.$3)),
      )),
      TextButton(
        key: ValueKey('cr-${widget.comment['comment_id']}'),
        onPressed: widget.onReply,
        style: TextButton.styleFrom(
            minimumSize: const Size(0, 28),
            padding: const EdgeInsets.symmetric(horizontal: 8)),
        child: Text(tr('Reply'),
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ),
      const Spacer(),
      if (_count > 0)
        CommentReactionSummary(
          key: ValueKey('crs-${widget.comment['comment_id']}'),
          comment: widget.comment,
          total: _count,
        ),
    ]);
  }
}

const _commentReactionOrder = [
  'like',
  'love',
  'haha',
  'yay',
  'wow',
  'sad',
  'angry'
];

/// Per-type reaction counts of one comment: up to three picture chips of the most used types
/// and the total. Reads the site's own `reaction_<type>_count` fields; when the server sends
/// none, only the total is shown with the Like picture (it never invents types).
List<MapEntry<String, int>> commentReactionTypes(Map comment) {
  final out = <MapEntry<String, int>>[];
  for (final t in _commentReactionOrder) {
    final n = int.tryParse('${comment['reaction_${t}_count'] ?? 0}') ?? 0;
    if (n > 0) out.add(MapEntry(t, n));
  }
  out.sort((a, b) => b.value.compareTo(a.value));
  return out;
}

class CommentReactionSummary extends StatelessWidget {
  final Map comment;
  final int total;
  const CommentReactionSummary(
      {super.key, required this.comment, required this.total});

  @override
  Widget build(BuildContext context) {
    var types =
        commentReactionTypes(comment).map((e) => e.key).take(3).toList();
    if (types.isEmpty) {
      /* no per-type counts from the site: the reaction he actually gave is the honest picture, and
         only when there is none at all does the like picture stand in for the total */
      final mine = isTrue(comment['i_react']) ? comment['i_reaction']?.toString() : null;
      types = [if (mine != null && reactionPngBytes(mine) != null) mine else 'like'];
    }
    return Semantics(
      label: '$total',
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final t in types)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 2),
            /* the same picture the picker offered: the site's own, not a second set */
            child: SiteReactionImage(
                key: ValueKey('crs-icon-$t'), type: t, size: 16),
          ),
        const SizedBox(width: 2),
        Text('$total',
            key: const ValueKey('crs-total'),
            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(width: 8),
      ]),
    );
  }
}
