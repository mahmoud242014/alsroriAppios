import 'package:alsrori_app/utilities/profile_about.dart';
import 'package:alsrori_app/utilities/story_highlights.dart';

/// A profile now reads its highlights and its about details on open. Tests must not reach the
/// network, and a request started inside mockNetworkImagesFor never completes (it leaves a pending
/// timer), so every test that mounts a profile stubs both routes with this.
void stubHighlights([List<Map<String, dynamic>> data = const []]) {
  storyHighlightsApi = (path, {String method = 'GET', Map<String, dynamic>? body, Map<String, String>? query}) async =>
      {'statusCode': 200, 'body': {'status': 'success', 'data': data}};
  profileAboutApi = (path, {Map<String, String>? query}) async => {'statusCode': 404, 'body': null};
}
