// Import Third Party Packages
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Import App Files
import 'app_provider.dart';

// System Provider
//
// The settings answer is not always there: a failed or still-loading read used to make this
// provider throw, and a throwing provider takes down every screen that watches it - which is how
// a list page ends up painting Flutter's grey error box instead of its own page. An answer that
// has no system block reads as an empty one, and each screen decides what to do without a field.
final systemProvider = Provider<Map<String, dynamic>>((ref) {
  final Object? app = ref.watch(appProvider).value;
  final Object? system = app is Map ? app['system'] : null;
  return system is Map ? Map<String, dynamic>.from(system) : const <String, dynamic>{};
});
