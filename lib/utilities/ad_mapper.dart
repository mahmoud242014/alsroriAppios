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

  String s0(dynamic v, int max) {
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

  /* the advertiser block: a user, a page, a group or an event owns the ad. A page ad shows the
     page's own picture and badge, so the card reads one set of fields either way. */
  final advRaw = raw['advertiser'];
  final pageRaw = raw['page'];
  final adv = advRaw is Map ? advRaw : const {};
  final page = pageRaw is Map ? pageRaw : const {};
  final isPage = page.isNotEmpty || '${adv['type'] ?? ''}' == 'page';
  String pick(dynamic v) {
    final t = v is String ? v.trim() : '';
    final u = Uri.tryParse(t);
    if (u == null || !(u.scheme == 'http' || u.scheme == 'https') || u.host.isEmpty) return '';
    return u.toString();
  }

  bool flag(dynamic v) => v is bool ? v : (v is num ? v != 0 : '${v ?? ''}'.toLowerCase() == 'true' || '${v ?? ''}' == '1');
  int num0(dynamic v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0);

  final advertiserPicture = pick(isPage ? (page['page_picture'] ?? adv['picture']) : adv['picture']);
  final advertiserName = isPage
      ? s0(page['page_name'] ?? adv['name'] ?? raw['advertiser_name'], 80)
      : s0(adv['name'] ?? raw['advertiser_name'], 80);
  final advertiserVerified = isPage ? flag(page['verified']) : flag(adv['verified']);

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
    'title': title,
    'text': text,
    'image': image,
    'video': video,
    'url': link('url'),
    'advertiser_name': advertiserName,
    'advertiser_picture': advertiserPicture,
    'advertiser_verified': advertiserVerified,
    'advertiser_type': '${adv['type'] ?? (isPage ? 'page' : 'user')}',
    'advertiser_user_name': s0(adv['user_name'], 60),
    'advertiser_url': pick(isPage ? (page['page_url'] ?? adv['url']) : adv['url']),
    'advertiser_user_id': num0(adv['user_id']),
    'page_id': num0(page['page_id']),
    'post_id': num0(raw['post_id']),
    'allow_messages': flag(raw['allow_messages']),
  };
}

/// The ad cards in one placement answer.
///
/// The route has answered as a bare list, and it can answer as an object holding the list under
/// one of a few names. Both are read here, so a shape change on the site does not silently turn
/// every placement into no ads: the caller only ever sees the cards.
List<Map> mapPlacementAds(dynamic data) {
  final rows = placementAdRows(data);
  return [for (final r in rows) if (mapPlacementAd(r) != null) mapPlacementAd(r)!];
}

/// The raw rows inside a placement answer, whatever shape it came in: a list, or an object whose
/// `ads`, `campaigns`, `items`, `results` or `data` holds the list. Empty when there is nothing
/// list-shaped to read, which is the only case that means "no ads".
List<dynamic> placementAdRows(dynamic data) {
  if (data is List) return data;
  if (data is Map) {
    for (final key in const ['ads', 'campaigns', 'items', 'results', 'data', 'rows']) {
      final v = data[key];
      if (v is List) return v;
      /* one more level: {"data": {"ads": [...]}} is a shape the site uses elsewhere */
      if (v is Map) {
        for (final inner in const ['ads', 'campaigns', 'items', 'results', 'rows']) {
          final w = v[inner];
          if (w is List) return w;
        }
      }
    }
  }
  return const [];
}
