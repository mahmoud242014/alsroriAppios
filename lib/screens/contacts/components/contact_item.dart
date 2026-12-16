import 'package:flutter/material.dart';

// Import Third Party Packages
import 'package:auto_route/auto_route.dart';
import 'package:timeago_flutter/timeago_flutter.dart' as timeago;

// Import App Files
import '../../../utilities/functions.dart';
import '../../../utilities/presence.dart';
import '../../../utilities/timeago_locale/timeago_locale.dart';
import '../../../routes/router.gr.dart';
import '../../../widgets/profile_avatar.dart';
import '../../../widgets/family_badge.dart';

class ContactItem extends StatelessWidget {
  final Map<String, dynamic> user;
  final Function(dynamic)? onContactSelected;

  const ContactItem({
    super.key,
    required this.user,
    this.onContactSelected,
  });

  /// The person's name with the badges that belong beside it. Nothing is added when the
  /// route sends neither flag.
  Widget _name() => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(decodeHtmlEntities(user['user_fullname']),
                overflow: TextOverflow.ellipsis),
          ),
          if (isTrue(user['user_verified']) || familyFlagOf(user)) ...[
            const SizedBox(width: 4),
            VerifiedMarks(
                verified: isTrue(user['user_verified']),
                family: familyFlagOf(user),
                size: 15),
          ],
        ],
      );

  @override
  Widget build(BuildContext context) {
    final languageCode = Localizations.localeOf(context).languageCode;
    setLocaleMessagesForLocale(languageCode);
    final online = isOnlineNow(user);
    return InkWell(
      onTap: () {
        if (onContactSelected != null) {
          onContactSelected!(user);
        } else {
          context.router.push(ConversationRoute(userId: user['user_id'], user: user));
        }
      },
      child: online
          ? ListTile(
              leading: ProfileAvatar(
                imageUrl: user['user_picture'],
                isOnline: online,
              ),
              title: _name(),
            )
          : ListTile(
              leading: ProfileAvatar(
                imageUrl: user['user_picture'],
                isOnline: online,
              ),
              title: _name(),
              subtitle: (parseLastSeen(user['user_last_seen']) == null)
                  ? const SizedBox.shrink()
                  : Text(timeago.format(parseLastSeen(user['user_last_seen'])!, locale: languageCode)),
            ),
    );
  }
}
