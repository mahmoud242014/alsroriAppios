import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_provider.dart';

/// app/settings carries family_verification {enabled, badges_visible}. Missing means not shipped yet,
/// so nothing is drawn rather than a mark appearing for everybody.
final familyFlagsProvider = Provider<Map<String, dynamic>>((ref) {
  final data = ref.watch(appProvider).value;
  final flags = data?['family_verification'];
  return flags is Map ? Map<String, dynamic>.from(flags) : const {};
});

bool _flag(dynamic v) {
  if (v == true) return true;
  if (v is num) return v != 0;
  final s = (v ?? '').toString().trim().toLowerCase();
  return s == '1' || s == 'true' || s == 'yes';
}

/// Whether family badges may be drawn at all. badges_visible 0 hides every badge without changing
/// what is stored; a value the site has not sent yet counts as visible, because the per-person flag
/// is what decides in that case.
bool familyBadgesVisible(Map<String, dynamic> flags) {
  if (flags.isEmpty) return true;
  return _flag(flags['badges_visible'] ?? 1);
}

/// Whether the request screens and the signup question are open. enabled 0 hides them and never
/// hides a badge somebody already earned.
bool familyRequestsOpen(Map<String, dynamic> flags) => _flag(flags['enabled']);

/// The family flag that sits beside the blue tick in the site's payloads: the site sends
/// user_family_verified, author_family_verified or post_author_family_verified next to the
/// matching *_verified key. A missing key is 0.
bool familyFlagOf(dynamic object) {
  if (object is! Map) return false;
  // Every route names the author its own way, so the pairing is what matters: any `<prefix>_verified`
  // on this object pairs with `<prefix>_family_verified`. That is what makes the mark follow the
  // person on the feed, in comments and in chat without a new key name per screen.
  for (final key in object.keys) {
    final k = '$key';
    if (!k.endsWith('_verified') || k.contains('family')) continue;
    final prefix = k.substring(0, k.length - '_verified'.length);
    if (_flag(object['${prefix}_family_verified'])) return true;
  }
  for (final key in const [
    'user_family_verified',
    'author_family_verified',
    'post_author_family_verified',
    // The site has shipped the same flag under these names on some routes; a
    // mark should not depend on which spelling a payload happens to use.
    'family_verified',
    'family_verified_flag',
    'is_family_verified',
    'user_family_badge',
    'family_badge',
  ]) {
    if (_flag(object[key])) return true;
  }
  // A post, a comment or a conversation can carry the person one level down.
  for (final holder in const [
    'user',
    'author',
    'publisher',
    'post_author',
    'owner',
    'recipient',
  ]) {
    final v = object[holder];
    if (v is Map && familyFlagOf(v)) return true;
  }
  final recipients = object['recipients'];
  if (recipients is List) {
    for (final r in recipients) {
      if (r is Map && familyFlagOf(r)) return true;
    }
  }
  return false;
}

/// Whether the app may draw family badges right now. The value comes from app/settings
/// (badges_visible) and is pushed here once by the shell, so a row deep inside a list does not have
/// to reach for a provider to know whether it may draw a mark. Defaults to allowed; the per-person
/// flag still decides, so nothing appears for anybody until the site sends the flag.
final ValueNotifier<bool> familyBadgesAllowed = ValueNotifier<bool>(true);

/// The site's own mark for a verified Al-Sorori family member: the "A" asset, bundled so a row
/// never waits on the network for it.
class FamilyBadge extends StatelessWidget {
  final double size;
  const FamilyBadge({super.key, this.size = 15});

  static const String asset = 'assets/images/brand/family_badge_a.png';

  /// What a tap on the mark says. Short, in the site's own register, and the
  /// same words wherever the mark is drawn.
  static String dialogTitle(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'ar'
          ? 'شارة عائلة السروري'
          : 'Alsorori family badge';

  static String dialogBody(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'ar'
          ? 'هذا الحساب موثّق بأنه من عائلة السروري.'
          : 'This account is confirmed to be from the Al-Sorori family.';

  static String dialogClose(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'ar' ? 'حسناً' : 'OK';

  /// The confirmation the mark stands for: tapping it explains what it means
  /// rather than doing nothing.
  static Future<void> explain(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const ValueKey('family_badge_dialog'),
        title: Row(mainAxisSize: MainAxisSize.min, children: [
          const FamilyBadge(size: 22),
          const SizedBox(width: 8),
          Flexible(
            child: Text(dialogTitle(dialogContext),
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
        ]),
        content: Text(dialogBody(dialogContext)),
        actions: [
          TextButton(
            key: const ValueKey('family_badge_dialog_close'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(dialogClose(dialogContext)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: tr('Verified Al-Sorori family member'),
      button: true,
      child: GestureDetector(
        key: ValueKey('family_badge_tap-$size'),
        behavior: HitTestBehavior.opaque,
        onTap: () => explain(context),
        /* The asset is a tall narrow glyph (125x176 inside its 192 square), so it is fitted
           rather than stretched: a square box would squash the A into an unreadable sliver. */
        child: Image.asset(asset,
            width: size,
            height: size,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, __, ___) => SizedBox(width: size, height: size)),
      ),
    );
  }
}

/// The author line as the site draws it: the A badge first, then the name, then the blue check
/// beside it. One widget so the order and the sizes cannot drift between the feed header, the reel
/// player and the other post headers.
class AuthorLine extends StatelessWidget {
  final String name;
  final bool verified;
  final bool family;
  final TextStyle? style;

  /// The site draws the A at 18 px in the feed header and 16 px on the reel player.
  final double badgeSize;
  final double tickSize;
  final Color color;
  final int maxLines;

  const AuthorLine({
    super.key,
    required this.name,
    this.verified = false,
    this.family = false,
    this.style,
    this.badgeSize = 18,
    this.tickSize = 15,
    this.color = const Color(0xFF1877F2),
    this.maxLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: familyBadgesAllowed,
      builder: (context, allowed, _) {
        final mark = family && allowed;
        return Row(mainAxisSize: MainAxisSize.min, children: [
          if (mark) ...[
            FamilyBadge(size: badgeSize),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(name,
                maxLines: maxLines,
                overflow: TextOverflow.ellipsis,
                style: style),
          ),
          if (verified)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4),
              child: Icon(Icons.verified, size: tickSize, color: color),
            ),
        ]);
      },
    );
  }
}

/// The marks that follow a name: the family badge first, then the blue tick, never merged into one
/// glyph. One widget so the order cannot drift between screens, and so the twelve places that draw
/// a tick today take a one-line change when their payload starts carrying the flag.
/// What a tap on the badge says, in plain words. One place decides it, so the profile, the
/// header and any other surface explain the same mark the same way.
({String title, String body}) badgeExplainer({required bool verified, required bool family}) {
  if (verified && family) {
    return (
      title: 'Verified account',
      body: 'Al-Sorori has confirmed this is the real account of the person it names, and that they are a member of the Al-Sorori family.'
    );
  }
  if (verified) {
    return (
      title: 'Verified account',
      body: 'Al-Sorori has confirmed this is the real account of the person it names.'
    );
  }
  return (
    title: 'Al-Sorori family',
    body: 'This account belongs to a member of the Al-Sorori family whose identity the site has checked.'
  );
}

class VerifiedMarks extends StatelessWidget {
  final bool verified;
  final bool family;

  /// The blue tick's size. The A is drawn a little larger, because it is a narrow glyph that
  /// reads as a smudge at tick size.
  final double size;
  final double? badgeSize;
  final Color color;
  const VerifiedMarks({
    super.key,
    this.verified = false,
    this.family = false,
    this.size = 15,
    this.badgeSize,
    this.color = const Color(0xFF2078F4),
  });

  @override
  Widget build(BuildContext context) {
    if (!verified && !family) return const SizedBox.shrink();
    return ValueListenableBuilder<bool>(
      valueListenable: familyBadgesAllowed,
      builder: (context, allowed, _) {
        final mark = family && allowed;
        if (!verified && !mark) return const SizedBox.shrink();
        return Row(mainAxisSize: MainAxisSize.min, children: [
          if (mark) FamilyBadge(size: badgeSize ?? size + 4),
          if (mark && verified) const SizedBox(width: 3),
          if (verified) Icon(Icons.verified, size: size, color: color),
        ]);
      },
    );
  }
}
