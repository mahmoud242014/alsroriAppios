import '../../utilities/functions.dart';
import '../../utilities/user_identity.dart';

/// What a handle read or submit came back with, in the terms the screen needs.
class HandleResult {
  const HandleResult({this.state, this.error, this.missingEndpoint = false});

  final HandleState? state;
  final String? error;

  /// The route is not there yet: the server answered 404, or nothing at all. The screen says so
  /// plainly instead of showing a generic failure.
  final bool missingEndpoint;
}

/// The handle read and submit, behind one seam so a test can drive every answer without a server.
class HandleService {
  const HandleService();

  Future<HandleResult> read() async {
    try {
      final response = await sendAPIRequest('user/handle');
      final code = response['statusCode'];
      if (code == 404) return const HandleResult(missingEndpoint: true);
      if (code != 200) {
        final body = response['body'];
        final message = body is Map ? body['message'] : null;
        return HandleResult(error: message == null ? null : '$message');
      }
      final data = response['body'] is Map ? response['body']['data'] : null;
      return HandleResult(state: HandleState.parse(data is Map ? Map<String, dynamic>.from(data) : null));
    } catch (_) {
      return const HandleResult(error: null);
    }
  }

  Future<HandleResult> request(String handle) async {
    try {
      final response = await sendAPIRequest('user/handle/request',
          method: 'POST', body: {'handle': handle});
      final code = response['statusCode'];
      if (code == 404) return const HandleResult(missingEndpoint: true);
      if (code != 200) {
        final body = response['body'];
        final message = body is Map ? body['message'] : null;
        return HandleResult(error: message == null ? null : '$message');
      }
      /* after a submit the site answers with the new state; a submit that returns nothing still
         leaves the request under review, so the screen refetches rather than guessing */
      final data = response['body'] is Map ? response['body']['data'] : null;
      return HandleResult(state: data is Map ? HandleState.parse(Map<String, dynamic>.from(data)) : null);
    } catch (_) {
      return const HandleResult(error: null);
    }
  }
}

/// Swappable for tests and for the real endpoints when they are live.
HandleService handleService = const HandleService();
