import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// Import Third Party Packages
import 'package:audioplayers/audioplayers.dart';

// Import App Files
import 'hero_dialog_route.dart';
import 'hero_dialog_message.dart';

/// The long-press tick. One player for the whole app, opened the first time a bubble is held:
/// a player per bubble meant a native player for every message in a conversation, created whether
/// or not anything was ever pressed, and it made the bubble non-immutable as well.
AudioPlayer? _bubbleSound;

Future<void> playBubbleSound() async {
  try {
    await (_bubbleSound ??= AudioPlayer()).play(AssetSource('sounds/bubble.mp3'));
  } catch (_) {/* a sound that will not play must not stop the sheet */}
}

/// Drops the shared player, so a test or a closed conversation does not keep a decoder open.
Future<void> releaseBubbleSound() async {
  final player = _bubbleSound;
  _bubbleSound = null;
  try {
    await player?.dispose();
  } catch (_) {}
}

class MessageBubble extends StatelessWidget {
  final Map<String, dynamic> message;
  final bool isCurrentUser;
  final Widget child;
  final Map<String, dynamic> reactions;
  final bool hasReactions;
  final Function onReact;
  final Function? onCopy;
  final Function? onDelete;
  final GlobalKey bubbleKey = GlobalKey();

  MessageBubble({
    super.key,
    required this.message,
    required this.isCurrentUser,
    required this.child,
    required this.reactions,
    required this.hasReactions,
    required this.onReact,
    this.onCopy,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: bubbleKey,
      onLongPress: () async {
        final RenderBox? renderBox = bubbleKey.currentContext?.findRenderObject() as RenderBox?;
        final Offset originalPosition = renderBox?.localToGlobal(Offset.zero) ?? Offset.zero;
        final Size originalSize = renderBox?.size ?? Size.zero;
        HapticFeedback.lightImpact();
        await playBubbleSound();
        Navigator.of(context).push(
          HeroDialogRoute(
            builder: (context) => HeroDialogMessage(
              message: message,
              isCurrentUser: isCurrentUser,
              reactions: reactions,
              onReact: onReact,
              onCopy: onCopy,
              onDelete: onDelete,
              originalPosition: originalPosition,
              originalSize: originalSize,
              child: child,
            ),
          ),
        );
      },
      child: Hero(
        tag: message['message_id'],
        child: child,
      ),
    );
  }
}
