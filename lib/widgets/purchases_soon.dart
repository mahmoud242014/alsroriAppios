import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// A purchase the app cannot take yet.
///
/// The button stays on screen, disabled, with one line under it saying why. Hiding it makes a paid
/// post read as a post with nothing inside; leaving it live makes it look broken the moment it does
/// nothing. A disabled button and a sentence is the only honest third option.
class PurchasesSoon extends StatelessWidget {
  const PurchasesSoon({super.key, required this.label, this.name = 'purchase_soon'});

  /// The words the live button would carry, so the person sees what is coming.
  final String label;

  /// The key the live button uses, kept apart from it: a test that taps the real one must not find
  /// this one by accident.
  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      FilledButton.icon(
        key: ValueKey('${name}_soon'),
        onPressed: null,
        /* the theme's disabled pair is a light fill under a light label on some surfaces: a pill
           with nothing readable in it. The colours are set here so the words are always there. */
        style: FilledButton.styleFrom(
          disabledBackgroundColor: scheme.surfaceContainerHighest,
          disabledForegroundColor: scheme.onSurfaceVariant,
        ),
        icon: const Icon(Icons.lock_clock, size: 17),
        label: Text(label, textAlign: TextAlign.center),
      ),
      const SizedBox(height: 6),
      Text(
        tr('Buying from the app is coming soon.'),
        key: const ValueKey('purchase_soon_note'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
      ),
    ]);
  }
}
