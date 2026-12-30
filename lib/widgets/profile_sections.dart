import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../utilities/arabic_digits.dart';
import '../utilities/profile_about.dart';
import '../utilities/ar_count.dart';

/// A labelled block of the profile: one heading, its rows, and See more when the list continues.
///
/// Every section draws through this one widget, so the headings cannot drift apart from each
/// other, and a section with nothing in it draws nothing at all rather than an empty heading.
class ProfileSection extends StatelessWidget {
  /// A stable name for the keys, so a test can find the section without depending on the Arabic
  /// heading or on the bundle having loaded.
  final String id;
  final String title;
  final List<Widget> children;
  final VoidCallback? onSeeMore;

  /// The owner's pencil. Null for anyone but the owner, so the control cannot be shown to a
  /// visitor by a flag going wrong somewhere else.
  final VoidCallback? onEdit;

  /// The words, resolved by the caller. A widget test passes its own map, so what it proves does
  /// not depend on the Arabic bundle having loaded.
  final String Function(String)? translate;

  const ProfileSection({
    super.key,
    required this.id,
    required this.title,
    required this.children,
    this.onSeeMore,
    this.onEdit,
    this.translate,
  });

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final t = translate ?? tr;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.72);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: Text(
              title,
              key: ValueKey('profile-section-$id'),
              style: theme.textTheme.titleSmall?.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                letterSpacing: 0,
              ),
            ),
          ),
          if (onEdit != null)
            IconButton(
              key: ValueKey('profile-section-edit-$id'),
              onPressed: onEdit,
              visualDensity: VisualDensity.compact,
              tooltip: t('Edit profile'),
              icon: Icon(Icons.edit_outlined, size: 18, color: muted),
            ),
        ]),
        ...children,
        if (onSeeMore != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: ValueKey('profile-section-more-$id'),
              onPressed: onSeeMore,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(t('See more'), style: const TextStyle(fontSize: 13.5)),
            ),
          ),
      ]),
    );
  }
}

/// True for a value the Arabic paragraph direction would reorder: a URL, an email, or a handle.
bool _isLatinValue(String value) {
  final v = value.trim();
  if (v.isEmpty) return false;
  final url = v.contains('://') || v.startsWith('www.') || v.startsWith('@');
  final email = RegExp(r'^[\w.+-]+@[\w-]+\.[\w.]+$').hasMatch(v);
  return url || email;
}

/// One line inside a section: an icon, a muted label, and the value.
class ProfileInfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const ProfileInfoRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.72);

    /* the label sits over its value instead of running into it: "الموقع: الهرم، الجيزة" as one
       sentence makes the eye read a paragraph where there is a field and an answer, and a long
       value wraps back under its own label */
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.06)),
        ),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color:
                theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(icon, size: 17, color: muted),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (label.isNotEmpty)
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12, height: 1.2, color: muted),
                ),
              const SizedBox(height: 2),
              Text(
                /* a URL, a handle or an address is laid out by the Arabic paragraph direction and
                   comes out with its slashes thrown to the wrong end ("/https://…"). Wrapping it
                   in a left-to-right isolate keeps the value exactly as typed while the row stays
                   RTL. Only those values: isolating Arabic prose would be pointless. */
                _isLatinValue(value) ? '\u2066$value\u2069' : value,
                style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 14,
                    height: 1.35,
                    fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ]),
    );
  }
}

/// The mutual-friends row: the faces first, then how many friends the two of you share.
///
/// It draws only when there are shared friends, because a row that says zero shared friends is
/// worse than no row: it tells a visitor the profile is empty when the site simply did not say.
class ProfileMutualFriendsRow extends StatelessWidget {
  final int count;
  final List<String> avatars;
  final ImageProvider Function(String url)? imageProvider;
  final VoidCallback? onTap;
  final String Function(String)? translate;

  /// Whether to count in Arabic. Null asks the screen's own locale; a test says it outright, since
  /// the harness has no Arabic localisations loaded.
  final bool? arabic;

  const ProfileMutualFriendsRow({
    super.key,
    required this.count,
    this.avatars = const [],
    this.imageProvider,
    this.onTap,
    this.translate,
    this.arabic,
  });

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    final t = translate ?? tr;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.72);
    final faces = avatars.where((a) => a.isNotEmpty).take(3).toList();

    return InkWell(
      key: const ValueKey('profile-mutual-row'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        child: Row(children: [
          if (faces.isNotEmpty)
            SizedBox(
              height: 28,
              width: 28.0 + (faces.length - 1) * 18,
              child: Stack(
                children: [
                  for (var i = 0; i < faces.length; i++)
                    PositionedDirectional(
                      start: i * 18,
                      child: Container(
                        padding: const EdgeInsets.all(1.5),
                        decoration: BoxDecoration(
                          color: theme.scaffoldBackgroundColor,
                          shape: BoxShape.circle,
                        ),
                        child: CircleAvatar(
                          radius: 12,
                          backgroundColor: theme.colorScheme.surfaceContainerHighest,
                          backgroundImage: imageProvider?.call(faces[i]),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (faces.isNotEmpty) const SizedBox(width: 10),
          Expanded(
            child: Text(
              /* the site's own rule, so the number reads the same in both places */
              arCount(count,
                  arabic: arabic ?? (Localizations.localeOf(context).languageCode == 'ar'),
                  one: t('mutual friend one'),
                  two: t('mutual friend two'),
                  few: t('mutual friends few'),
                  many: t('mutual friends many'),
                  plural: t('mutual friends'),
                  number: formatCount),
              key: const ValueKey('profile-mutual-text'),
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontSize: 13.5, color: muted),
            ),
          ),
        ]),
      ),
    );
  }
}

/// The bottom of the profile: who can see it, and the owner's way back into editing.
class ProfileFooter extends StatelessWidget {
  final bool mine;
  final VoidCallback? onEdit;

  final String Function(String)? translate;

  const ProfileFooter({super.key, required this.mine, this.onEdit, this.translate});

  @override
  Widget build(BuildContext context) {
    final t = translate ?? tr;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.72);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
      child: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.lock_outline, size: 14, color: muted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '${t('Privacy')}: ${t('Public')}',
              key: const ValueKey('profile-footer-privacy'),
              style: theme.textTheme.bodySmall
                  ?.copyWith(fontSize: 12.5, color: muted),
            ),
          ),
        ]),
        if (mine)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextButton(
              key: const ValueKey('profile-footer-edit'),
              onPressed: onEdit,
              child: Text(t('Edit profile')),
            ),
          ),
      ]),
    );
  }
}

/// Builds the labelled sections out of the site's own details payload, in his order:
/// Personal details, Links, Work, Contact info.
///
/// A section is built only from fields the site marked visible and actually filled, so a hidden
/// field can never leak through a section that decided to draw anyway.
List<Widget> profileDetailSections({
  required ProfileAbout about,
  required bool mine,
  VoidCallback? onSeeMore,
  VoidCallback? onEditPersonal,
  String Function(String)? translate,
}) {
  final t = translate ?? tr;
  final a = about.about;
  final v = about.visible;

  /* One value prints once on the whole card. His own profile had العمل and الدراسة printing the
     same line one above the other, and a work line repeating the end of the bio: the site's card
     compares every value with the ones already printed above it, and this does the same, across
     the sections rather than inside one of them. */
  final seen = <String>{};
  bool fresh(String value) {
    final key = value.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (key.isEmpty) return false;
    return seen.add(key);
  }

  String squash(String v) => v.trim().replaceAll(RegExp(r'\s+'), ' ');

  /* the bio is the first thing on the card, so anything it already says is already printed */
  final bio = squash(a.biography);
  bool saidInBio(String value) => bio.isNotEmpty && bio.contains(squash(value));

  /// النشاط: the three totals the site's own activity card prints. Photos and videos draw only
  /// when the payload carried a number for them, so a missing count is an absent row rather than
  /// a zero this client invented.
  /* The header's stat chips already print the post count. Printing it again on this card is the
     same number twice on one screen, so the card carries only the totals the header does not. */
  final activity = <Widget>[
    if (about.counts.photos != null)
      ProfileInfoRow(
          icon: Icons.photo_library_outlined,
          label: t('Photos'),
          value: formatCount(about.counts.photos!)),
    if (about.counts.videos != null)
      ProfileInfoRow(
          icon: Icons.videocam_outlined,
          label: t('Videos'),
          value: formatCount(about.counts.videos!)),
  ];

  final personal = <Widget>[
    if (v.gender && a.gender.trim().isNotEmpty)
      ProfileInfoRow(icon: Icons.wc_outlined, label: t('Gender'), value: a.gender.trim()),
    if (v.birthday && a.birthdayDate.trim().isNotEmpty)
      ProfileInfoRow(
        icon: Icons.cake_outlined,
        label: t('Birthday'),
        value: a.birthdayAge > 0
            ? '${a.birthdayDate.trim()} · ${formatCount(a.birthdayAge)}'
            : a.birthdayDate.trim(),
      ),
    if (v.relationship && a.relationshipLabel.trim().isNotEmpty)
      ProfileInfoRow(
          icon: Icons.favorite_border,
          label: t('Relationship'),
          value: a.relationshipLabel.trim()),
    if (v.location && a.locationCity.trim().isNotEmpty)
      ProfileInfoRow(
          icon: Icons.place_outlined, label: t('Location'), value: a.locationCity.trim()),
    if (v.location && a.locationHometown.trim().isNotEmpty)
      ProfileInfoRow(
          icon: Icons.home_outlined,
          label: t('Hometown'),
          value: a.locationHometown.trim()),
    if (v.education &&
        a.educationSchool.trim().isNotEmpty &&
        fresh([a.educationSchool.trim(), a.educationMajor.trim()]
            .where((s) => s.isNotEmpty)
            .join(' · ')) &&
        !saidInBio(a.educationSchool))
      ProfileInfoRow(
        icon: Icons.school_outlined,
        label: t('Education'),
        value: [a.educationSchool.trim(), a.educationMajor.trim()]
            .where((s) => s.isNotEmpty)
            .join(' · '),
      ),
  ];

  final work = <Widget>[
    if (v.work &&
        (a.workTitle.trim().isNotEmpty || a.workPlace.trim().isNotEmpty) &&
        !saidInBio(a.workTitle) &&
        !saidInBio(a.workPlace) &&
        fresh('${a.workTitle}|${a.workPlace}'))
      ProfileInfoRow(
        icon: Icons.work_outline,
        label: a.workTitle.trim().isEmpty ? t('Work') : a.workTitle.trim(),
        value: a.workPlace.trim(),
      ),
  ];

  final links = <Widget>[
    if (v.website && a.website.trim().isNotEmpty)
      ProfileInfoRow(icon: Icons.link, label: t('Website'), value: a.website.trim()),
    if (v.work && a.workUrl.trim().isNotEmpty && a.workUrl.trim() != a.website.trim())
      ProfileInfoRow(icon: Icons.link, label: t('Work'), value: a.workUrl.trim()),
  ];

  final contact = <Widget>[
    if (v.social)
      for (final e in a.social.entries)
        if (e.value.trim().isNotEmpty)
          ProfileInfoRow(
              icon: Icons.alternate_email, label: e.key, value: e.value.trim()),
  ];

  return [
    if (activity.isNotEmpty)
      ProfileSection(
          translate: translate, id: 'activity', title: t('Activity'), children: activity),
    ProfileSection(
      translate: translate,
      id: 'personal',
      title: t('Personal details'),
      children: personal,
      onEdit: mine ? onEditPersonal : null,
      onSeeMore: personal.length > 4 ? onSeeMore : null,
    ),
    ProfileSection(translate: translate, id: 'links', title: t('Links'), children: links, onSeeMore: onSeeMore),
    ProfileSection(translate: translate, id: 'work', title: t('Work'), children: work),
    ProfileSection(
        translate: translate,
        id: 'contact',
        title: t('Contact info'),
        children: contact,
        onSeeMore: contact.length > 4 ? onSeeMore : null),
  ];
}
