import 'package:flutter_test/flutter_test.dart';

import 'package:alsrori_app/utilities/ai_api.dart';

Map<String, dynamic> answer(int code, Object? body) => {'statusCode': code, 'body': body};

void main() {
  tearDown(() {
    aiRequest = (endpoint, {body}) async => throw StateError('no request expected');
  });

  test('the options come from the site, including its switched-off picture route', () async {
    aiRequest = (endpoint, {body}) async {
      expect(endpoint, 'feed/ai/options');
      return answer(200, {
        'status': 'success',
        'data': {
          'mode': 'live',
          'post': 1,
          'blog': 1,
          'image': 0,
          'text_credits_enabled': 1,
          'credits': 0,
          'words_balance': 400,
          'images_balance': 0,
        }
      });
    };
    final o = await fetchAiOptions();
    expect(o.post, isTrue);
    expect(o.blog, isTrue);
    expect(o.image, isFalse, reason: 'the site answers image:0 while its picture provider has no key');
    expect(o.wordsLeft, 400);
    expect(o.canWrite, isTrue);
  });

  test('the prompt is the only field the text route is given', () async {
    aiRequest = (endpoint, {body}) async {
      expect(endpoint, 'feed/ai/text');
      expect(body, {'prompt': 'اكتب عن القهوة'});
      return answer(200, {
        'status': 'success',
        'data': {'text': 'القهوة صباحٌ آخر.'}
      });
    };
    expect(await generateAiText('  اكتب عن القهوة  '), 'القهوة صباحٌ آخر.');
  });

  test('a refused generation carries the site\'s own sentence', () async {
    aiRequest = (endpoint, {body}) async => answer(400, {
          'status': 'error',
          'message': 'رصيد الذكاء الاصطناعي غير كافٍ',
        });
    await expectLater(
      generateAiText('اكتب'),
      throwsA(isA<AiRefused>().having((e) => e.message, 'message', 'رصيد الذكاء الاصطناعي غير كافٍ')),
    );
  });

  test('an empty prompt is refused before the site is asked', () async {
    var called = false;
    aiRequest = (endpoint, {body}) async {
      called = true;
      return answer(200, {});
    };
    await expectLater(generateAiText('   '), throwsA(isA<AiRefused>()));
    expect(called, isFalse);
  });
}
