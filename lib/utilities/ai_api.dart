import 'package:easy_localization/easy_localization.dart';

import 'functions.dart';

/// The site's AI writing routes, text only.
///
/// `feed/ai/options` is the site's own answer about what is switched on. It answers `image: 0`
/// while the site's picture provider has no key, so the app never offers a generation it cannot
/// get: the composer's AI sheet reads this first and keeps the picture path out.
class AiOptions {
  /// Writing for a post, for a blog, and pictures: the site's own three switches.
  final bool post;
  final bool blog;
  final bool image;

  /// The account's balance: [credits] is the general AI credit, [wordsBalance] the words left.
  final int credits;
  final int wordsBalance;
  final int imagesBalance;

  /// Credits one written word costs. The site charges three: its own grant note reads
  /// «500 كريدت (~166 كلمة)», and two measured generations moved the balance by exactly three
  /// credits a word. `feed/ai/options` carries no cost field today, so the site's rate is the
  /// default and a cost field the site adds later is read without changing the shape here.
  final int creditsPerWord;

  const AiOptions({
    this.post = false,
    this.blog = false,
    this.image = false,
    this.credits = 0,
    this.wordsBalance = 0,
    this.imagesBalance = 0,
    this.creditsPerWord = 3,
  });

  factory AiOptions.from(Map data) => AiOptions(
        post: _flag(data['post']),
        blog: _flag(data['blog']),
        image: _flag(data['image']),
        credits: _int(data['credits']),
        wordsBalance: _int(data['words_balance']),
        imagesBalance: _int(data['images_balance']),
        creditsPerWord: _int(data['ai_generated_word_cost']) > 0
            ? _int(data['ai_generated_word_cost'])
            : (_int(data['word_cost']) > 0 ? _int(data['word_cost']) : 3),
      );

  bool get canWrite => post || blog;

  /// What the sheet shows as the balance, from whichever counter the site filled.
  int get wordsLeft => wordsBalance > 0 ? wordsBalance : credits;

  /// The least a generation can cost, so a balance under it is a balance that cannot write.
  int get minimumGeneration => creditsPerWord * 10;
}

/// The site's own sentence when it refuses a generation: no credit, no prompt, a switched-off
/// route. Screens show this instead of inventing a message.
class AiRefused implements Exception {
  final String message;
  const AiRefused(this.message);
  @override
  String toString() => message;
}

bool _flag(dynamic v) => v == true || v == 1 || '$v'.trim() == '1' || '$v'.trim().toLowerCase() == 'true';

int _int(dynamic v) => v is int ? v : (int.tryParse('${v ?? ''}'.trim()) ?? 0);

Map _body(Map<String, dynamic> answer) {
  final b = answer['body'];
  return b is Map ? Map<String, dynamic>.from(b) : const {};
}

Map _data(Map<String, dynamic> answer) {
  final b = _body(answer);
  final d = b['data'];
  return d is Map ? Map<String, dynamic>.from(d) : b;
}

String _sentence(Map<String, dynamic> answer) {
  final b = _body(answer);
  for (final k in const ['message', 'error', 'msg']) {
    final v = '${b[k] ?? ''}'.trim();
    if (v.isNotEmpty) return v;
  }
  return '';
}

/// The two calls, replaceable so a test answers without a network and a screen is not wired to the
/// transport directly.
Future<Map<String, dynamic>> Function(String endpoint, {Map<String, dynamic>? body}) aiRequest =
    (endpoint, {body}) async =>
        await sendAPIRequest(endpoint, method: body == null ? 'GET' : 'POST', body: body);

/// What the site has switched on for this account.
Future<AiOptions> fetchAiOptions() async {
  final answer = await aiRequest('feed/ai/options');
  if ((answer['statusCode'] as int? ?? 0) != 200) {
    throw AiRefused(_sentence(answer).isNotEmpty ? _sentence(answer) : tr('The site did not answer. Try again.'));
  }
  return AiOptions.from(_data(answer));
}

/// Asks the site to write a text from [prompt] and hands back what it wrote.
///
/// The body is the one field the site asked for: a request without `prompt` is answered
/// «تحتاج إلى إدخال موجه لإنشاء نص», which is how the field name was confirmed against the live
/// route. Everything else - the model, the length, the credit - is the site's business.
Future<String> generateAiText(String prompt) async {
  final clean = prompt.trim();
  if (clean.isEmpty) throw AiRefused(tr('Write what the text should be about first.'));
  final answer = await aiRequest('feed/ai/text', body: {'prompt': clean});
  final status = answer['statusCode'] as int? ?? 0;
  final body = _body(answer);
  final failed = status != 200 || '${body['status'] ?? ''}'.trim() == 'error';
  if (failed) {
    throw AiRefused(_sentence(answer).isNotEmpty ? _sentence(answer) : tr('The site did not write it. Try again.'));
  }
  final data = _data(answer);
  for (final key in const ['text', 'content', 'result', 'output', 'body', 'answer']) {
    final v = '${data[key] ?? ''}'.trim();
    if (v.isNotEmpty) return v;
  }
  throw AiRefused(tr('The site answered with no text. Try again.'));
}
