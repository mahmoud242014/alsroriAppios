import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'ad_video.dart';
import '../utilities/external_link.dart' show openExternalLink;
import 'family_badge.dart';
import '../utilities/ad_billing.dart';
import 'package:auto_route/auto_route.dart';
import '../routes/router.gr.dart';
import '../screens/feed/profile_screen.dart';
import '../screens/feed/post_detail_screen.dart';
import 'post_card.dart' show PostCard;
import 'post_engagement.dart' show postStateReader;
import '../utilities/functions.dart';

/// Opens the campaign target (the server only sends plain http(s) urls) in the
/// app's own link viewer (never the system browser). Opening a link reports nothing: no view or click is sent to the site.
Future<bool> openAdTarget(Map ad, [BuildContext? context]) async {
  if (context == null) return false;
  return openExternalLink(context, (ad['url'] ?? '').toString());
}

/// Opens the one-to-one chat with the advertiser. Replaceable in tests.
Future<void> Function(BuildContext context, Map ad) adOpenChat = (context, ad) async {
  await context.router.push(ConversationRoute(
      userId: '${ad['advertiser_user_id']}',
      user: {
        'user_id': ad['advertiser_user_id'],
        'user_name': ad['advertiser_user_name'],
        'user_fullname': ad['advertiser_name'],
        'user_picture': ad['advertiser_picture'],
      }));
};

/// Opens the promoted post of a post ad. Replaceable in tests.
Future<void> Function(BuildContext context, int postId) adOpenPost = (context, postId) async {
  await Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => PostDetailScreen(postId: '$postId')));
};

/// Text shown for the ad body: the feed module sends `description`.
String adBody(Map ad) => (ad['text'] ?? ad['description'] ?? '').toString();

/// Button label: only when the ad has a real target to open.
String adCta(Map ad) {
  final c = (ad['cta'] ?? '').toString();
  if (c.isNotEmpty) return c;
  return (ad['url'] ?? '').toString().isEmpty ? '' : tr('Find out more');
}

/// One sponsored card for the newsfeed (campaign placement "newsfeed").
/// Bills one impression the first time it is displayed and one click per real target tap,
/// both through the site's own routes with a unique event id; a fixture ad without a
/// campaign_id bills nothing.
class AdCard extends StatefulWidget {
  final Map ad; // title, text, image, cta, advertiser_name, advertiser_picture
  final VoidCallback? onTap; // defaults to opening the campaign target
  final Widget Function(String url)? imageBuilder; // tests render offline images
  /* Tapping the advertiser opens their profile (or their page); a caller can take over. */
  final VoidCallback? onAdvertiserTap;

  const AdCard({super.key, required this.ad, this.onTap, this.imageBuilder, this.onAdvertiserTap});

  @override
  State<AdCard> createState() => _AdCardState();
}

class _AdCardState extends State<AdCard> {
  bool _impressionSent = false;
  /* the site's ad video autoplays muted with a sound button; the card starts the same way */
  bool _muted = true;
  /* the promoted post of a post ad: false once its read settled, so a post that never loads
     does not leave a progress bar running under the card */
  bool _postLoading = false;
  /* a post ad shows the promoted post itself, read from feed/post */
  Map<String, dynamic>? _post;

  String get _campaignId => (widget.ad['campaign_id'] ?? '').toString();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeBillImpression());
    if (_postId > 0) {
      _postLoading = true;
      _loadPost();
    }
  }

  Future<void> _loadPost() async {
    Map<String, dynamic>? p;
    try {
      p = await postStateReader('$_postId');
    } catch (_) {
      /* an unreadable post leaves the ad creative in place */
    }
    if (!mounted) return;
    setState(() {
      _post = p;
      _postLoading = false;
    });
  }

  /// What a creative that will not load shows instead of a tall empty box: the advertiser's own
  /// words on a neutral block (device report, M71-O).
  Widget _creativeFallback(Map ad) {
    final name = (ad['advertiser_name'] ?? ad['title'] ?? '').toString();
    final body = adBody(ad);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const Key('ad_creative_fallback'),
      /* a theme surface, not a fixed light grey: in the night theme the old constant stayed a
         bright block in the middle of a dark card */
      color: scheme.surfaceContainerHighest,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(20),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (name.isNotEmpty)
          Text(name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: scheme.onSurface)),
        if (body.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(body,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.5, color: scheme.onSurfaceVariant)),
        ],
      ]),
    );
  }

  void _maybeBillImpression() {
    if (_impressionSent || !mounted || _campaignId.isEmpty) return;
    _impressionSent = true;
    billAdImpression(campaignId: _campaignId, placement: 'newsfeed', eventId: newAdEventId());
  }

  bool get _verified => widget.ad['advertiser_verified'] == true;

  int get _advertiserUserId => (widget.ad['advertiser_user_id'] as num?)?.toInt() ?? 0;

  String get _advertiserUserName => (widget.ad['advertiser_user_name'] ?? '').toString();

  String get _advertiserUrl => (widget.ad['advertiser_url'] ?? '').toString();

  /* The site has no comments or likes on a plain ad and no comment box on an ad at all: the
     card is a display with one call to action. A post ad keeps the post's own media but not its
     engagement strip. */
  int get _postId => (widget.ad['post_id'] as num?)?.toInt() ?? 0;

  bool get _canOpenAdvertiser =>
      widget.onAdvertiserTap != null || _advertiserUserName.isNotEmpty || _advertiserUrl.isNotEmpty;

  /* Opening the advertiser is not a click on the ad: nothing is billed. */
  void _openAdvertiser(BuildContext context) {
    final custom = widget.onAdvertiserTap;
    if (custom != null) {
      custom();
      return;
    }
    if (_advertiserUserName.isNotEmpty && _advertiserUserId > 0) {
      Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => ProfileScreen(
                    username: _advertiserUserName,
                    userId: '${widget.ad['advertiser_user_id'] ?? widget.ad['user_id'] ?? ''}')));
      return;
    }
    if (_advertiserUrl.isNotEmpty) openExternalLink(context, _advertiserUrl);
  }

  void _tap(BuildContext context) {
    if (_campaignId.isNotEmpty) billAdClick(campaignId: _campaignId, eventId: newAdEventId());
    final custom = widget.onTap;
    if (custom != null) {
      custom();
      return;
    }
    /* a post ad promotes a real post: opening it is the click, and the post brings its own
       comments, reactions and share */
    if (_postId > 0) {
      adOpenPost(context, _postId);
      return;
    }
    openAdTarget(widget.ad, context);
  }

  @override
  Widget build(BuildContext context) {
    final ad = widget.ad;
    final imageBuilder = widget.imageBuilder;
    final image = (ad['image'] ?? '').toString();
    final video = (ad['video'] ?? '').toString();
    final cta = adCta(ad);
    final hasTarget = (ad['url'] ?? '').toString().isNotEmpty || widget.onTap != null;
    final tap = hasTarget ? () => _tap(context) : null;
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
            onTap: _canOpenAdvertiser ? () => _openAdvertiser(context) : null,
            leading: CircleAvatar(
              radius: 20,
              backgroundImage: (ad['advertiser_picture'] ?? '').toString().isEmpty
                  ? null
                  : CachedNetworkImageProvider(ad['advertiser_picture'].toString(),
                      maxWidth: 192), /* decode at avatar size, not at the photo's full size */
            ),
            title: Row(children: [
              Flexible(
                child: Text(cleanServerText(ad['advertiser_name'] ?? ad['title']),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              if (_verified || familyFlagOf(widget.ad))
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: VerifiedMarks(
                      key: const Key('ad_advertiser_verified'),
                      verified: _verified,
                      family: familyFlagOf(widget.ad),
                      size: 16,
                      color: const Color(0xFF1877F2)),
                ),
            ]),
            subtitle: Row(children: [
              Text(tr('Sponsored'), style: TextStyle(fontSize: 12, color: grey)),
              const SizedBox(width: 4),
              Icon(Icons.public, size: 12, color: grey),
            ]),
          ),
          /* a post ad promotes a real post: the post is drawn whole, with its own reactions,
             comments and share, and every one of them acts on the original post (the post map's
             own post_id), never on the ad. Only the ad's message box and its old CTA wording are
             gone; the wide call to action below sits under the post as well. */
          if (_post != null)
            PostCard(key: const Key('ad_post'), post: _post!)
          else ...[
            if (_postId > 0 && _postLoading)
              const LinearProgressIndicator(key: Key('ad_post_loading')),
          if (adBody(ad).isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(adBody(ad), style: const TextStyle(fontSize: 15.5, height: 1.35)),
            ),
          if (video.isNotEmpty)
            InkWell(
              onTap: tap,
              child: AspectRatio(
                aspectRatio: 1.91,
                child: Stack(fit: StackFit.expand, children: [
                  if (image.isNotEmpty)
                    imageBuilder != null
                        ? imageBuilder(image)
                        : CachedNetworkImage(
                            imageUrl: image,
                            memCacheWidth: 1080,
                            fit: BoxFit.cover,
                            width: double.infinity,
                            errorWidget: (_, __, ___) => _creativeFallback(ad))
                  else
                    Container(color: Colors.black),
                  /* the site's ad video: autoplay, muted, looping, with a sound button */
                  AdVideo(key: ValueKey('ad-video-$video'), url: video, active: true, muted: _muted),
                  PositionedDirectional(
                    end: 8,
                    bottom: 8,
                    child: Material(
                      color: Colors.black54,
                      shape: const CircleBorder(),
                      child: IconButton(
                        key: const Key('ad_sound'),
                        iconSize: 18,
                        tooltip: tr(_muted ? 'Unmute' : 'Mute'),
                        icon: Icon(_muted ? Icons.volume_off : Icons.volume_up, color: Colors.white),
                        onPressed: () => setState(() => _muted = !_muted),
                      ),
                    ),
                  ),
                ]),
              ),
            )
          else if (image.isNotEmpty)
            InkWell(
              onTap: tap,
              child: AspectRatio(
                aspectRatio: 1.91,
                child: imageBuilder != null
                    ? imageBuilder(image)
                    : CachedNetworkImage(
                        imageUrl: image,
                        memCacheWidth: 1080,
                        fit: BoxFit.cover,
                        width: double.infinity,
                        errorWidget: (_, __, ___) => _creativeFallback(ad)),
              ),
            ),
          ],
          /* The one call to action sits under either creative: a campaign's own image or video,
             or the post a post ad promotes. It used to live inside the plain-creative branch,
             so a post ad had no button of its own at all. */
          Container(
            color: Theme.of(context).brightness == Brightness.dark ? Colors.white10 : const Color(0xFFF0F2F5),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                /* One line, never broken inside a word: a narrow column split the advertiser's name
                   into "Mahmo"/"ud Ali" next to the buttons (device report, M71-O). */
                Text(cleanServerText(ad['title']),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                /* One call to action, the full width of the card, in the site's own words for an
                   ad button. The "Send message" button is gone: an ad is a display, not a
                   conversation, and a second button halved the one that matters. */
                if (cta.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  FilledButton(key: const Key('ad_cta'), onPressed: tap, child: Text(cta)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
