import 'package:flutter/material.dart';

import 'functions.dart';

/// A post's colored background, the way the site's composer draws it: a gradient of two colors,
/// or a pattern image, with the post text on top in the pattern's own text color.
///
/// The site sends a colored post with its pattern id (`colored_pattern`, the same field the
/// composer posts) and can also send the colors inline. Both shapes are read here: the inline
/// values first, then the pattern id resolved against the patterns the app has seen from
/// GET feed/composer/options. A post with neither has no background, which is what a plain post is.
class PostPattern {
  final int id;
  final String type; // 'color' or 'image'
  final String image;
  final Color? color1, color2;
  final Color textColor;

  const PostPattern({
    this.id = 0,
    this.type = 'color',
    this.image = '',
    this.color1,
    this.color2,
    this.textColor = Colors.white,
  });

  bool get isImage => type == 'image' && image.isNotEmpty;
}

/// `#rrggbb`, `#aarrggbb` or a bare hex string, and null for anything else.
Color? postPatternColor(dynamic v) {
  final s = (v ?? '').toString().trim().replaceFirst('#', '');
  if (s.length != 6 && s.length != 8) return null;
  final n = int.tryParse(s, radix: 16);
  if (n == null) return null;
  return Color(s.length == 8 ? n : 0xFF000000 | n);
}

int _idOf(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;

/// Feed posts carry the image path relative to the site's uploads folder; the composer options
/// carry it absolute. Both resolve to a URL here.
const String kPostPatternUploads = 'https://alsrori.com/content/uploads/';

String postPatternImageUrl(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return '';
  if (s.startsWith('http://') || s.startsWith('https://')) return s;
  return kPostPatternUploads + (s.startsWith('/') ? s.substring(1) : s);
}

/// A colored post as the feed sends it: an object with string values, for example
/// `{"pattern_id":"5","type":"image","background_image":"patterns/5.jpg",
///   "background_color_1":null,"background_color_2":null,"text_color":"#FFFFFF"}`.
/// The composer options list is the other shape (an int id and an absolute image URL), so both
/// are accepted and neither is required.
PostPattern? postPatternFromObject(dynamic v) {
  if (v is! Map) return null;
  final id = _idOf(v['pattern_id'] ?? v['id']);
  final type = (v['type'] ?? '').toString().trim();
  final img = postPatternImageUrl((v['background_image'] ?? '').toString());
  final c1 = postPatternColor(v['background_color_1']);
  final c2 = postPatternColor(v['background_color_2']);
  if (id <= 0 && img.isEmpty && c1 == null && c2 == null) return null;
  return PostPattern(
    id: id,
    type: type.isNotEmpty ? type : (img.isNotEmpty ? 'image' : 'color'),
    image: img,
    color1: c1,
    color2: c2,
    textColor: postPatternColor(v['text_color']) ?? Colors.white,
  );
}

/// The patterns the app has seen, by id. Filled from GET feed/composer/options, which the
/// composer already reads, so a feed post that carries only a pattern id can still be drawn.
final Map<int, PostPattern> postPatterns = <int, PostPattern>{};

/// Remember the `colored_patterns` list from GET feed/composer/options.
void rememberPostPatterns(dynamic patterns) {
  if (patterns is! List) return;
  for (final p in patterns) {
    if (p is! Map) continue;
    final id = _idOf(p['pattern_id'] ?? p['id']);
    if (id <= 0) continue;
    postPatterns[id] = PostPattern(
      id: id,
      type: (p['type'] ?? 'color').toString(),
      image: (p['background_image'] ?? '').toString(),
      color1: postPatternColor(p['background_color_1']),
      color2: postPatternColor(p['background_color_2']),
      textColor: postPatternColor(p['text_color']) ?? Colors.white,
    );
  }
}

/// GET feed/composer/options, replaceable in tests. Only its `colored_patterns` list is used here.
Future<Map<String, dynamic>> Function() postPatternsFetcher = () => sendAPIRequest('feed/composer/options');

bool _patternsAsked = false;

/// Reads the pattern list once, so a feed post that carries only a pattern id can be drawn even
/// when the composer was never opened. A failure leaves the map as it is; a plain post is still
/// a post.
Future<void> ensurePostPatterns() async {
  if (_patternsAsked || postPatterns.isNotEmpty) return;
  _patternsAsked = true;
  try {
    final r = await postPatternsFetcher();
    final body = r['body'];
    if (r['statusCode'] == 200 && body is Map) {
      final d = body['data'];
      if (d is Map) rememberPostPatterns(d['colored_patterns']);
    }
  } catch (_) {}
}

/// The pattern id a post carries, whichever of the site's field names it used. 0 when none.
int postPatternId(Map post) {
  for (final k in const [
    'colored_pattern',
    'post_colored_pattern',
    'pattern_id',
    'color_id',
    'post_pattern',
  ]) {
    final v = post[k];
    if (v is Map) {
      final id = _idOf(v['pattern_id'] ?? v['id']);
      if (id > 0) return id;
      continue;
    }
    final id = _idOf(v);
    if (id > 0) return id;
  }
  return 0;
}

/// The background for [post], or null when it has none.
PostPattern? postPatternOf(Map post) {
  /* the feed's own shape first: the object carries everything needed, no lookup */
  for (final k in const ['colored_pattern', 'post_colored_pattern', 'post_pattern']) {
    final obj = postPatternFromObject(post[k]);
    if (obj != null) return obj;
  }
  final id = postPatternId(post);
  final inlineImage = (post['background_image'] ?? '').toString();
  final inline1 = postPatternColor(post['background_color_1']);
  final inline2 = postPatternColor(post['background_color_2']);
  if (inlineImage.isNotEmpty || inline1 != null || inline2 != null) {
    return PostPattern(
      id: id,
      type: inlineImage.isNotEmpty ? 'image' : 'color',
      image: inlineImage,
      color1: inline1,
      color2: inline2,
      textColor: postPatternColor(post['text_color']) ?? Colors.white,
    );
  }
  if (id > 0) return postPatterns[id];
  return null;
}

/// A colored post's text on its own background: the gradient or image fills the block and the
/// text sits in the middle of it, the way the site draws it.
class ColoredPostBody extends StatelessWidget {
  final PostPattern pattern;
  final String text;
  const ColoredPostBody({super.key, required this.pattern, required this.text});

  @override
  Widget build(BuildContext context) {
    final c1 = pattern.color1 ?? const Color(0xFF3A1C71);
    final c2 = pattern.color2 ?? c1;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Container(
        key: const Key('post_colored_background'),
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 170),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: pattern.isImage ? null : LinearGradient(colors: [c1, c2]),
          image: pattern.isImage
              ? DecorationImage(image: NetworkImage(pattern.image), fit: BoxFit.cover)
              : null,
        ),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: pattern.textColor,
            fontSize: 20,
            height: 1.35,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
