import 'functions.dart';
import '../widgets/family_badge.dart';

/// The profile's details: GET feed/profile/about, with user_id or username as the parameter. Read-only.
///
/// Rules from the website agent that this client keeps:
/// - a section the viewer may not see comes back null in `about` and false in `visible`, so the UI
///   shows a "Private" placeholder for it instead of dropping the row silently;
/// - gender is shown with the name the site gives, never mapped from an id here;
/// - work and education carry no dates, so nothing here invents them;
/// - a 400 means bad parameters and a 404 means the profile is missing or blocked.
///
/// Replaceable in tests.
Future<Map<String, dynamic>> Function(String path, {Map<String, String>? query})
    profileAboutApi = (path, {Map<String, String>? query}) =>
        sendAPIRequest(path, queryParameters: query);

Duration profileAboutTimeout = const Duration(seconds: 20);

int _i(dynamic v) =>
    v is int ? v : (v is num ? v.toInt() : int.tryParse('$v') ?? 0);
String _s(dynamic v) => v == null ? '' : '$v';
bool _b(dynamic v) => v is bool
    ? v
    : (v is num ? v != 0 : '$v'.toLowerCase() == 'true' || '$v' == '1');

class AboutVisibility {
  final bool gender,
      birthday,
      relationship,
      work,
      education,
      location,
      website,
      social;
  const AboutVisibility({
    this.gender = false,
    this.birthday = false,
    this.relationship = false,
    this.work = false,
    this.education = false,
    this.location = false,
    this.website = false,
    this.social = false,
  });
  bool get any =>
      gender ||
      birthday ||
      relationship ||
      work ||
      education ||
      location ||
      website ||
      social;
}

class AboutFields {
  /// The profile's own words about itself. Empty when the site sends none.
  final String biography;

  /// The gender name exactly as the site sends it.
  final String gender;
  final String birthdayDate;
  final int birthdayAge;
  final String relationshipLabel;
  final String workTitle, workPlace, workUrl;
  final String educationMajor, educationSchool, educationClass;
  final String locationCity, locationHometown;
  final String website;

  /// Only the networks the site filled in; empty values are dropped.
  final Map<String, String> social;

  const AboutFields({
    this.biography = '',
    this.gender = '',
    this.birthdayDate = '',
    this.birthdayAge = 0,
    this.relationshipLabel = '',
    this.workTitle = '',
    this.workPlace = '',
    this.workUrl = '',
    this.educationMajor = '',
    this.educationSchool = '',
    this.educationClass = '',
    this.locationCity = '',
    this.locationHometown = '',
    this.website = '',
    this.social = const {},
  });
}

class ProfileCounts {
  final int friends, followers, following, posts, mutualFriends;

  /// The two the site's activity card also prints. Null, not zero, when the payload does not
  /// carry them: a zero would put "0 صور" on a profile that simply has no answer yet, which is a
  /// number this client made up. The row draws only when the site actually sent one.
  final int? photos, videos;

  const ProfileCounts({
    this.friends = 0,
    this.followers = 0,
    this.following = 0,
    this.posts = 0,
    this.mutualFriends = 0,
    this.photos,
    this.videos,
  });
}

class ProfileFriend {
  final int userId;
  final String userName, fullName, picture;
  final bool verified;
  final bool family;
  final int mutualCount;
  const ProfileFriend({
    required this.userId,
    this.userName = '',
    this.fullName = '',
    this.picture = '',
    this.verified = false,
    this.family = false,
    this.mutualCount = 0,
  });
}

class ProfileAbout {
  final int userId;
  final String userName, fullName;
  final bool isMe, weFriends;
  final AboutVisibility visible;
  final AboutFields about;
  final ProfileCounts counts;
  final List<ProfileFriend> friends;
  final bool friendsHasMore;
  const ProfileAbout({
    required this.userId,
    this.userName = '',
    this.fullName = '',
    this.isMe = false,
    this.weFriends = false,
    this.visible = const AboutVisibility(),
    this.about = const AboutFields(),
    this.counts = const ProfileCounts(),
    this.friends = const [],
    this.friendsHasMore = false,
  });
}

/// What came back: the details, or a reason there are none.
class ProfileAboutResult {
  /// True when the site answered with the details.
  final bool loaded;

  /// 'missing' for a 404 (missing or blocked), 'bad' for a 400, 'unknown' for anything else.
  final String? error;
  final ProfileAbout? about;
  const ProfileAboutResult({this.loaded = false, this.error, this.about});
}

ProfileAbout _parseAbout(Map raw) {
  final visible = raw['visible'] is Map ? raw['visible'] as Map : const {};
  final about = raw['about'] is Map ? raw['about'] as Map : const {};
  final counts = raw['counts'] is Map ? raw['counts'] as Map : const {};

  Map<String, dynamic> sub(String key) => about[key] is Map
      ? Map<String, dynamic>.from(about[key] as Map)
      : const {};

  final gender = sub('gender');
  final birthday = sub('birthday');
  final relationship = sub('relationship');
  final work = sub('work');
  final education = sub('education');
  final location = sub('location');
  final socialRaw = about['social'] is Map ? about['social'] as Map : const {};
  final social = <String, String>{};
  for (final e in socialRaw.entries) {
    final v = _s(e.value).trim();
    if (v.isNotEmpty) social['${e.key}'] = v;
  }

  final friends = <ProfileFriend>[];
  if (raw['friends'] is List) {
    for (final f in raw['friends'] as List) {
      if (f is! Map) continue;
      final id = _i(f['user_id']);
      if (id <= 0) continue;
      friends.add(ProfileFriend(
        userId: id,
        userName: _s(f['user_name']),
        fullName: _s(f['user_fullname']),
        picture: _s(f['user_picture']),
        verified: _b(f['user_verified']),
        family: familyFlagOf(f),
        mutualCount: _i(f['mutual_count']),
      ));
    }
  }

  return ProfileAbout(
    userId: _i(raw['user_id']),
    userName: _s(raw['user_name']),
    fullName: _s(raw['user_fullname']),
    isMe: _b(raw['is_me']),
    weFriends: _b(raw['we_friends']),
    visible: AboutVisibility(
      gender: _b(visible['gender']),
      birthday: _b(visible['birthday']),
      relationship: _b(visible['relationship']),
      work: _b(visible['work']),
      education: _b(visible['education']),
      location: _b(visible['location']),
      website: _b(visible['website']),
      social: _b(visible['social']),
    ),
    about: AboutFields(
      biography: _s(raw['user_biography'] ?? raw['user_about']).trim(),
      gender: _s(gender['name']),
      birthdayDate: _s(birthday['date']),
      birthdayAge: _i(birthday['age']),
      relationshipLabel: _s(relationship['label']).isNotEmpty
          ? _s(relationship['label'])
          : _s(relationship['status']),
      workTitle: _s(work['title']),
      workPlace: _s(work['place']),
      workUrl: _s(work['url']),
      educationMajor: _s(education['major']),
      educationSchool: _s(education['school']),
      educationClass: _s(education['class']),
      locationCity: _s(location['city']),
      locationHometown: _s(location['hometown']),
      website: _s(about['website']),
      social: social,
    ),
    counts: ProfileCounts(
      friends: _i(counts['friends']),
      followers: _i(counts['followers']),
      following: _i(counts['following']),
      posts: _i(counts['posts']),
      mutualFriends: _i(counts['mutual_friends']),
      photos: counts['photos'] == null ? null : _i(counts['photos']),
      videos: counts['videos'] == null ? null : _i(counts['videos']),
    ),
    friends: friends,
    friendsHasMore: _b(raw['friends_has_more']),
  );
}

class ProfileAboutClient {
  Future<ProfileAboutResult> load(
      {int userId = 0, String username = ''}) async {
    final query = userId > 0
        ? {'user_id': '$userId'}
        : (username.isNotEmpty ? {'username': username} : null);
    if (query == null) return const ProfileAboutResult(error: 'bad');
    try {
      final r = await profileAboutApi('feed/profile/about', query: query)
          .timeout(profileAboutTimeout);
      final b = r['body'];
      final code = r['statusCode'];
      if (code == 200 &&
          b is Map &&
          b['status'] == 'success' &&
          b['data'] is Map) {
        return ProfileAboutResult(
            loaded: true, about: _parseAbout(b['data'] as Map));
      }
      if (code == 404) return const ProfileAboutResult(error: 'missing');
      if (code == 400) return const ProfileAboutResult(error: 'bad');
      return const ProfileAboutResult(error: 'unknown');
    } catch (_) {
      return const ProfileAboutResult(error: 'unknown');
    }
  }
}

/// The faces the two of you share. The site sends no total here: the count on the profile payload is
/// the authority for "and N others", and both come from the same intersection, so they cannot
/// disagree. A failed call returns an empty list and the row keeps its number.
class ProfileMutualResult {
  final List<ProfileFriend> faces;
  final bool hasMore;
  final String? error;
  const ProfileMutualResult({this.faces = const [], this.hasMore = false, this.error});
}

ProfileMutualResult _parseMutual(Map raw) {
  final faces = <ProfileFriend>[];
  final list = raw['data'] is List ? raw['data'] as List : const [];
  for (final f in list) {
    if (f is! Map) continue;
    final id = _i(f['user_id']);
    if (id <= 0) continue;
    faces.add(ProfileFriend(
      userId: id,
      userName: _s(f['user_name']),
      fullName: _s(f['user_fullname']),
      picture: _s(f['user_picture']),
      verified: _b(f['user_verified']),
    ));
  }
  return ProfileMutualResult(faces: faces, hasMore: _b(raw['has_more']));
}

class ProfileMutualClient {
  Future<ProfileMutualResult> load({int userId = 0, String username = '', int offset = 0}) async {
    final query = <String, String>{'offset': '$offset'};
    if (userId > 0) {
      query['user_id'] = '$userId';
    } else if (username.isNotEmpty) {
      query['username'] = username;
    } else {
      return const ProfileMutualResult(error: 'bad');
    }
    try {
      final r =
          await profileAboutApi('feed/profile/mutual', query: query).timeout(profileAboutTimeout);
      final b = r['body'];
      final code = r['statusCode'];
      if (code == 200 && b is Map && b['status'] == 'success') {
        return _parseMutual(b);
      }
      if (code == 404) return const ProfileMutualResult(error: 'missing');
      if (code == 400) return const ProfileMutualResult(error: 'bad');
      return const ProfileMutualResult(error: 'unknown');
    } catch (_) {
      return const ProfileMutualResult(error: 'unknown');
    }
  }
}
