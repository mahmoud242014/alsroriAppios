import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// The signup question about the family, asked once and skippable.
///
/// It runs after the account exists and the app is already on the home screen, so nothing here can
/// block registration: "No" is a real answer that is recorded, and closing the sheet records
/// nothing at all.
Future<void> showFamilyPrompt(BuildContext context,
    {required Future<void> Function() onYes,
    required Future<void> Function() onNo}) async {
  final answer = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (context) => AlertDialog(
      key: const Key('family_prompt'),
      content: Text(tr('Are you part of the Al-Sorori family?')),
      actions: [
        TextButton(
          key: const Key('family_prompt_no'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(tr('No')),
        ),
        TextButton(
          key: const Key('family_prompt_yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(tr('Yes')),
        ),
      ],
    ),
  );
  if (answer == true) {
    await onYes();
  } else if (answer == false) {
    await onNo();
  }
}
