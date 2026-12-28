import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../utilities/app_icon_service.dart';
import '../../utilities/app_icons.dart';

/// The home-screen icon a member picks, and the logo the app draws for it.
///
/// The grid is built from the keys the account lists, so a variant the site adds later shows up
/// here without a build; when the account cannot be reached the app's own list is used, which is
/// the same seven. Every icon is open: the site neither sells nor gates them, so the app must not
/// put a lock on one that nobody can lift.
class AppIconScreen extends StatefulWidget {
  const AppIconScreen({super.key});

  @override
  State<AppIconScreen> createState() => _AppIconScreenState();
}

class _AppIconScreenState extends State<AppIconScreen> {
  late String _chosen = AppIconService.current;
  bool _saving = false;
  List<String> _options = kAppIcons.map((i) => i.key).toList();
  final Map<String, bool> _locked = {for (final i in kAppIcons) i.key: i.locked};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final options = await AppIconService.loadRemote();
    if (!mounted) return;
    setState(() {
      _chosen = AppIconService.current;
      if (options != null && options.isNotEmpty) {
        final keys = options
            .map(AppIconService.fromServerKey)
            .where((k) => kAppIcons.any((i) => i.key == k))
            .toList();
        if (keys.isNotEmpty) _options = keys;
      }
    });
  }

  bool _isLocked(String key) => _locked[key] ?? false;

  void _pick(String key) {
    if (_isLocked(key)) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(tr('This icon is locked'))));
      return;
    }
    setState(() => _chosen = key);
  }

  Future<void> _save() async {
    final option = appIconByKey(_chosen);
    if (option.androidAlias != null) {
      /* Android swaps the launcher entry, and some launchers close the app while they do it, so
         the member is told before it happens rather than after */
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Change the app icon?')),
          content: Text(tr('On some phones the app closes and opens again while the icon changes.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Change'))),
          ],
        ),
      );
      if (go != true) return;
    }
    setState(() => _saving = true);
    final stored = await AppIconService.save(_chosen);
    await AppIconService.applyPlatform(_chosen);
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(stored
            ? tr('Saved')
            : tr('Saved on this phone. The account will take it when it can be reached.')),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    return Scaffold(
      appBar: AppBar(title: Text(tr('App icon'))),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
              Text(tr('Choose the icon for your device home screen.'),
                  style: TextStyle(fontSize: 14, color: ink.withValues(alpha: 0.6))),
              const SizedBox(height: 16),
              GridView.count(
                key: const Key('app_icon_grid'),
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.15,
                children: [for (final key in _options) _tile(key)],
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                key: const Key('app_icon_save'),
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                /* the theme's own font, or the word comes out as empty boxes in Arabic */
                child: Text(_saving ? tr('Saving…') : tr('Save'),
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _tile(String key) {
    final option = appIconByKey(key);
    final selected = key == _chosen;
    final locked = _isLocked(key);
    final ring = Theme.of(context).colorScheme.primary;
    final ink = Theme.of(context).colorScheme.onSurface;
    return InkWell(
      key: ValueKey('app_icon_$key'),
      borderRadius: BorderRadius.circular(18),
      onTap: () => _pick(key),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
              color: selected ? ring : Theme.of(context).dividerColor, width: selected ? 2 : 1),
        ),
        padding: const EdgeInsets.all(12),
        child: Stack(children: [
          Align(
            alignment: Alignment.centerLeft,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.asset(option.asset, width: 78, height: 78, fit: BoxFit.cover),
            ),
          ),
          if (selected)
            Align(
              alignment: Alignment.topRight,
              child: Icon(Icons.radio_button_checked, size: 22, color: ring),
            ),
          if (locked)
            Align(
              alignment: Alignment.topRight,
              child: Icon(Icons.lock_outline, size: 20, color: ink.withValues(alpha: 0.45)),
            ),
          Align(
            alignment: Alignment.bottomLeft,
            child: Text(
              Localizations.localeOf(context).languageCode == 'ar'
                  ? option.labelAr
                  : option.labelEn,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ]),
      ),
    );
  }
}
