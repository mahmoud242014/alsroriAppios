import 'package:flutter/material.dart';

// Import Third Party Packages
import 'package:easy_localization/easy_localization.dart';

// Import App Files
import '../../../utilities/functions.dart';
import '../../../utilities/presence.dart';
import '../../../widgets/profile_avatar.dart';
import '../../../widgets/snackbar.dart';
import '../../feed/profile_screen.dart' show connectSucceeded;

/// POST user/connect do=unblock (deployed token route). Success needs the explicit envelope (connectSucceeded).
/// Replaceable in tests. Never retried automatically; the button is disabled while a request is in flight.
Future<bool> Function(String userId) unblockApi = (id) async {
  try {
    final r = await sendAPIRequest('user/connect',
        method: 'POST', body: {'do': 'unblock', 'id': int.parse(id)});
    return connectSucceeded(r);
  } catch (_) {
    return false;
  }
};

class BlockedUserItem extends StatefulWidget {
  final Map<String, dynamic> user;
  final void Function(Map<String, dynamic> user) onUnblocked;

  const BlockedUserItem({
    super.key,
    required this.user,
    required this.onUnblocked,
  });

  @override
  State<BlockedUserItem> createState() => _BlockedUserItemState();
}

class _BlockedUserItemState extends State<BlockedUserItem> {
  bool isLoading = false;

  // API Call: unblockUser
  Future<void> unblockUser() async {
    if (isLoading) return;
    setState(() {
      isLoading = true;
    });
    final ok = await unblockApi('${widget.user['user_id']}');
    if (!mounted) return;
    setState(() {
      isLoading = false;
    });
    if (ok) {
      widget.onUnblocked(widget.user);
    } else {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(snackBarError(tr('Could not complete the action')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: ProfileAvatar(
        imageUrl: widget.user['user_picture'],
        isOnline: isOnlineNow(widget.user),
      ),
      title: Text(decodeHtmlEntities(widget.user['user_fullname'])),
      trailing: ElevatedButton(
        onPressed: isLoading ? null : unblockUser,
        style: ElevatedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(50)),
        ),
        child: isLoading
            ? const SizedBox(
                height: 18,
                width: 18,
                child: CircularProgressIndicator(strokeWidth: 2) /* theme color: white was invisible on the light button */,
              )
            : Text(tr("Unblock")),
      ),
    );
  }
}
