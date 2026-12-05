import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// How long a just-published video stays on the author's own screen as "Processing". The server
/// answers processing=true while it converts the file and hides the post everywhere until it is
/// ready; conversion takes seconds, so a minute is generous and the entry disappears on its own
/// instead of lingering if the refresh never brings the real post.
const Duration kPendingPostTtl = Duration(minutes: 1);

/// A post the author just published that the server is still preparing. It exists only on this
/// device and only for its author: the site's feed rows never carry a processing flag, and the
/// post is not in any list until the conversion finishes.
class PendingPost {
  final String id;
  final Map<String, dynamic> post;
  final DateTime at;
  const PendingPost({required this.id, required this.post, required this.at});
}

class PendingPostsNotifier extends Notifier<List<PendingPost>> {
  final Map<String, Timer> _expiry = {};
  int _seq = 0;

  @override
  List<PendingPost> build() {
    ref.onDispose(() {
      for (final t in _expiry.values) {
        t.cancel();
      }
      _expiry.clear();
    });
    return const [];
  }

  /// Adds a placeholder for a post the server accepted but is still converting.
  void add(Map<String, dynamic> post, {DateTime? at}) {
    final id = 'pending-${DateTime.now().microsecondsSinceEpoch}-${_seq++}';
    state = [...state, PendingPost(id: id, post: post, at: at ?? DateTime.now())];
    _expiry[id]?.cancel();
    _expiry[id] = Timer(kPendingPostTtl, () => remove(id));
  }

  void remove(String id) {
    _expiry.remove(id)?.cancel();
    state = [for (final p in state) if (p.id != id) p];
  }

  void clear() {
    for (final t in _expiry.values) {
      t.cancel();
    }
    _expiry.clear();
    state = const [];
  }
}

final pendingPostsProvider =
    NotifierProvider<PendingPostsNotifier, List<PendingPost>>(PendingPostsNotifier.new);
