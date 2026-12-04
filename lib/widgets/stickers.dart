import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../utilities/functions.dart';

/// One site sticker: the chat token and its image (absolute URL on the site).
class Sticker {
  final String id;
  final String image;
  final String token; // ":STK-<id>:"
  final String thumb; // image_thumb when the site has one (not for gifs)
  const Sticker({required this.id, required this.image, required this.token, this.thumb = ''});
}

/// Test seam: GET feed/stickers -> data[] {id, image, token, image_thumb?}.
Future<Map<String, dynamic>> Function() stickersReader = () => sendAPIRequest('feed/stickers');

List<Sticker>? _cache;

/// The site's sticker list, cached for the session. Null when the route is unreadable:
/// the composer hides the sticker button then.
Future<List<Sticker>?> loadStickers({bool fresh = false}) async {
  if (_cache != null && !fresh) return _cache;
  try {
    final r = await stickersReader().timeout(const Duration(seconds: 15));
    final b = r['body'];
    if (r['statusCode'] == 200 && b is Map && b['status'] == 'success' && b['data'] is List) {
      _cache = [
        for (final e in (b['data'] as List))
          if (e is Map && '${e['token'] ?? ''}'.isNotEmpty && '${e['image'] ?? ''}'.isNotEmpty)
            Sticker(id: '${e['id'] ?? ''}', image: '${e['image']}', token: '${e['token']}', thumb: '${e['image_thumb'] ?? ''}')
      ];
      return _cache;
    }
  } catch (_) {}
  return null;
}

@visibleForTesting
void resetStickersCache([List<Sticker>? seed]) {
  _cache = seed;
}

/// Splits [text] into plain Strings and Stickers. A token only counts at the very start or
/// right after a space - the same rule the site's chat send uses.
List<Object> splitStickerTokens(String text, List<Sticker> stickers) {
  final byToken = {for (final s in stickers) s.token: s};
  final out = <Object>[];
  final re = RegExp(r':STK-[A-Za-z0-9_-]+:');
  var pos = 0;
  for (final m in re.allMatches(text)) {
    final atStart = m.start == 0 || text[m.start - 1] == ' ';
    final s = atStart ? byToken[m.group(0)] : null;
    if (s == null) continue;
    if (m.start > pos) out.add(text.substring(pos, m.start));
    out.add(s);
    pos = m.end;
  }
  if (pos < text.length) out.add(text.substring(pos));
  return out;
}

/// True when [text] holds at least one usable sticker token.
bool hasStickerToken(String text, List<Sticker> stickers) => splitStickerTokens(text, stickers).any((e) => e is Sticker);

/// Renders chat text with stickers as inline images; tokens that are not stickers stay text.
Widget stickerText(String text, List<Sticker> stickers, {TextStyle? style, double stickerSize = 72}) {
  final parts = splitStickerTokens(text, stickers);
  return Text.rich(
    TextSpan(children: [
      for (final p in parts)
        if (p is String)
          TextSpan(text: p)
        else
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Image.network(
                (p as Sticker).thumb.isNotEmpty ? p.thumb : p.image,
                width: stickerSize,
                height: stickerSize,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => Text(p.token, style: style),
              ),
            ),
          ),
    ]),
    style: style,
  );
}

/// Chat text that renders stickers inline when the sticker list is loaded and the text has
/// tokens; otherwise the site's own rendering (plain or HTML) is used.
Widget stickerAwareChatMessage(BuildContext context, String text, bool isCurrentUser, int fontSize) {
  final s = _cache;
  if (s != null && hasStickerToken(text, s)) {
    final color = isCurrentUser || Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black;
    return stickerText(text, s, style: TextStyle(color: color, fontSize: fontSize.toDouble()));
  }
  return parsedChatMessage(context, text, isCurrentUser, fontSize);
}

/// The sticker grid sheet. onPick gets the tapped sticker.
Future<void> showStickerPicker(BuildContext context, List<Sticker> stickers, void Function(Sticker) onPick) {
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: GridView.count(
        key: const ValueKey('sticker-grid'),
        crossAxisCount: 4,
        shrinkWrap: true,
        padding: const EdgeInsets.all(12),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        children: [
          for (final s in stickers)
            InkWell(
              key: ValueKey('sticker-${s.id}'),
              onTap: () {
                Navigator.pop(ctx);
                onPick(s);
              },
              child: Image.network(
                s.thumb.isNotEmpty ? s.thumb : s.image,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined),
              ),
            ),
        ],
      ),
    ),
  );
}
