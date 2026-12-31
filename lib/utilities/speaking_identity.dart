import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/identity_provider.dart';
import '../providers/user_provider.dart';

/// Who the app speaks as right now, ready to draw: the page when one is active, the person otherwise.
///
/// The identity itself lives in [activeIdentityProvider]; this is the same value shaped for the
/// surfaces that draw a name and a face, so the header, the composer and the bar cannot disagree
/// about which one is speaking. One reader per surface, one place that decides.
class SpeakingIdentity {
  /// True while a page is the speaker: the profile it opens is the page's, not the person's.
  final bool isPage;

  /// The page's id while [isPage], empty otherwise.
  final String pageId;

  /// The name to draw, already resolved: a page's name, or the person's full name then username.
  final String name;

  /// The @handle, empty while a page speaks.
  final String username;

  /// The picture to draw: the page's logo, or the person's own.
  final String picture;

  const SpeakingIdentity({
    required this.isPage,
    required this.pageId,
    required this.name,
    required this.username,
    required this.picture,
  });
}

final speakingIdentityProvider = Provider<SpeakingIdentity>((ref) {
  final page = ref.watch(activeIdentityProvider);
  if (page != null) {
    return SpeakingIdentity(
      isPage: true,
      pageId: page.id,
      name: page.name,
      username: '',
      picture: page.picture,
    );
  }
  final user = ref.watch(userProvider);
  String field(String key) => (user[key] ?? '').toString();
  final full = field('user_fullname');
  return SpeakingIdentity(
    isPage: false,
    pageId: '',
    name: full.trim().isEmpty ? field('user_name') : full,
    username: field('user_name'),
    picture: field('user_picture'),
  );
});
