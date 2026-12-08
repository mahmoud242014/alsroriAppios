import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../utilities/profile_about.dart';

/// The profile's details block: counts, the four detail rows, and the friends grid. Everything here
/// comes from the site's about route. A section the viewer may not see says "Private" instead of
/// disappearing; a section that is visible but empty is left out; nothing is invented, so gender
/// reads as the site's own name, and work and education show no dates because the route has none.
class ProfileDetails extends StatelessWidget {
  final ProfileAbout about;
  final VoidCallback? onSeeAllFriends;
  final void Function(ProfileFriend)? onOpenFriend;

  const ProfileDetails({super.key, required this.about, this.onSeeAllFriends, this.onOpenFriend});

  @override
  Widget build(BuildContext context) {
    final a = about.about;
    final v = about.visible;
    final rows = <Widget>[];

    /* Personal details as their own labelled rows, the same shape as work and education, so
       three facts never arrive as one unlabelled run. A hidden fact carries its own mark. */
    rows.add(Padding(
      key: const Key('about_section_personal'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      child: Text(tr('Personal details'),
          style: const TextStyle(fontWeight: FontWeight.w700)),
    ));
    if (v.gender && a.gender.isNotEmpty) {
      rows.add(_row(context, Icons.wc_outlined, tr('Gender'), a.gender, 'gender'));
    } else if (!v.gender) {
      rows.add(_row(context, Icons.wc_outlined, tr('Gender'), tr('Private'), 'gender', private: true));
    }
    /* the age is labelled inside the row, so "21 November (27 سنة)" cannot read as a cut-off date */
    final birthday = a.birthdayAge > 0
        ? '${a.birthdayDate} (${a.birthdayAge} ${tr('age_years')})'
        : a.birthdayDate;
    if (v.birthday && birthday.isNotEmpty) {
      rows.add(_row(context, Icons.cake_outlined, tr('Birthday'), birthday, 'birthday'));
    } else if (!v.birthday) {
      rows.add(_row(context, Icons.cake_outlined, tr('Birthday'), tr('Private'), 'birthday', private: true));
    }
    if (v.relationship && a.relationshipLabel.isNotEmpty) {
      rows.add(_row(context, Icons.favorite_border, tr('Relationship'), a.relationshipLabel, 'relationship'));
    } else if (!v.relationship) {
      rows.add(_row(context, Icons.favorite_border, tr('Relationship'), tr('Private'), 'relationship', private: true));
    }

    if (v.work && (a.workTitle.isNotEmpty || a.workPlace.isNotEmpty)) {
      final value = [a.workTitle, a.workPlace].where((s) => s.isNotEmpty).join(' · ');
      rows.add(_row(context, Icons.work_outline, tr('Work'), value, 'work'));
    } else if (!v.work) {
      rows.add(_row(context, Icons.work_outline, tr('Work'), tr('Private'), 'work', private: true));
    }

    if (v.education && (a.educationMajor.isNotEmpty || a.educationSchool.isNotEmpty || a.educationClass.isNotEmpty)) {
      final value = [a.educationMajor, a.educationSchool, a.educationClass].where((s) => s.isNotEmpty).join(' · ');
      rows.add(_row(context, Icons.school_outlined, tr('Education'), value, 'education'));
    } else if (!v.education) {
      rows.add(_row(context, Icons.school_outlined, tr('Education'), tr('Private'), 'education', private: true));
    }

    if (v.location && (a.locationCity.isNotEmpty || a.locationHometown.isNotEmpty)) {
      final value = [a.locationCity, a.locationHometown].where((s) => s.isNotEmpty).join(' · ');
      rows.add(_row(context, Icons.place_outlined, tr('Location'), value, 'location'));
    } else if (!v.location) {
      rows.add(_row(context, Icons.place_outlined, tr('Location'), tr('Private'), 'location', private: true));
    }

    if (v.website && a.website.isNotEmpty) {
      rows.add(_row(context, Icons.link, tr('Links'), a.website, 'links'));
    } else if (!v.website) {
      rows.add(_row(context, Icons.link, tr('Links'), tr('Private'), 'links', private: true));
    }

    final social = <String>[
      for (final e in a.social.entries) '${e.key}: ${e.value}',
    ];
    if (v.social && social.isNotEmpty) {
      rows.add(_row(context, Icons.alternate_email, tr('Contact info'), social.join(' · '), 'contact'));
    } else if (!v.social) {
      rows.add(_row(context, Icons.alternate_email, tr('Contact info'), tr('Private'), 'contact', private: true));
    }

    final c = about.counts;
    return Column(
      key: const Key('profile_details'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Wrap(
            key: const Key('profile_counts'),
            spacing: 16,
            runSpacing: 4,
            children: [
              _count(context, 'friends', c.friends, tr('friends')),
              if (c.followers > 0) _count(context, 'followers', c.followers, tr('followers')),
              if (c.following > 0) _count(context, 'following', c.following, tr('following')),
              if (c.posts > 0) _count(context, 'posts', c.posts, tr('posts')),
              if (c.mutualFriends > 0)
                _count(context, 'mutual', c.mutualFriends, tr('mutual friends')),
            ],
          ),
        ),
        ...rows,
        if (about.friends.isNotEmpty) _friendsGrid(context),
      ],
    );
  }

  Widget _count(BuildContext context, String key, int n, String label) => Text(
        '$n $label',
        key: Key('profile_count_$key'),
        style: TextStyle(
            color: Theme.of(context).colorScheme.outline, fontWeight: FontWeight.w600),
      );

  Widget _row(BuildContext context, IconData icon, String label, String value, String key,
      {bool private = false}) {
    return Padding(
      key: Key('about_row_$key'),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.outline),
        const SizedBox(width: 10),
        Text('$label:', style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(width: 8),
        Expanded(
          child: private
              ? Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.lock_outline,
                      size: 14, color: Theme.of(context).colorScheme.outline),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      tr('Private'),
                      key: Key('about_value_$key'),
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.outline,
                          fontStyle: FontStyle.italic),
                    ),
                  ),
                ])
              : Text(value, key: Key('about_value_$key')),
        ),
      ]),
    );
  }

  Widget _friendsGrid(BuildContext context) {
    /* Three on the profile, the same limit the site shows: a long grid pushes
       everything else off the header. The rest are one tap away behind See all. */
    final shown = about.friends.take(3).toList();
    final more = about.friends.length > shown.length || about.friendsHasMore;
    return Padding(
        key: const Key('profile_friends_grid'),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Friends'), style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 0.9,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: [
              for (final f in shown)
                InkWell(
                  key: Key('profile_friend_${f.userId}'),
                  onTap: onOpenFriend == null ? null : () => onOpenFriend!(f),
                  child: Column(children: [
                    CircleAvatar(
                      radius: 26,
                      backgroundImage: f.picture.isEmpty
                          ? null
                          : CachedNetworkImageProvider(f.picture, maxWidth: 128),
                      child: f.picture.isEmpty ? const Icon(Icons.person_outline) : null,
                    ),
                    const SizedBox(height: 4),
                    Text(f.fullName.isNotEmpty ? f.fullName : f.userName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12)),
                    if (f.mutualCount > 0)
                      Text('${f.mutualCount} ${tr('mutual')}',
                          style: TextStyle(
                              fontSize: 10, color: Theme.of(context).colorScheme.outline)),
                  ]),
                ),
            ],
          ),
          if (more)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const Key('profile_friends_see_all'),
                onPressed: onSeeAllFriends,
                child: Text(tr('See all friends')),
              ),
            ),
        ]),
      );
  }
}
