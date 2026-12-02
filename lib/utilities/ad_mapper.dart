/// Maps one entry of GET /feed/ads/placement to the map the ad widgets read.
/// Strict by design: only plain http(s) targets and media, text is plain, and
/// anything that does not validate is dropped (returns null). Never renders
/// HTML or script from the server.
Map? mapPlacementAd(dynamic raw) {
  if (raw is! Map) return null;
  String s(String k, int max) {
    final v = raw[k];
    if (v is! String) return '';
    final t = v.replaceAll(RegExp(r'<[^>]*>'), '').trim();
    return t.length > max ? t.substring(0, max) : t;
  }

  String link(String k) {
    final v = raw[k];
    if (v is! String) return '';
    final u = Uri.tryParse(v.trim());
    if (u == null || !(u.scheme == 'http' || u.scheme == 'https') || u.host.isEmpty) return '';
    return u.toString();
  }

  final id = raw['campaign_id'];
  if (id == null) return null;
  final title = s('title', 120);
  final text = s('description', 300);
  final image = link('image');
  final video = link('video');
  if (title.isEmpty && text.isEmpty && image.isEmpty && video.isEmpty) return null;
  return {
    'id': 'campaign-$id',
    'campaign_id': id, /* billing events post this raw id to feed/ads/impression and feed/ads/click */
    'advertiser_name': s('advertiser_name', 80),
    'title': title,
    'text': text,
    'image': image,
    'video': video,
    'url': link('url'),
  };
}

List<Map> mapPlacementAds(dynamic data) {
  if (data is! List) return const [];
  return [for (final r in data) if (mapPlacementAd(r) != null) mapPlacementAd(r)!];
}
