import 'package:flutter/material.dart';

// Import Third Party Packages
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:cached_network_image/cached_network_image.dart';

// Import App Files
import '../providers/system_provider.dart';
import '../providers/theme_provider.dart';
import '../utilities/language_flag.dart';
import '../utilities/functions.dart';

class LanguageSelectionDialog extends ConsumerWidget {
  const LanguageSelectionDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final $system = ref.watch(systemProvider);

    return SimpleDialog(
      title: Text(tr("Select Language")),
      children: [
        for (var language in $system['languages'].values)
          ListTile(
            onTap: () async {
              final code = language['code'].split('_');
              await context.setLocale(Locale(code[0], code[1].toUpperCase()));
              await setSharedPref('x-lang', language['code']);
              Navigator.pop(context);
            },
            leading: languageFlag(language),
            title: Text(cleanServerText('${language['title'] ?? ''}')),
            trailing: (context.locale.languageCode == language['code'].split('_')[0]) ? const Icon(Icons.check) : null,
          ),
      ],
    );
  }
}

/// The dark/light switch for the screens before sign-in. It reads and writes the
/// same theme setting the app uses once signed in, so a choice made here is the
/// app's theme rather than a second one that fights it later.
class ThemeToggleButton extends ConsumerWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider).asData?.value ?? ThemeMode.system;
    final dark = mode == ThemeMode.dark ||
        (mode == ThemeMode.system &&
            MediaQuery.platformBrightnessOf(context) == Brightness.dark);
    return IconButton(
      key: const ValueKey('auth-theme-toggle'),
      tooltip: tr(dark ? 'Light mode' : 'Dark mode'),
      icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
      onPressed: () => ref
          .read(themeModeProvider.notifier)
          .setThemeMode(dark ? ThemeMode.light : ThemeMode.dark),
    );
  }
}
