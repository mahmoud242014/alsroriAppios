import 'functions.dart' show sendAPIRequest;

/// The three purchases the app locks today with no way to pay for them: paid post content, a
/// paid profile subscription, and a paid movie.
///
/// The money rules stay on the site: it owns the price, the charge, the expiry and the refund.
/// The app sends an id, the wallet PIN and one `event_id` per attempt, and reads the answer.
///
/// Paths as the site agent listed them on 24 Dec 2026:
/// * `POST feed/post/purchase`     `{post_id, wallet_pin, event_id}`
/// * `POST feed/profile/subscribe` `{user_id, plan_id, wallet_pin, event_id}`
/// * `POST movies/purchase`        `{movie_id, wallet_pin, event_id}`
///
/// The movie path is written without the `feed/` prefix because that is how the site listed it,
/// while every other route the app calls sits under `feed/`. That prefix is the one thing to
/// confirm with the site before a buy button ships.
const String postPurchasePath = 'feed/post/purchase';
const String profileSubscribePath = 'feed/profile/subscribe';
const String moviePurchasePath = 'movies/purchase';

/// Test seams: the three calls, replaceable without a site.
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) postPurchaseRequest =
    (body) async => await sendAPIRequest(postPurchasePath, method: 'POST', body: body);
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) profileSubscribeRequest =
    (body) async => await sendAPIRequest(profileSubscribePath, method: 'POST', body: body);
Future<Map<String, dynamic>> Function(Map<String, dynamic> body) moviePurchaseRequest =
    (body) async => await sendAPIRequest(moviePurchasePath, method: 'POST', body: body);

/// The body each route takes, in one place, so a screen never assembles a money request itself.
Map<String, dynamic> postPurchaseBody({
  required String postId,
  required String pin,
  required String eventId,
}) =>
    {'post_id': postId, 'wallet_pin': pin, 'event_id': eventId};

Map<String, dynamic> profileSubscribeBody({
  required String userId,
  required String planId,
  required String pin,
  required String eventId,
}) =>
    {'user_id': userId, 'plan_id': planId, 'wallet_pin': pin, 'event_id': eventId};

Map<String, dynamic> moviePurchaseBody({
  required String movieId,
  required String pin,
  required String eventId,
}) =>
    {'movie_id': movieId, 'wallet_pin': pin, 'event_id': eventId};
