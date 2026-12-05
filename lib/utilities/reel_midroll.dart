import 'functions.dart' show sendAPIRequest;

/// Mid-reel (in-stream) ad settings from GET /feed/ads/reels_config.
/// The site pauses the reel, runs the ad for at most [adDuration] seconds with
/// a skip button after [skipAfterEffective], then resumes the reel where it
/// stopped. [timing] decides when the ad interrupts: the worker's contract is
/// that the site's "random" is 35% of the reel clamped to 2-5s, and the route
/// precomputes that as ad_trigger_seconds when it is given the video duration.
class ReelMidrollConfig {
  final bool enabled;
  final int adDuration;
  final int skipAfterEffective;
  final String timing; // random | beginning | midpoint | end
  final bool oncePerCampaignPerSession;
  final int? adTriggerSeconds; // only present when the request carried video_duration

  const ReelMidrollConfig({
    required this.enabled,
    required this.adDuration,
    required this.skipAfterEffective,
    required this.timing,
    required this.oncePerCampaignPerSession,
    this.adTriggerSeconds,
  });

  static ReelMidrollConfig? parse(dynamic body) {
    if (body is! Map) return null;
    final data = body['data'] ?? body;
    if (data is! Map) return null;
    int i(dynamic v, int dflt) {
      final n = int.tryParse('$v');
      return n == null || n < 0 ? dflt : n;
    }

    final enabled = data['enabled'] == true || data['enabled']?.toString() == '1' || data['enabled']?.toString() == 'true';
    return ReelMidrollConfig(
      enabled: enabled,
      adDuration: i(data['ad_duration'], 15),
      skipAfterEffective: i(data['skip_after_effective'], 5),
      timing: (data['timing'] ?? 'random').toString(),
      oncePerCampaignPerSession: data['once_per_campaign_per_session'] != false,
      adTriggerSeconds: data['ad_trigger_seconds'] == null ? null : i(data['ad_trigger_seconds'], 0),
    );
  }

  /// When the ad interrupts the reel, in seconds of reel playback.
  /// Prefers the server's precomputed trigger; falls back to the site's own
  /// timing math (the site's "random" is 35% of the video clamped to 2-5s).
  int triggerFor(int videoDurationSeconds) {
    final t = adTriggerSeconds;
    if (t != null) return t < 0 ? 0 : t;
    switch (timing) {
      case 'beginning':
        return 0;
      case 'midpoint':
        return videoDurationSeconds ~/ 2;
      case 'end':
        final d = videoDurationSeconds - adDuration;
        return d < 0 ? 0 : d;
      default: // random, the site's math
        final r = (videoDurationSeconds * 0.35).round();
        return r < 2 ? 2 : (r > 5 ? 5 : r);
    }
  }
}

/// Replaceable in tests. Null means no mid-roll (route error, disabled, bad payload).
Future<ReelMidrollConfig?> Function(int videoDurationSeconds) reelsAdConfigLoader = _defaultReelsAdConfigLoader;

Future<ReelMidrollConfig?> _defaultReelsAdConfigLoader(int videoDurationSeconds) async {
  try {
    final r = await sendAPIRequest('feed/ads/reels_config', queryParameters: {'video_duration': '$videoDurationSeconds'});
    if (r['statusCode'] != 200) return null;
    final c = ReelMidrollConfig.parse(r['body']);
    return c != null && c.enabled ? c : null;
  } catch (_) {
    return null;
  }
}

/// Which campaigns already played mid-roll this session (per reel pool).
/// In-memory only: a fresh app start resets it, matching the site's session rule.
class ReelMidrollSession {
  final Set<String> _shown = {};
  bool markShown(String campaignId) {
    if (_shown.contains(campaignId)) return false;
    _shown.add(campaignId);
    return true;
  }

  bool shown(String campaignId) => _shown.contains(campaignId);
}

/// The next mid-roll ad to arm, or null.
///
/// The site's once_per_campaign_per_session decides whether a campaign that already played this
/// session may play again: with the flag on, shown campaigns are skipped; with it off, every
/// eligible campaign is offered again.
///
/// A campaign no longer needs a video creative. The site lets a campaign carry an image, or be
/// post-backed, and it is still eligible for every placement it was approved for; the reel slot
/// shows it as a timed still for ad_duration with the same countdown, skip and billing. So the
/// only things that disqualify a campaign here are a missing id and having nothing to show at all.
Map? pickMidrollAd(
  List<Map> ads, {
  required bool oncePerSession,
  required bool Function(String campaignId) shown,
}) {
  for (final a in ads) {
    final id = (a['campaign_id'] ?? '').toString();
    if (id.isEmpty || !hasAdCreative(a)) continue;
    if (oncePerSession && shown(id)) continue;
    return a;
  }
  return null;
}

/// Whether a mapped campaign has anything to put on screen: a video, an image, or text.
bool hasAdCreative(Map a) =>
    (a['video'] ?? '').toString().isNotEmpty ||
    (a['image'] ?? '').toString().isNotEmpty ||
    (a['title'] ?? '').toString().isNotEmpty ||
    (a['text'] ?? '').toString().isNotEmpty;
