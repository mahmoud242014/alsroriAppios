import 'dart:math' show Random;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import 'family_badge.dart';
import 'music_card.dart';

import 'reaction_strip.dart' show reactionFace;

/// The viewer's chrome, in the shape the reference screens use: a header with the author, the time
/// and the music line, a round mute control, and a bottom bar with the reply pill and the quick
/// reactions. Kept apart from the viewer screen so each piece can be tested on its own.

/// Quick reactions offered in the bottom bar, in the reference order. The site's own reaction
/// vocabulary is what gets sent; these are the four that fit before the row scrolls.
const List<String> storyQuickReactions = ['love', 'like', 'haha'];

/// Large emoji offered in the reply sheet, three by two.
const List<String> storyReplyEmoji = ['😂', '😢', '❤️', '🙏', '😍', '🔥'];

class StoryHeader extends StatelessWidget {
  final String avatarUrl;
  /// Overrides [avatarUrl] when the caller already has a cached provider (avatars reuse the feed cache).
  final ImageProvider? avatarProvider;
  /// A page-specific control (the delete action on your own story) sits before the close button.
  final Widget? trailing;
  final String name;
  final String timeLabel; // "10h"
  final String musicTitle;
  final String musicArtist;

  /// The author's marks, from the same payload the rest of the app reads: the family A
  /// first, then the blue tick.
  final bool verified;
  final bool family;

  /// The site's structured music object, when the story carries one.
  final Map? music;
  final VoidCallback? onMusic;
  final VoidCallback? onMenu;
  final VoidCallback? onClose;
  final bool muted;
  final VoidCallback? onToggleMute;

  const StoryHeader({
    super.key,
    required this.avatarUrl,
    required this.name,
    required this.timeLabel,
    this.avatarProvider,
    this.trailing,
    this.musicTitle = '',
    this.musicArtist = '',
    this.verified = false,
    this.family = false,
    this.music,
    this.onMusic,
    this.onMenu,
    this.onClose,
    this.muted = false,
    this.onToggleMute,
  });

  @override
  Widget build(BuildContext context) {
    final musicLine = [musicTitle, musicArtist].where((s) => s.isNotEmpty).join(', ');
    return Column(
      key: const Key('story_header'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          CircleAvatar(
            radius: 18,
            backgroundImage: avatarProvider ?? (avatarUrl.isEmpty ? null : NetworkImage(avatarUrl)),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: name, style: const TextStyle(fontWeight: FontWeight.w600)),
                if (verified || family)
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(start: 4),
                      child: VerifiedMarks(verified: verified, family: family, size: 14),
                    ),
                  ),
                if (timeLabel.isNotEmpty)
                  TextSpan(text: '  $timeLabel', style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white),
            ),
          ),
          const SizedBox(width: 6),
          if (onToggleMute != null)
            IconButton(
              key: const Key('story_mute'),
              visualDensity: VisualDensity.compact,
              tooltip: muted ? tr('Unmute') : tr('Mute'),
              icon: Icon(muted ? Icons.volume_off : Icons.volume_up, color: Colors.white, size: 20),
              onPressed: onToggleMute,
            ),
          if (trailing != null) trailing!,
          if (onMenu != null)
            IconButton(
              key: const Key('story_menu'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.more_horiz, color: Colors.white),
              onPressed: onMenu,
            ),
          IconButton(
            key: const Key('story_close'),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close, color: Colors.white),
            onPressed: onClose,
          ),
        ]),
        if (music != null)
          Padding(
            padding: const EdgeInsets.only(left: 44, top: 2, right: 8),
            child: MusicCard(key: const Key('story_music'), music: music!),
          )
        else if (musicLine.isNotEmpty)
          InkWell(
            key: const Key('story_music'),
            onTap: onMusic,
            child: Padding(
              padding: const EdgeInsets.only(left: 44, top: 2, right: 8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.graphic_eq, size: 13, color: Colors.white),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(musicLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 12)),
                ),
                const Icon(Icons.keyboard_arrow_down, size: 16, color: Colors.white70),
              ]),
            ),
          ),
      ],
    );
  }
}

/// Repost, the reply pill and the quick reactions. The repost control has no server route today,
/// so it is shown disabled and says so when tapped instead of pretending to work.
class StoryBottomBar extends StatelessWidget {
  final VoidCallback? onRepost; // null = not available yet
  final VoidCallback? onMessage;
  final ValueChanged<String>? onReact;
  final String? picked; // the reaction already sent, highlighted
  /// The reaction set to offer; the viewer passes the site's own list, site order.
  final List<String> types;
  /// How one reaction is drawn; the viewer supplies the coloured icon fallback the app uses elsewhere.
  final Widget Function(String type) face;

  const StoryBottomBar({
    super.key,
    this.onRepost,
    this.onMessage,
    this.onReact,
    this.picked,
    this.types = storyQuickReactions,
    this.face = _defaultFace,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      key: const Key('story_bottom_bar'),
      children: [
        IconButton(
          key: const Key('story_repost'),
          tooltip: onRepost == null ? tr('Repost is not available yet') : tr('Repost'),
          onPressed: onRepost,
          icon: Icon(Icons.repeat, color: onRepost == null ? Colors.white38 : Colors.white),
        ),
        /* no pill when the site has story replies switched off: nothing to tap */
        if (onMessage != null)
          Expanded(
          child: GestureDetector(
            key: const Key('story_message_pill'),
            onTap: onMessage,
            child: Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(
                color: Colors.white12,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: Colors.white24),
              ),
              child: Text(tr('Send message'), style: const TextStyle(color: Colors.white70)),
            ),
          ),
        )
        else
          const Spacer(),
        const SizedBox(width: 6),
        /* the site's full reaction set can be wider than a narrow phone, so the row scrolls in a
           fixed slot; the pill keeps the rest of the width */
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 132),
          child: SizedBox(
          height: 44,
          child: SingleChildScrollView(
            key: const Key('story_quick_reactions'),
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final type in types)
                GestureDetector(
                  key: Key('story_react_$type'),
                  onTap: onReact == null ? null : () => onReact!(type),
                  child: Container(
                    key: picked == type ? Key('story_react_picked_$type') : null,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: picked == type ? Colors.white24 : Colors.transparent,
                      shape: BoxShape.circle,
                    ),
                    child: face(type),
                  ),
                ),
            ]),
          ),
        ),
        ),
      ],
    );
  }
}

Widget _defaultFace(String type) => reactionFace(type, 26);

/// Reaction icons rising over the media after a quick reaction is tapped.
class FloatingReactions extends StatefulWidget {
  /// Increment to fire another burst.
  final int trigger;
  final String type;
  const FloatingReactions({super.key, required this.trigger, required this.type});

  @override
  State<FloatingReactions> createState() => _FloatingReactionsState();
}

class _FloatingReactionsState extends State<FloatingReactions> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  final List<double> _drift = List.generate(3, (_) => (Random().nextDouble() - 0.5) * 40);

  @override
  void initState() {
    super.initState();
    // A viewer that mounts already carrying a burst (the reaction was tapped while the chrome was
    // being built) still plays it once.
    if (widget.trigger > 0) _c.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant FloatingReactions old) {
    super.didUpdateWidget(old);
    if (widget.trigger != old.trigger) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          if (_c.value == 0 || _c.value == 1) return const SizedBox.shrink();
          return Stack(
            key: const Key('story_floating_reactions'),
            children: [
              for (var i = 0; i < 3; i++)
                Positioned(
                  right: 28 + _drift[i],
                  bottom: 90 + (_c.value * (120 + i * 30)),
                  child: Opacity(
                    opacity: (1 - _c.value).clamp(0.0, 1.0),
                    child: Transform.scale(scale: 0.8 + 0.4 * i, child: reactionFace(widget.type, 24 + i * 6)),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The reply sheet: the story dims, a 3x2 grid of large emoji sits in the middle, the privacy line
/// sits above the keyboard, and the field carries the author's avatar, a sticker button and send.
class StoryReplySheet extends StatefulWidget {
  final String name; // whose story it is, for the privacy line
  final String avatarUrl; // the author's own avatar
  final ValueChanged<String>? onEmoji;
  final ValueChanged<String>? onSend;
  final VoidCallback? onSticker;
  /// Set when the sheet's owner (the reply box) holds the text, so a failed send keeps it.
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool sending;

  const StoryReplySheet({
    super.key,
    required this.name,
    required this.avatarUrl,
    this.onEmoji,
    this.onSend,
    this.onSticker,
    this.controller,
    this.focusNode,
    this.sending = false,
  });

  @override
  State<StoryReplySheet> createState() => _StoryReplySheetState();
}

class _StoryReplySheetState extends State<StoryReplySheet> {
  TextEditingController? _own;
  TextEditingController get _text => widget.controller ?? (_own ??= TextEditingController());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const Key('story_reply_sheet'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 18,
            runSpacing: 10,
            children: [
              for (var i = 0; i < storyReplyEmoji.length; i++)
                GestureDetector(
                  key: Key('story_reply_emoji_$i'),
                  onTap: widget.onEmoji == null ? null : () => widget.onEmoji!(storyReplyEmoji[i]),
                  child: Text(storyReplyEmoji[i], style: const TextStyle(fontSize: 34)),
                ),
            ],
          ),
        ),
        Text(
          tr('story_only_visible', namedArgs: {'name': widget.name}),
          key: const Key('story_reply_note'),
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
        const SizedBox(height: 6),
        Row(children: [
          const SizedBox(width: 8),
          CircleAvatar(
              radius: 16,
              backgroundImage: widget.avatarUrl.isEmpty ? null : NetworkImage(widget.avatarUrl)),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              key: const Key('story_reply_field'),
              controller: _text,
              focusNode: widget.focusNode,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: tr('Send message'),
                hintStyle: const TextStyle(color: Colors.white54),
                filled: true,
                fillColor: Colors.white12,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                suffixIcon: IconButton(
                  key: const Key('story_reply_sticker'),
                  icon: const Icon(Icons.emoji_emotions_outlined, color: Colors.white70),
                  onPressed: widget.onSticker,
                ),
              ),
            ),
          ),
          IconButton(
            key: const Key('story_reply_send'),
            icon: widget.sending
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.send, color: Colors.white),
            onPressed: widget.sending
                ? null
                : () {
                    final t = _text.text.trim();
                    if (t.isEmpty) return;
                    widget.onSend?.call(t);
                    if (widget.controller == null) _text.clear();
                  },
          ),
        ]),
        const SizedBox(height: 6),
      ],
    );
  }
}

/// "now", "5m", "10h", "3d" for a story's own time value. Empty when the payload carries none, so the
/// header simply leaves the time out instead of inventing one.
String storyTimeLabel(dynamic raw, {DateTime? now}) {
  if (raw == null) return '';
  final s = raw.toString().trim();
  if (s.isEmpty) return '';
  DateTime? t;
  final n = int.tryParse(s);
  if (n != null && n > 0) {
    t = DateTime.fromMillisecondsSinceEpoch(n > 100000000000 ? n : n * 1000, isUtc: true).toLocal();
  } else {
    final p = DateTime.tryParse(s.replaceFirst(' ', 'T'));
    t = p == null ? null : (p.isUtc ? p.toLocal() : p);
  }
  if (t == null) return '';
  final d = (now ?? DateTime.now()).difference(t);
  if (d.isNegative || d.inMinutes < 1) return 'now';
  if (d.inHours < 1) return '${d.inMinutes}m';
  if (d.inDays < 1) return '${d.inHours}h';
  if (d.inDays < 7) return '${d.inDays}d';
  return '${(d.inDays / 7).floor()}w';
}
