import 'functions.dart' show sendAPIRequest;

/// The three purchases the app locks today with no way to pay for them: paid post content, a
/// paid profile subscription, and a paid movie.
///
/// The money rules stay on the site: it owns the price, the charge, the expiry and the refund.
/// The app sends an id, the wallet PIN and one `event_id` per attempt, and reads the answer.
///
/// Paths as the site agent listed them on 24 Dec 2026:
/// * `POST feed/post/purchase`     `{post_id, wallet_pin, event_id}`
/// * `POST feed/profile/subscribe` `{plan_id, wallet_pin, event_id}`
/// * `POST movies/purchase`        `{movie_id, wallet_pin, event_id}`
///
/// The movie path is written without the `feed/` prefix, and that is confirmed: the site answered
/// with the full paths on 24 Dec 2026, and `movies/purchase` sits beside `feed/`, not under it.
///
/// Nothing calls these yet. [purchasesLive] keeps every buy button out of the app until the routes
/// are live, so no screen can show a button that cannot pay; flipping it on is a build flag, not a
/// code change.
const String postPurchasePath = 'feed/post/purchase';
const String profileSubscribePath = 'feed/profile/subscribe';
const String moviePurchasePath = 'movies/purchase';

/// `GET feed/profile/plans?user_id=` - the plans a creator sells, whether the viewer is
/// subscribed, and whether the site has monetisation on at all.
const String profilePlansPath = 'feed/profile/plans';

/// Off until the site's purchase routes are live. Every buy button is drawn behind it, so the
/// app never offers a payment it cannot take. Build with --dart-define=PURCHASES_LIVE=true to
/// turn them on. Not `const`: a test flips it to exercise the flow it guards.
bool purchasesLive = bool.fromEnvironment('PURCHASES_LIVE');

/// Test seams: the three calls, replaceable without a site.
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) postPurchaseRequest =
    (body) async => await sendAPIRequest(postPurchasePath, method: 'POST', body: body);
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) profileSubscribeRequest =
    (body) async => await sendAPIRequest(profileSubscribePath, method: 'POST', body: body);
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) moviePurchaseRequest =
    (body) async => await sendAPIRequest(moviePurchasePath, method: 'POST', body: body);
Future<Map<String, dynamic>> Function(String userId) profilePlansRequest =
    (userId) async => await sendAPIRequest(profilePlansPath, queryParameters: {'user_id': userId});

/// The body each route takes, in one place, so a screen never assembles a money request itself.
Map<String, dynamic> postPurchaseBody({
  required String postId,
  required String pin,
  required String eventId,
}) =>
    {'post_id': postId, 'wallet_pin': pin, 'event_id': eventId};

/// `{plan_id, wallet_pin, event_id}`: the site reads the profile from the plan itself, so the
/// app never sends a user id with the money.
Map<String, dynamic> profileSubscribeBody({
  required String planId,
  required String pin,
  required String eventId,
}) =>
    {'plan_id': planId, 'wallet_pin': pin, 'event_id': eventId};

Map<String, dynamic> moviePurchaseBody({
  required String movieId,
  required String pin,
  required String eventId,
}) =>
    {'movie_id': movieId, 'wallet_pin': pin, 'event_id': eventId};
