import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'chat_reaction_face.dart' show chatReactionFace;

/// One face in the chat reaction picker.
///
/// [enabled] is the site's `reactions_enabled` map when the settings payload
/// carries one, so the face is the site's own image; without it the app's own
/// icon for that type is drawn and the picker still has every type on it.
class ReactionIconButton extends StatelessWidget {
  final Map<String, dynamic> message;
  final Map<String, dynamic> reaction;
  final dynamic enabled;
  final Function onReact;

  const ReactionIconButton({
    super.key,
    required this.message,
    required this.reaction,
    required this.onReact,
    this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    final type = '${reaction['reaction'] ?? ''}';
    final isUserReaction =
        message['i_react'] == true && message['i_reaction'] == type;
    return InkWell(
      key: ValueKey('chat_react_$type'),
      onTap: () {
        HapticFeedback.lightImpact();
        Navigator.of(context).pop();
        onReact(message['message_id'], reaction);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
        child: Row(
          children: [
            Column(
              children: [
                chatReactionFace(enabled ?? reaction, type, 30),
                (isUserReaction)
                    ? Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Icon(Icons.circle,
                            size: 5,
                            color: Theme.of(context).colorScheme.primary),
                      )
                    : const SizedBox(height: 8),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
