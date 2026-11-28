import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens the campaign target (the server only sends plain http(s) urls) in the
/// browser. Opening a link reports nothing: no view or click is sent to the site.
Future<bool> openAdTarget(Map ad) async {
  final u = Uri.tryParse((ad['url'] ?? '').toString());
  if (u == null || !(u.scheme == 'http' || u.scheme == 'https')) return false;
  return launchUrl(u, mode: LaunchMode.externalApplication);
}

/// Text shown for the ad body: the feed module sends `description`.
String adBody(Map ad) => (ad['text'] ?? ad['description'] ?? '').toString();

/// Button label: only when the ad has a real target to open.
String adCta(Map ad) {
  final c = (ad['cta'] ?? '').toString();
  if (c.isNotEmpty) return c;
  return (ad['url'] ?? '').toString().isEmpty ? '' : tr('Learn more');
}

/// One sponsored card for the newsfeed (campaign placement "newsfeed").
/// Display only: it never reports views or clicks. Billing events are a separate,
/// activation-gated server feature and are not wired here.
class AdCard extends StatelessWidget {
  final Map ad; // title, text, image, cta, advertiser_name, advertiser_picture
  final VoidCallback? onTap; // defaults to opening the campaign target
  final Widget Function(String url)? imageBuilder; // tests render offline images

  const AdCard({super.key, required this.ad, this.onTap, this.imageBuilder});

  @override
  Widget build(BuildContext context) {
    final image = (ad['image'] ?? '').toString();
    final cta = adCta(ad);
    final tap = onTap ?? ((ad['url'] ?? '').toString().isEmpty ? null : () => openAdTarget(ad));
    final grey = Theme.of(context).brightness == Brightness.dark ? Colors.white60 : Colors.grey.shade600;
    return Card(
      key: const Key('ad_card'),
      margin: const EdgeInsets.only(top: 8),
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: CircleAvatar(
              radius: 20,
              backgroundImage: (ad['advertiser_picture'] ?? '').toString().isEmpty
                  ? null
                  : CachedNetworkImageProvider(ad['advertiser_picture'].toString()),
            ),
            title: Text((ad['advertiser_name'] ?? ad['title'] ?? '').toString(),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Row(children: [
              Text(tr('Sponsored'), style: TextStyle(fontSize: 12, color: grey)),
              const SizedBox(width: 4),
              Icon(Icons.public, size: 12, color: grey),
            ]),
          ),
          if (adBody(ad).isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(adBody(ad), style: const TextStyle(fontSize: 15.5, height: 1.35)),
            ),
          if (image.isNotEmpty)
            InkWell(
              onTap: tap,
              child: AspectRatio(
                aspectRatio: 1.91,
                child: imageBuilder != null
                    ? imageBuilder!(image)
                    : CachedNetworkImage(imageUrl: image, fit: BoxFit.cover, width: double.infinity),
              ),
            ),
          Container(
            color: Theme.of(context).brightness == Brightness.dark ? Colors.white10 : const Color(0xFFF0F2F5),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [
              Expanded(
                child: Text((ad['title'] ?? '').toString(),
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              if (cta.isNotEmpty) ...[
                const SizedBox(width: 12),
                FilledButton.tonal(key: const Key('ad_cta'), onPressed: tap, child: Text(cta)),
              ],
            ]),
          ),
        ],
      ),
    );
  }
}
