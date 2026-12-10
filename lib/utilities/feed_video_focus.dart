import 'package:flutter/foundation.dart';

/// Which feed video is allowed to play right now.
///
/// One at a time, and only the card nearest the middle of the screen that is mostly on it. Without
/// this the feed played every card that was 60% visible, so a card the user had not reached yet
/// could start on its own and a card they had scrolled past kept playing behind the next one.
/// The site was fixed the same way; this keeps the two the same.
class FeedVideoFocus {
  FeedVideoFocus._();

  static final FeedVideoFocus instance = FeedVideoFocus._();

  /// The share of a card that has to be on screen before it may play.
  static const double minVisible = 0.6;

  /// Below this the card is treated as gone: its player is freed rather than paused.
  static const double goneBelow = 0.2;

  final Map<Object, _Slot> _slots = {};

  /// The card that may play, or null when nothing qualifies.
  final ValueNotifier<Object?> focused = ValueNotifier<Object?>(null);

  /// A card reports where it is. [centerDistance] is how far its middle is from the middle of the
  /// screen, in logical pixels, so the closest card wins when two are on screen at once.
  void report(Object key,
      {required double fraction, required double centerDistance}) {
    final old = _slots[key];
    if (old != null &&
        old.fraction == fraction &&
        old.centerDistance == centerDistance) {
      return;
    }
    _slots[key] = _Slot(fraction, centerDistance);
    _recompute();
  }

  /// A card that scrolled away or went off the build tree.
  void forget(Object key) {
    if (_slots.remove(key) != null) _recompute();
  }

  /// Tests only: drop every card so one case cannot leak into the next.
  @visibleForTesting
  void reset() {
    _slots.clear();
    focused.value = null;
  }

  void _recompute() {
    Object? best;
    var bestDistance = double.infinity;
    for (final entry in _slots.entries) {
      if (entry.value.fraction < minVisible) continue;
      if (entry.value.centerDistance < bestDistance) {
        best = entry.key;
        bestDistance = entry.value.centerDistance;
      }
    }
    if (focused.value != best) focused.value = best;
  }
}

class _Slot {
  final double fraction;
  final double centerDistance;
  const _Slot(this.fraction, this.centerDistance);
}
