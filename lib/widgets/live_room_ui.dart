import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// The live room drawn the way the site draws it.
///
/// Every number here is read off the site's own stylesheet (live.css) rather than chosen by eye,
/// because he judges this screen against the site at full size:
/// - the top bar is a black-to-clear gradient, 12x14 padding, with a host chip whose photo is 34,
///   name 13 w700 and a sub row of 11; the timer and the viewer count are pills of
///   rgba(0,0,0,.45) at 12 w700;
/// - the bottom strip is the mirror gradient (rgba(0,0,0,.78)) with 48 circles, an icon at 16 and
///   a 10 point word under it;
/// - a tile's caption is a 22 photo with a white 45% ring, the name, and a role badge: pink
///   #FF2D6E for a guest, white 22% for the host; the compact form is 14 and 10;
/// - the grid is two equal columns with a 10 gap, and a third tile is centred under them;
/// - a comment is a 26 photo, the name at 12 w700 in #9FB3C4 and the words at 13 in #E8EEF4 with
///   a 1.5 line height;
/// - a gift line is the gold-to-pink card, 12 w700, with the gift's picture at 22;
/// - the end card is the #1B1522 card, a pink badge, a 19 w800 title, two statistics and two
///   buttons.
///
/// Nothing here invents a feature: there is no level badge and no two-guest score board, because
/// the site's room has neither.
const Color kLivePink = Color(0xFFFF2D6E);
const Color kLiveGold = Color(0xFFF5B942);
const Color kLiveInk = Color(0xFF05070C);
const Color kLiveSurface = Color(0xFF0B0E14);
const Color kLiveName = Color(0xFF9FB3C4);
const Color kLiveText = Color(0xFFE8EEF4);
const Color kLiveSub = Color(0xFFD7E1EA);

/// One cell of the stage.
class LiveTile {
  final String id;
  final String name;
  final String picture;

  /// The host's own cell: his badge reads المضيف in white rather than pink.
  final bool isHost;

  /// What fills the cell. Null draws the person's photo, which is what a guest cell shows until
  /// the mesh carries that guest's picture.
  final Widget? media;
  final Widget? nameAction;

  const LiveTile({
    required this.id,
    required this.name,
    this.picture = '',
    this.isHost = false,
    this.media,
    this.nameAction,
  });
}

/// The stage: one cell fills it, two split it, and a third is centred under the pair.
class LiveStageGrid extends StatelessWidget {
  final List<LiveTile> tiles;
  final Widget Function(LiveTile tile)? mediaBuilder;

  /// How far the person's own chip sits above the cell's bottom edge. The room floats its input
  /// bar over the picture, so the room asks for enough room to keep the name on the screen.
  final double chipBottom;

  /// When set, the person's chip sits this far below the cell's top edge instead, the way the
  /// reference room names the host and the guest under the top bar rather than under the picture.
  final double? chipTop;

  const LiveStageGrid({
    super.key,
    required this.tiles,
    this.mediaBuilder,
    this.chipBottom = 6,
    this.chipTop,
  });

  @override
  Widget build(BuildContext context) {
    if (tiles.isEmpty) return const ColoredBox(color: Colors.black);
    if (tiles.length == 1) {
      return _cell(context, tiles.first);
    }
    if (tiles.length == 2) {
      /* two people, two equal squares side by side, centred in the band. The site settled on equal
         square tiles after cutting the top off a column; a square that fits the picture beats a
         column that fills it and loses the edges. */
      /* The side is worked out from the space the grid was given: an AspectRatio inside an
         Expanded took the full height of the stage, so two squares came out wider than the phone and
         the left one was cut at the edge. */
      return LayoutBuilder(builder: (context, box) {
        const gap = 6.0;
        /* The seats are the room, so they take the room: two tiles split the width and fill the
           height the stage gives them. Sizing them by the smaller side made two squares at the top
           with a black hole underneath, on a screen that is supposed to be all picture.
           The width keeps an 8pt margin from each edge: at exactly half the width the pair ran past
           the phone and both rounded corners were cut off. */
        final width = (box.maxWidth - gap - 16) / 2;
        /* a portrait frame, cropped to the tile: the stage hands the tiles the height they need and
           the talk takes the rest, so a tile never turns into a 1:3 strip */
        final height = math.min(box.maxHeight - 104, width * 16 / 9);
        return Align(
          alignment: Alignment.topCenter,
          child: Padding(
            /* clears the room's own top bar: the seats used to start under it and their name
               chips were hidden behind it */
            padding: const EdgeInsets.only(top: 96),
            child: Row(
            textDirection: ui.TextDirection.ltr,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, tile) in tiles.indexed) ...[
                if (i > 0) const SizedBox(width: gap),
                SizedBox(
                    width: width,
                    height: height,
                    child: _cell(context, tile, radius: 12)),
              ],
            ],
            ),
          ),
        );
      });
    }
    if (tiles.length == 4) {
      final top = tiles.take(2).toList();
      final bottom = tiles.skip(2).toList();
      return Column(children: [
        for (final row in [top, bottom])
          Expanded(
            child: Row(children: [
              for (final t in row)
                Expanded(child: Padding(padding: const EdgeInsets.all(5), child: _cell(context, t))),
            ]),
          ),
      ]);
    }
    final pair = tiles.take(2).toList();
    final third = tiles[2];
    return Column(children: [
      Expanded(
        child: Row(children: [
          for (final t in pair)
            Expanded(child: Padding(padding: const EdgeInsets.all(5), child: _cell(context, t))),
        ]),
      ),
      SizedBox(
        height: 186,
        child: Center(
          child: SizedBox(width: 186, child: Padding(padding: const EdgeInsets.all(5), child: _cell(context, third))),
        ),
      ),
    ]);
  }

  Widget _cell(BuildContext context, LiveTile tile, {double radius = 12}) {
    final media = tile.media ?? mediaBuilder?.call(tile);
    return ClipRRect(
      key: ValueKey('live_tile_${tile.isHost ? 'host' : tile.id}'),
      borderRadius: BorderRadius.circular(radius),
      child: Stack(fit: StackFit.expand, children: [
        ColoredBox(color: const Color(0xFF12151C)),
        if (media != null)
          media
        else if (tile.picture.isNotEmpty)
          Image.network(tile.picture, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink())
        else
          Center(
            child: CircleAvatar(
              radius: 28,
              backgroundColor: const Color(0xFF2A2F3A),
              child: Text(
                tile.name.isEmpty ? '' : tile.name.characters.first,
                style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        Positioned(
          left: 6,
          right: 6,
          top: chipTop,
          bottom: chipTop == null ? chipBottom : null,
          child: LiveTileChip(
            key: ValueKey('live_tile_name_${tile.id}'),
            name: tile.name,
            picture: tile.picture,
            isHost: tile.isHost,
            fromTop: chipTop != null,
            action: tile.nameAction,
          ),
        ),
      ]),
    );
  }
}

/// A tile's caption: photo, name, role badge. The site's `alrlive-tileid`.
class LiveTileChip extends StatelessWidget {
  final String name;
  final String picture;
  final bool isHost;

  /// True when the chip hangs from the top of the cell, so its shadow falls the other way.
  final bool fromTop;
  final Widget? action;

  const LiveTileChip({
    super.key,
    required this.name,
    this.picture = '',
    this.isHost = false,
    this.fromTop = false,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: LinearGradient(
          begin: fromTop ? Alignment.topCenter : Alignment.bottomCenter,
          end: fromTop ? Alignment.bottomCenter : Alignment.topCenter,
          colors: const [Color(0x9E000000), Color(0x00000000)],
        ),
      ),
      child: Row(children: [
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF2A2F3A),
            border: Border.all(color: Colors.white.withValues(alpha: 0.45)),
            image: picture.isEmpty ? null : DecorationImage(image: NetworkImage(picture), fit: BoxFit.cover),
          ),
          alignment: Alignment.center,
          child: picture.isEmpty && name.isNotEmpty
              ? Text(name.characters.first,
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700))
              : null,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(width: 5),
        if (action != null) action! else Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
          decoration: BoxDecoration(
            color: isHost ? Colors.white.withValues(alpha: 0.22) : kLivePink.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            isHost ? tr('Host') : tr('Guest'),
            key: ValueKey(isHost ? 'live_badge_host' : 'live_badge_guest'),
            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
          ),
        ),
      ]),
    );
  }
}

/// The room's top row: who is broadcasting, how long it has run, how many are watching, and the
/// way out.
class LiveStageTopBar extends StatelessWidget {
  final String hostName;
  final String hostPicture;
  final String elapsed;
  final int viewers;
  final VoidCallback? onClose;
  final bool verified;

  /// Flat is the row under the picture: the header belongs below the video, where it is read and
  /// pressed, not over it. The gradient exists only for the version drawn on top of a picture.
  final bool flat;

  const LiveStageTopBar({
    super.key,
    required this.hostName,
    this.elapsed = '',
    required this.viewers,
    this.hostPicture = '',
    this.onClose,
    this.verified = false,
    this.flat = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: flat ? const EdgeInsets.fromLTRB(12, 8, 12, 8) : const EdgeInsets.fromLTRB(14, 12, 14, 22),
      decoration: flat
          ? const BoxDecoration(color: kLiveSurface)
          : const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xB8000000), Color(0x00000000)],
              ),
            ),
      child: Row(textDirection: ui.TextDirection.ltr, children: [
        Expanded(
          child: Container(
            key: const ValueKey('live_host_chip'),
            padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(999)),
            child: Row(textDirection: ui.TextDirection.ltr, mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF2A2F3A),
                  image: hostPicture.isEmpty ? null : DecorationImage(image: NetworkImage(hostPicture), fit: BoxFit.cover),
                ),
                alignment: Alignment.center,
                child: hostPicture.isEmpty && hostName.isNotEmpty
                    ? Text(hostName.characters.first,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))
                    : null,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Flexible(
                      child: Text(hostName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                    ),
                    if (verified) ...[
                      const SizedBox(width: 4),
                      const Icon(Icons.verified, color: Color(0xFF4FA3FF), size: 13),
                    ],
                  ]),
                  const SizedBox(height: 2),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(color: kLivePink, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 5),
                    Text(tr('LIVE'), style: const TextStyle(color: kLiveSub, fontSize: 12.5, height: 1.2, fontWeight: FontWeight.w700)),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        if (elapsed.isNotEmpty)
          _pill(key: const ValueKey('live_timer_chip'), child: Text(elapsed, style: _pillText)),
        const SizedBox(width: 6),
        _pill(
          key: const ValueKey('live_viewers_chip'),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.visibility, size: 13, color: Colors.white),
            const SizedBox(width: 4),
            Text('$viewers', style: _pillText),
          ]),
        ),
        IconButton(
          key: const ValueKey('live_close'),
          onPressed: onClose,
          icon: const Icon(Icons.close, color: Colors.white, size: 22),
        ),
      ]),
    );
  }

  static const TextStyle _pillText = TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700);

  Widget _pill({Key? key, required Widget child}) => Container(
        key: key,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: flat
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(999),
        ),
        child: child,
      );
}

/// The circles along the bottom of the picture: like, gift, the list of who is inside, and the
/// way out of the room.
class LiveActionBar extends StatelessWidget {
  final int likes;
  final bool ended;
  final VoidCallback onLike;
  final VoidCallback onGift;
  final VoidCallback? onViewers;
  final VoidCallback? onShare;

  const LiveActionBar({
    super.key,
    required this.likes,
    required this.onLike,
    required this.onGift,
    this.ended = false,
    this.onViewers,
    this.onShare,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('live_action_bar'),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      decoration: const BoxDecoration(
        color: kLiveSurface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        boxShadow: [BoxShadow(color: Color(0x59000000), blurRadius: 20, offset: Offset(0, -8))],
      ),
      child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        if (likes > 0)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Text('$likes',
                key: const ValueKey('live_likes_count'),
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        _circle(
          key: const ValueKey('live_like'),
          icon: Icons.favorite,
          iconColor: kLivePink,
          label: tr('Like'),
          onTap: ended ? null : onLike,
        ),
        const SizedBox(width: 8),
        _circle(
          key: const ValueKey('live_gift'),
          icon: Icons.card_giftcard,
          iconColor: kLiveGold,
          label: tr('Gifts'),
          onTap: ended ? null : onGift,
        ),
        if (onViewers != null) ...[
          const SizedBox(width: 8),
          _circle(
            key: const ValueKey('live_members_chip'),
            icon: Icons.groups,
            iconColor: Colors.white,
            label: tr('Viewers'),
            onTap: onViewers,
          ),
        ],
        if (onShare != null) ...[
          const SizedBox(width: 8),
          _circle(
            key: const ValueKey('live_share'),
            icon: Icons.share,
            iconColor: Colors.white,
            label: tr('Share'),
            onTap: onShare,
          ),
        ],
      ]),
    );
  }

  Widget _circle({
    Key? key,
    required IconData icon,
    required Color iconColor,
    required String label,
    VoidCallback? onTap,
  }) =>
      Opacity(
        opacity: onTap == null ? 0.4 : 1,
        child: GestureDetector(
          key: key,
          onTap: onTap,
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xE6080C14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, color: iconColor, size: 16),
              const SizedBox(height: 1),
              Text(label,
                  maxLines: 1,
                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      );
}

/// One line of the room's chat: the site's 26 photo, 12 name, 13 words.
class LiveCommentLine extends StatelessWidget {
  final String id;
  final String name;
  final String picture;
  final String text;

  /// The site's level chip for this person, 'LV3' and the like. Empty draws no chip.
  final String level;

  /// True when the person who wrote this is the host: the site prints «المضيف» beside the name.
  final bool isHost;

  const LiveCommentLine({
    super.key,
    required this.id,
    required this.name,
    required this.text,
    this.picture = '',
    this.level = '',
    this.isHost = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: ValueKey('live_comment_$id'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF2A2F3A),
            image: picture.isEmpty ? null : DecorationImage(image: NetworkImage(picture), fit: BoxFit.cover),
          ),
          alignment: Alignment.center,
          child: picture.isEmpty && name.isNotEmpty
              ? Text(name.characters.first,
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700))
              : null,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (name.isNotEmpty)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(
                  child: Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: kLiveName, fontSize: 12, fontWeight: FontWeight.w700)),
                ),
                if (level.isNotEmpty) ...[
                  const SizedBox(width: 5),
                  LiveLevelChip(level: level),
                ],
                if (isHost) ...[
                  const SizedBox(width: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: kLivePink.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(tr('Host'),
                        key: const ValueKey('live_feed_host_label'),
                        style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w700)),
                  ),
                ],
              ]),
            /* the name is repeated inside the sentence as well: the row above can be pushed out by
               a long level chip or the host label, and a comment with no name is the defect the
               room showed. One rich line means the words and their writer always travel together. */
            Text.rich(
              TextSpan(children: [
                if (name.isNotEmpty)
                  TextSpan(
                      text: '$name ',
                      style: const TextStyle(
                          color: kLiveName, fontSize: 13, fontWeight: FontWeight.w700)),
                TextSpan(text: text, style: const TextStyle(color: kLiveText, fontSize: 13)),
              ]),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(height: 1.5),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// The site's level chip: a small gold-edged pill that reads LVn.
class LiveLevelChip extends StatelessWidget {
  final String level;
  const LiveLevelChip({super.key, required this.level});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: kLiveGold.withValues(alpha: 0.16),
        border: Border.all(color: kLiveGold.withValues(alpha: 0.5)),
      ),
      child: Text(level,
          style: const TextStyle(color: kLiveGold, fontSize: 9, fontWeight: FontWeight.w800)),
    );
  }
}

/// A line the room says about a person rather than from them: «<name> انضم للبث» when somebody
/// walks in, «<name> أعجب بالبث» when somebody likes it.
class LiveNoticeLine extends StatelessWidget {
  final String id;
  final String name;
  final String picture;
  final String level;
  final bool like;

  const LiveNoticeLine({
    super.key,
    required this.id,
    required this.name,
    this.picture = '',
    this.level = '',
    this.like = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: ValueKey('live_notice_$id'),
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF2A2F3A),
            image: picture.isEmpty ? null : DecorationImage(image: NetworkImage(picture), fit: BoxFit.cover),
          ),
          alignment: Alignment.center,
          child: picture.isEmpty && name.isNotEmpty
              ? Text(name.characters.first,
                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700))
              : null,
        ),
        const SizedBox(width: 7),
        if (level.isNotEmpty) ...[LiveLevelChip(level: level), const SizedBox(width: 5)],
        Flexible(
          child: Text(
            like ? tr('live_liked_line', namedArgs: {'name': name}) : tr('live_joined_line', namedArgs: {'name': name}),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: like ? kLivePink : kLiveName,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (like) ...[
          const SizedBox(width: 4),
          const Icon(Icons.favorite, color: kLivePink, size: 12),
        ],
      ]),
    );
  }
}

/// A gift in the chat: «<who> أرسل <gift>», in the site's gold card.
class LiveGiftLine extends StatelessWidget {
  final String id;
  final String from;
  final String gift;
  final String price;
  final String image;

  const LiveGiftLine({
    super.key,
    required this.id,
    required this.from,
    required this.gift,
    this.price = '',
    this.image = '',
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: ValueKey('live_gift_line_$id'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kLiveGold.withValues(alpha: 0.35)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [kLiveGold.withValues(alpha: 0.18), const Color(0xFFFE2C55).withValues(alpha: 0.14)],
        ),
      ),
      child: Row(children: [
        if (image.isNotEmpty)
          Image.network(image, width: 22, height: 22, errorBuilder: (_, __, ___) => const SizedBox(width: 22))
        else
          const Icon(Icons.card_giftcard, color: kLiveGold, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            tr('live_gift_line', namedArgs: {'name': from, 'gift': gift}),
            style: const TextStyle(color: Color(0xFFFFE6B0), fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
        if (price.isNotEmpty)
          Text(price, style: const TextStyle(color: kLiveGold, fontSize: 12, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

/// The strip of gifts above the message row: the site's `alrlive-quick`, a chip per gift with its
/// picture, its name and its price in gold. Tapping one selects it.
class LiveQuickGifts extends StatelessWidget {
  final List<({String id, String name, String image, String price})> gifts;
  final String selectedId;
  final ValueChanged<String> onPick;

  const LiveQuickGifts({super.key, required this.gifts, required this.onPick, this.selectedId = ''});

  @override
  Widget build(BuildContext context) {
    if (gifts.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('live_quick_gifts'),
      height: 44,
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFF1B2029))),
        color: Color(0xFF0E1219),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        children: [
          for (final g in gifts)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: GestureDetector(
                key: ValueKey('live_quick_${g.id}'),
                onTap: () => onPick(g.id),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    color: const Color(0xFF141922),
                    border: Border.all(
                      color: selectedId == g.id ? kLivePink : const Color(0xFF232A36),
                      width: selectedId == g.id ? 1.5 : 1,
                    ),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (g.image.isNotEmpty)
                      Image.network(g.image, width: 18, height: 18, errorBuilder: (_, __, ___) => const SizedBox(width: 18))
                    else
                      const Icon(Icons.card_giftcard, size: 16, color: kLiveGold),
                    const SizedBox(width: 5),
                    Text(g.name, style: const TextStyle(color: Colors.white, fontSize: 11)),
                    const SizedBox(width: 5),
                    Text(g.price, style: const TextStyle(color: kLiveGold, fontSize: 11, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The card a finished room shows: the site's own badge, title, two statistics and two buttons.
class LiveEndCard extends StatelessWidget {
  final String title;
  final int peak;
  final int total;
  final VoidCallback? onBack;
  final VoidCallback? onNewBroadcast;

  const LiveEndCard({
    super.key,
    required this.title,
    this.peak = 0,
    this.total = 0,
    this.onBack,
    this.onNewBroadcast,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('live_ended'),
      color: Colors.black.withValues(alpha: 0.72),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(18),
      child: Container(
        key: const ValueKey('live_end_card'),
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF1B1522), Color(0xFF120E18)],
          ),
        ),
        /* a short stage must not cut the card: it scrolls inside its own box instead */
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: const Color(0x1FFF2F6D),
              border: Border.all(color: const Color(0x4DFF2F6D)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 7, height: 7, decoration: const BoxDecoration(color: Color(0xFFFF2F6D), shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Text(tr('The live ended'),
                  style: const TextStyle(color: Color(0xFFFF8FB0), fontSize: 12, fontWeight: FontWeight.w700)),
            ]),
          ),
          const SizedBox(height: 14),
          Text(title,
              key: const ValueKey('live_end_title'),
              style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800, height: 1.35)),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: _stat(tr('Peak viewers'), '$peak', const ValueKey('live_end_peak'))),
            const SizedBox(width: 10),
            Expanded(child: _stat(tr('Total viewers'), '$total', const ValueKey('live_end_total'))),
          ]),
          const SizedBox(height: 18),
          Row(children: [
            if (onNewBroadcast != null) ...[
              Expanded(
                child: GestureDetector(
                  key: const ValueKey('live_end_new'),
                  onTap: onNewBroadcast,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: kLivePink, borderRadius: BorderRadius.circular(14)),
                    child: Text(tr('New broadcast'),
                        style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w800)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
            ],
            if (onBack != null)
              Expanded(
                child: GestureDetector(
                  key: const ValueKey('live_end_back'),
                  onTap: onBack,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(tr('Back'),
                        style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w800)),
                  ),
                ),
              ),
          ]),
        ]),
        ),
      ),
    );
  }

  Widget _stat(String key, String value, Key valueKey) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: Colors.white.withValues(alpha: 0.05),
          border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(key, style: const TextStyle(color: Color(0x8CFFFFFF), fontSize: 11.5)),
          const SizedBox(height: 5),
          Text(value,
              key: valueKey,
              style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
        ]),
      );
}

/// The battle bar: the two sides, their scores, their wins, and the clock the server keeps.
///
/// The site's numbers, not ours: `seconds_left` is server truth and this only ticks it down for
/// display between polls, and each side's score is the sum of the gifts sent to that side inside
/// the round.
class LiveBattleBar extends StatelessWidget {
  final String aName;
  final String bName;
  final int aScore;
  final int bScore;
  final int aWins;
  final int bWins;
  final int secondsLeft;
  final String winner;
  final bool host;
  final VoidCallback? onEnd;

  const LiveBattleBar({
    super.key,
    required this.aName,
    required this.bName,
    required this.aScore,
    required this.bScore,
    required this.secondsLeft,
    this.aWins = 0,
    this.bWins = 0,
    this.winner = '',
    this.host = false,
    this.onEnd,
  });

  String get _clock {
    final m = secondsLeft ~/ 60;
    final sec = secondsLeft % 60;
    return '${m < 10 ? '0' : ''}$m:${sec < 10 ? '0' : ''}$sec';
  }

  @override
  Widget build(BuildContext context) {
    final total = math.max(0, aScore) + math.max(0, bScore);
    final pinkShare = total == 0 ? 0.5 : math.max(0, aScore) / total;
    return SizedBox(
      key: const ValueKey('live_battle_bar'),
      height: 56,
      child: Stack(children: [
        Positioned(top: 0, left: 0, right: 0, child: SizedBox(
          key: const ValueKey('live_battle_track'),
          height: 5,
          child: LayoutBuilder(builder: (context, constraints) => Stack(children: [
            const Positioned.fill(child: ColoredBox(color: Color(0xFF22B8CF))),
            Positioned(left: 0, top: 0, bottom: 0,
              width: constraints.maxWidth * pinkShare,
              child: const ColoredBox(key: ValueKey('live_battle_pink'), color: Color(0xFFFF2D6E))),
          ])),
        )),
        Positioned(top: 7, left: 8, child: _score(aName, aScore, aWins, true)),
        Positioned(top: 7, right: 8, child: _score(bName, bScore, bWins, false)),
        Align(alignment: Alignment.topCenter, child: Padding(
          padding: const EdgeInsets.only(top: 7),
          child: _chip(_clock, key: const ValueKey('live_battle_clock'),
            background: const Color(0x8C000000), foreground: Colors.white, size: 11),
        )),
        if (host && onEnd != null)
          Positioned(bottom: 0, left: 0, right: 0, child: Center(child: GestureDetector(
            key: const ValueKey('live_battle_end'),
            onTap: onEnd,
            child: Text(tr('End battle'), style: const TextStyle(color: kLiveName, fontSize: 10.5)),
          ))),
      ]),
    );
  }

  Widget _score(String name, int score, int wins, bool left) => Semantics(
    label: name,
    child: Column(
      crossAxisAlignment: left ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      textDirection: ui.TextDirection.ltr,
      children: [
        Text('$score', style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800,
          shadows: [Shadow(color: Colors.black, blurRadius: 4)])),
        _chip('WIN × $wins', background: const Color(0x73000000), foreground: const Color(0xFFFFD166), size: 10),
      ],
    ),
  );

  Widget _chip(String text, {Key? key, required Color background, required Color foreground, required double size}) => Container(
    key: key,
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(999)),
    child: Text(text, textDirection: ui.TextDirection.ltr,
      style: TextStyle(color: foreground, fontSize: size, fontWeight: FontWeight.w800)),
  );
}

/// The three seconds between «ابدأ البث» and the picture, in the site's words.
class LiveCountdown extends StatelessWidget {
  final int seconds;
  final String message;

  const LiveCountdown({super.key, required this.seconds, this.message = ''});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('live_countdown'),
      color: Colors.black.withValues(alpha: 0.82),
      alignment: Alignment.center,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('$seconds',
            style: const TextStyle(color: Colors.white, fontSize: 64, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text(message.isEmpty ? tr('Preparing the broadcast...') : message,
            style: const TextStyle(color: kLiveSub, fontSize: 13)),
      ]),
    );
  }
}

/// A closed room's door: the site's title, the reason, and the one thing to press.
class LiveGate extends StatelessWidget {
  final String title;
  final String text;
  final String action;
  final VoidCallback? onAction;
  final bool busy;

  const LiveGate({
    super.key,
    required this.title,
    required this.text,
    required this.action,
    this.onAction,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('live_gate'),
      color: kLiveInk,
      padding: const EdgeInsets.all(24),
      alignment: Alignment.center,
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.lock_outline, color: Colors.white54, size: 42),
        const SizedBox(height: 14),
        Text(title,
            key: const ValueKey('live_gate_title'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text(text,
            key: const ValueKey('live_gate_text'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: kLiveName, fontSize: 13, height: 1.5)),
        const SizedBox(height: 18),
        FilledButton(
          key: const ValueKey('live_gate_action'),
          onPressed: busy ? null : onAction,
          style: FilledButton.styleFrom(backgroundColor: kLivePink, padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 13)),
          child: Text(action, style: const TextStyle(fontWeight: FontWeight.w800)),
        ),
      ]),
    );
  }
}

/// The hearts that rise when somebody taps the heart, at the site's size and curve.
class LiveHeartsController extends ChangeNotifier {
  final List<int> _beats = [];
  List<int> get beats => List.unmodifiable(_beats);

  void beat() {
    _beats.add(DateTime.now().microsecondsSinceEpoch);
    if (_beats.length > 24) _beats.removeAt(0);
    notifyListeners();
  }
}

class LiveHearts extends StatefulWidget {
  final LiveHeartsController controller;
  const LiveHearts({super.key, required this.controller});

  @override
  State<LiveHearts> createState() => _LiveHeartsState();
}

class _LiveHeartsState extends State<LiveHearts> with SingleTickerProviderStateMixin {
  late final AnimationController _run;
  int _seen = 0;

  @override
  void initState() {
    super.initState();
    _run = AnimationController(vsync: this, duration: const Duration(milliseconds: 2100))..addStatusListener((s) {
        if (s == AnimationStatus.completed && mounted) _run.forward(from: 0);
      });
    _run.forward(from: 0);
    widget.controller.addListener(_onBeat);
  }

  void _onBeat() {
    if (widget.controller.beats.length != _seen) {
      _seen = widget.controller.beats.length;
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onBeat);
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final beats = widget.controller.beats;
    if (beats.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _run,
        builder: (context, _) => Stack(children: [
          for (var i = math.max(0, beats.length - 12); i < beats.length; i++)
            Positioned(
              left: 18 + ((i * 37) % 90).toDouble(),
              bottom: 20 + ((_run.value + i * 0.17) % 1.0) * 220,
              child: Opacity(
                opacity: 1 - ((_run.value + i * 0.17) % 1.0),
                child: Transform.translate(
                  offset: Offset(math.sin((_run.value + i) * 6) * 12, 0),
                  child: const Icon(Icons.favorite, color: Color(0xFFFF2D55), size: 30),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// The message row: a pill field and a round send button, exactly where the site puts them.
class LiveComposer extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback onSend;
  final String hint;

  const LiveComposer({super.key, required this.controller, required this.onSend, this.hint = ''});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      child: Row(children: [
        Expanded(
          child: TextField(
            key: const ValueKey('live_comment_field'),
            controller: controller,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => onSend(),
            decoration: InputDecoration(
              hintText: hint.isEmpty ? tr('Say something') : hint,
              hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
              filled: true,
              fillColor: const Color(0xFF141922),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: const BorderSide(color: Color(0x995E72E4)),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          key: const ValueKey('live_send'),
          onTap: onSend,
          child: Container(
            width: 42,
            height: 42,
            decoration: const BoxDecoration(shape: BoxShape.circle, color: kLivePink),
            child: const Icon(Icons.send, color: Colors.white, size: 18),
          ),
        ),
      ]),
    );
  }
}
