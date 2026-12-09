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
  for (final key in const [
    'user_family_verified',
    'author_family_verified',
    'post_author_family_verified',
  ]) {
    if (_flag(object[key])) return true;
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

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: tr('Verified Al-Sorori family member'),
      child: Image.asset(asset,
          width: size,
          height: size,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, __, ___) => SizedBox(width: size, height: size)),
    );
  }
}

/// The marks that follow a name: the family badge first, then the blue tick, never merged into one
/// glyph. One widget so the order cannot drift between screens, and so the twelve places that draw
/// a tick today take a one-line change when their payload starts carrying the flag.
class VerifiedMarks extends StatelessWidget {
  final bool verified;
  final bool family;
  final double size;
  final Color color;
  const VerifiedMarks({
    super.key,
    this.verified = false,
    this.family = false,
    this.size = 15,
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
          if (mark) FamilyBadge(size: size),
          if (mark && verified) const SizedBox(width: 3),
          if (verified) Icon(Icons.verified, size: size, color: color),
        ]);
      },
    );
  }
}
