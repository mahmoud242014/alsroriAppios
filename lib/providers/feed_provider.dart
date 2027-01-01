import '../utilities/live_posts.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'identity_provider.dart';
import '../utilities/converting_posts.dart';

// Import App Files
import '../utilities/functions.dart';
import '../utilities/ad_mapper.dart';
import 'user_provider.dart';

/// Paginated newsfeed state.
class FeedState {
  final List<dynamic> posts;
  final bool hasMore;
  final bool isLoadingMore;
  final Object? error;
  /// True until the first feed response lands, so the home screen can show a
  /// loading row instead of an empty page while the request is in flight.
  final bool loading;
  /// Post count of each loaded page, in load order: the site restarts its feed ad
  /// counter on every page, so placement needs the page boundaries.
  final List<int> pageSizes;

  const FeedState({
    this.posts = const [],
    this.hasMore = false,
    this.isLoadingMore = false,
    this.error,
    this.loading = true,
    this.pageSizes = const [],
  });

  FeedState copyWith({
    List<dynamic>? posts,
    bool? hasMore,
    bool? isLoadingMore,
    Object? error,
    bool? loading,
    List<int>? pageSizes,
  }) {
    return FeedState(
      posts: posts ?? this.posts,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      error: error,
      loading: loading ?? this.loading,
      pageSizes: pageSizes ?? this.pageSizes,
    );
  }
}

class FeedNotifier extends Notifier<FeedState> {
  int _offset = 0;

  @override
  FeedState build() {
    Future.microtask(refresh);
    return const FeedState();
  }

  Future<void> refresh() async {
    _offset = 0;
    state = state.copyWith(loading: true);
    try {
      final response = await sendAPIRequest('feed/posts');
      if (response['statusCode'] != 200) {
        state = state.copyWith(error: response['body']?['message'] ?? 'Error', loading: false);
        return;
      }
      final body = response['body'];
      /* a broadcast belongs to the reels: the home feed drops the row the site publishes for it */
      final posts = withoutLivePosts(List<dynamic>.from(body['data'] ?? []));
      state = FeedState(
        posts: posts,
        hasMore: body['has_more'] == true,
        loading: false,
        pageSizes: [posts.length],
      );
    } catch (e) {
      state = state.copyWith(error: e, loading: false);
    }
  }

  void removePost(String postId) {
    state = state.copyWith(posts: state.posts.where((p) => p['post_id'].toString() != postId).toList());
  }

  void updatePostText(String postId, String text) {
    state = state.copyWith(
      posts: state.posts.map((p) {
        if (p['post_id'].toString() != postId) return p;
        return {...Map<String, dynamic>.from(p), 'text': text, 'text_plain': text};
      }).toList(),
    );
  }

  Future<void> loadMore() async {
    if (state.isLoadingMore || !state.hasMore) return;
    state = state.copyWith(isLoadingMore: true);
    _offset += 1;
    try {
      final response = await sendAPIRequest('feed/posts', queryParameters: {'offset': '$_offset'});
      if (response['statusCode'] == 200) {
        final body = response['body'];
        final page = withoutLivePosts(List<dynamic>.from(body['data'] ?? []));
        state = state.copyWith(
          posts: [...state.posts, ...page],
          hasMore: body['has_more'] == true,
          isLoadingMore: false,
          pageSizes: [...state.pageSizes, page.length],
        );
      } else {
        _offset -= 1;
        state = state.copyWith(isLoadingMore: false);
      }
    } catch (_) {
      _offset -= 1;
      state = state.copyWith(isLoadingMore: false);
    }
  }
}

final feedProvider = NotifierProvider<FeedNotifier, FeedState>(FeedNotifier.new);

/// Active stories grouped per author.
final storiesProvider = FutureProvider.autoDispose<List<dynamic>>((ref) async {
  final response = await sendAPIRequest('feed/stories');
  if (response['statusCode'] != 200) return [];
  return List<dynamic>.from(response['body']['data'] ?? []);
});

/// Viewer notifications.
/// has_more of the first notifications page (top level next to data); null when unknown.
final ValueNotifier<bool?> notificationsFirstHasMore = ValueNotifier<bool?>(null);

/// The notifications of whoever is speaking: a page's own rows while a page is active, the person's
/// while it is not.
///
/// The site's contract for this route: one list, `page_id` on every row (the page it belongs to, or
/// null for the person), and no `as_page` field at all. The split is made here, on the rows, and
/// never by asking the server for a different list.
List<dynamic> notificationsForIdentity(List<dynamic> rows) {
  final want = activePageId.trim();
  return rows.where((row) {
    final raw = row is Map ? row['page_id'] : null;
    final pageId = raw == null ? '' : '$raw'.trim();
    return want.isEmpty ? pageId.isEmpty : pageId == want;
  }).toList();
}

/// Later pages. offset is a PAGE INDEX (1, 2, ...). Replaceable in tests.
Future<Map<String, dynamic>> Function(int page) notificationsPageFetcher =
    (page) => sendAPIRequest('feed/notifications', queryParameters: {'offset': '$page'});

final notificationsProvider = FutureProvider.autoDispose<List<dynamic>>((ref) async {
  /* the switch rebuilds the list, so the bell never shows one identity's rows under the other's
     name. The rows are read once and split here, by page_id */
  ref.watch(activeIdentityProvider);
  final response = await sendAPIRequest('feed/notifications');
  if (response['statusCode'] != 200) return [];
  final b = response['body'];
  notificationsFirstHasMore.value = b is Map && b['has_more'] != null ? (b['has_more'] == true || b['has_more'] == 1) : null;
  return List<dynamic>.from(response['body']['data'] ?? []);
});

/// Single post comments.
/* kept alive per post: reopening a sheet shows the cached list at once, and the sheet
   revalidates in the background (M48 lag). Memory grows with opened posts, bounded by use. */
/* no automatic retry: a failed read shows the error with a Retry button at once (Riverpod 3 would
   otherwise keep the sheet on a spinner through its back-off retries) */
final postCommentsProvider = FutureProvider.family<List<dynamic>, String>(retry: (_, __) => null, (ref, postId) async {
  final response = await sendAPIRequest('feed/comments', queryParameters: {'id': postId});
  /* a post this device just published is hidden while the site converts it, and its comments read
     is refused exactly like a missing post's. That is not an error, it is simply empty: the post is
     not on the site yet. Anything else stays an error the sheet shows with Retry. */
  if (response['statusCode'] != 200) {
    if (ConvertingPosts.contains(postId)) return const <dynamic>[];
    throw Exception('comments ${response['statusCode']}');
  }
  return List<dynamic>.from(response['body']['data'] ?? []);
});

/// Public profile + posts.
/// The key is the username, or `id:<user_id>` when the caller only has the id. The site accepts
/// either (`?username=` or `?user_id=`), and an id is what the app has when a row carries no name -
/// sending no identifier at all is what made the site answer 404 and the profile open headerless.
final profileProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, who) async {
  final query = who.startsWith('id:') ? {'user_id': who.substring(3)} : {'username': who};
  final response = await sendAPIRequest('feed/profile', queryParameters: query);
  if (response['statusCode'] != 200) return {};
  return Map<String, dynamic>.from(response['body']['data'] ?? {});
});

/// Newsfeed sponsored cards. There is NO live source yet: the server has no
/// non-billing ads listing route and billing is activation-gated, so by default
/// this is empty and the feed shows no ads. The FX_ADS_FIXTURE define (tests and
/// offline previews only) supplies one fixture ad so the layout can be exercised.
const _adsFixture = bool.fromEnvironment('FX_ADS_FIXTURE');

/// Production ad serving for the feed, stories and reels, approved by the owner. ON unless the
/// app is built with --dart-define=ADS_LIVE=false. The placement route (GET feed/ads/placement)
/// is free; impressions and clicks bill through feed/ads/impression and feed/ads/click with a
/// unique event id per display or tap (the server dedupes it).
const _adsLive = bool.fromEnvironment('ADS_LIVE', defaultValue: true);

/// The newsfeed placement. On by default: with it off the feed never asked the server for its
/// ads, so a campaign created with "everywhere" never appeared on the home feed. The feed's ad
/// card bills one impression per display, so the placement no longer delivers unbilled views.
/// A build can still switch it off with --dart-define=ADS_FEED_LIVE=false.
/// The compiled default for the newsfeed placement. It must be ON: a release built without any
/// dart-define still has to request its feed ads, and a campaign set to "everywhere" then shows in
/// the home feed as well as stories and reels. A build can still switch it off with
/// --dart-define=ADS_FEED_LIVE=false.
const bool adsFeedLiveDefault = bool.fromEnvironment('ADS_FEED_LIVE', defaultValue: true);
bool adsFeedLive = adsFeedLiveDefault;

/// How long a refused placement read waits before it is asked once more.
Duration placementAdRetryDelay = const Duration(seconds: 3);

/// GET feed/ads/placement for one placement. Replaceable in tests.
Future<Map<String, dynamic>> Function(String place) placementAdFetcher =
    (place) => sendAPIRequest('feed/ads/placement', queryParameters: {'place': place});

class PlacementAdsNotifier extends Notifier<List<Map>> {
  final String place;
  PlacementAdsNotifier(this.place);

  @override
  List<Map> build() {
    if (_adsFixture) {
      return const [
        {
          'id': 'fixture-1',
          'advertiser_name': 'Alsrori Shop',
          'title': 'Fixture ad (offline)',
          'text': 'This card comes from the offline fixture, not from a real campaign.',
          'image': '',
          'cta': 'Learn more',
        },
      ];
    }
    if (!_adsLive) return const [];
    if (place == 'newsfeed' && !adsFeedLive) return const [];
    Future.microtask(_load);
    return const [];
  }

  /// The last answer, kept so a refused read can say why instead of looking like "no ads".
  int? lastStatusCode;

  Future<void> _load({int attempt = 0}) async {
    try {
      final r = await placementAdFetcher(place);
      lastStatusCode = r['statusCode'] is int ? r['statusCode'] as int : int.tryParse('${r['statusCode']}');
      if (lastStatusCode != 200) {
        /* A read that was refused (401 while the session is still landing, a 5xx, a timeout) is
           not "there are no ads": it is retried once before the placement settles on empty, so an
           early 401 no longer hides every ad for the rest of the session. */
        if (attempt == 0) {
          await Future<void>.delayed(placementAdRetryDelay);
          if (lastStatusCode != 200) return _load(attempt: 1);
        }
        return;
      }
      state = mapPlacementAds(r['body']['data']);
    } catch (_) {
      /* no ads on failure */
    }
  }
}

final placementAdsProvider =
    NotifierProvider.family<PlacementAdsNotifier, List<Map>, String>((place) => PlacementAdsNotifier(place));

final feedAdsProvider = Provider<List<Map>>((ref) => ref.watch(placementAdsProvider('newsfeed')));

/// Reels and stories placements.
final reelsAdsProvider = Provider<List<Map>>((ref) => ref.watch(placementAdsProvider('reels')));
final storiesAdsProvider = Provider<List<Map>>((ref) => ref.watch(placementAdsProvider('stories')));

/// The site's User class sets `ads_free` (bool) on the signed-in user object, and the
/// login/auth routes return that object. Read from the code only; the real payload has not
/// been checked live. No legacy key is read.
bool isAdsFreeUser(Map user) {
  bool t(dynamic v) => v == true || v?.toString() == '1' || v?.toString() == 'true';
  return t(user['ads_free']);
}

/// Ads for a placement, read from a non-Riverpod widget. Empty when there is no
/// provider scope, no ads, or the signed-in user is ads-free (user_ads_free == 1).
List<Map> adsForContext(BuildContext context, Provider<List<Map>> source) {
  try {
    final container = ProviderScope.containerOf(context, listen: false);
    final user = container.read(userProvider);
    if (isAdsFreeUser(user)) return const [];
    return container.read(source);
  } catch (_) {
    return const [];
  }
}

/// Subscribe a screen to late-arriving placement ads. The placement route resolves
/// after the first frame, so a one-time read misses it: the first stories/reels open
/// after app start rendered no ads (M44 fix). The ads-free gate is applied on every
/// update. Returns null when there is no provider scope (no ads, as before).
ProviderSubscription<List<Map>>? listenPlacementAds(
    BuildContext context, Provider<List<Map>> source, void Function(List<Map> ads) apply) {
  try {
    final container = ProviderScope.containerOf(context, listen: false);
    return container.listen<List<Map>>(source, (prev, next) {
      final user = container.read(userProvider);
      apply(isAdsFreeUser(user) ? const <Map>[] : next);
    });
  } catch (_) {
    return null;
  }
}
