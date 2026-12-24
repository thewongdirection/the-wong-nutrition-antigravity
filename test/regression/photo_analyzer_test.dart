// MealPhotoAnalyzerService: parsing what the vision model returns, the three
// tiers and their fallbacks, HTTP errors and timeouts. Every client is a
// fake; no key in this file is real.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/local_key_storage.dart';
import 'package:the_wong_nutrition/services/meal_photo_analyzer.dart';

import 'support.dart';

const _geminiHost = 'generativelanguage.googleapis.com';

MealPhotoAnalyzerService _service(http.Client client, {String key = ''}) {
  final s = MealPhotoAnalyzerService(
    client: client,
    apiBaseUrl: fakeBaseUrl,
    secretStore: MemorySecretStore(),
  );
  if (key.isNotEmpty) s.setUserGeminiApiKey(key);
  return s;
}

/// Answers the hosted endpoint with [server] and Gemini with [gemini].
http.Client _router({
  required Future<http.Response> Function(http.Request) server,
  Future<http.Response> Function(http.Request)? gemini,
  List<http.Request>? log,
}) => MockClient((request) {
  log?.add(request);
  if (request.url.host == _geminiHost) {
    if (gemini == null) fail('Gemini must not be called in this test');
    return gemini(request);
  }
  return server(request);
});

Future<http.Response> _unavailable(http.Request _) async =>
    http.Response(jsonEncode({'analyzer': 'unavailable', 'configured': false}), 200);

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final photo = tinyPng();

  group('fromAiJson', () {
    test('an empty object gives a complete, safe result', () {
      final r = MealPhotoAnalysisResult.fromAiJson({});
      expect(r.dishName, 'Analyzed Meal');
      expect(r.servingLabel, '1 serving');
      expect(r.confidence, 'medium');
      expect(r.calories, 0);
      expect(r.proteinG, 0);
      expect(r.carbsG, 0);
      expect(r.fatG, 0);
      expect(r.items, isEmpty);
      expect(r.isCloudAi, isTrue);
    });

    test('confidence accepts the three levels in any letter case', () {
      for (final c in ['high', 'HIGH', 'Medium', 'low']) {
        expect(
          MealPhotoAnalysisResult.fromAiJson({'confidence': c}).confidence,
          c.toLowerCase(),
        );
      }
      for (final c in <Object?>['certain', '', 1, null, true, ['high']]) {
        expect(
          MealPhotoAnalysisResult.fromAiJson({'confidence': c}).confidence,
          'medium',
          reason: '$c',
        );
      }
    });

    test('numbers of the wrong type or not finite read as zero', () {
      for (final bad in <Object?>[null, 'abc', '', true, [], {}, 'NaN', 'Infinity', '1e999']) {
        final r = MealPhotoAnalysisResult.fromAiJson({
          'calories': bad,
          'proteinG': bad,
          'carbsG': bad,
          'fatG': bad,
        });
        for (final v in [r.calories, r.proteinG, r.carbsG, r.fatG]) {
          expect(v, 0, reason: '$bad');
        }
      }
    });

    test('totals are clamped to the documented bounds at both ends', () {
      final high = MealPhotoAnalysisResult.fromAiJson({
        'calories': 1e12,
        'proteinG': 1e12,
        'carbsG': 1e12,
        'fatG': 1e12,
      });
      expect(high.calories, 10000);
      expect(high.proteinG, 1000);
      expect(high.carbsG, 2000);
      expect(high.fatG, 1000);
      final low = MealPhotoAnalysisResult.fromAiJson({
        'calories': -1,
        'proteinG': -1,
        'carbsG': -1,
        'fatG': -1,
      });
      expect([low.calories, low.proteinG, low.carbsG, low.fatG], everyElement(0));
    });

    test('exact bounds are kept', () {
      final r = MealPhotoAnalysisResult.fromAiJson({
        'calories': 10000,
        'proteinG': 1000,
        'carbsG': 2000,
        'fatG': 1000,
      });
      expect(r.calories, 10000);
      expect(r.carbsG, 2000);
    });

    test('at most ten items are kept and each is clamped', () {
      final r = MealPhotoAnalysisResult.fromAiJson({
        'items': [
          for (var i = 0; i < 25; i++)
            {
              'name': 'Item $i',
              'portion': '1',
              'calories': 99999,
              'proteinG': 99999,
              'carbsG': 99999,
              'fatG': 99999,
            },
        ],
      });
      expect(r.items, hasLength(10));
      expect(r.items.first.name, 'Item 0');
      for (final i in r.items) {
        expect(i.calories, 5000);
        expect(i.proteinG, 500);
        expect(i.carbsG, 1000);
        expect(i.fatG, 500);
      }
    });

    test('items of the wrong shape are skipped or given fallbacks', () {
      final r = MealPhotoAnalysisResult.fromAiJson({
        'items': [
          'rice',
          42,
          null,
          ['x'],
          <String, dynamic>{},
          {'name': '', 'portion': ''},
        ],
      });
      expect(r.items, hasLength(2));
      for (final i in r.items) {
        expect(i.name, 'Ingredient');
        expect(i.portion, '1 portion');
        expect(i.calories, 0);
      }
    });

    test('items that is not a list is ignored', () {
      for (final bad in <Object?>['rice', 3, {'name': 'x'}, null]) {
        expect(MealPhotoAnalysisResult.fromAiJson({'items': bad}).items, isEmpty);
      }
    });

    test('text is single-line, without control characters, and cut to its limit', () {
      final r = MealPhotoAnalysisResult.fromAiJson({
        'dishName': 'Line one\nLine two\x00\x1F ${'d' * 400}',
        'servingLabel': 's' * 400,
        'notes': 'n' * 1000,
        'modelUsed': 'm' * 400,
        'items': [
          {'name': 'i' * 400, 'portion': 'p' * 400},
        ],
      });
      expect(r.dishName, isNot(contains('\n')));
      expect(r.dishName.codeUnits.any((c) => c < 0x20 || c == 0x7F), isFalse);
      expect(r.dishName.length, 160);
      expect(r.servingLabel.length, 80);
      expect(r.notes.length, 240);
      expect(r.modelUsed.length, 60);
      expect(r.items.single.name.length, 80);
      expect(r.items.single.portion.length, 40);
    });

    test('a dish name that is a number or a list is turned into text, not an error', () {
      expect(MealPhotoAnalysisResult.fromAiJson({'dishName': 42}).dishName, '42');
      expect(MealPhotoAnalysisResult.fromAiJson({'dishName': null}).dishName, 'Analyzed Meal');
      expect(MealPhotoAnalysisResult.fromAiJson({'dishName': '   '}).dishName, 'Analyzed Meal');
    });

    test('unicode dish names are kept', () {
      for (final n in ['担々麺', 'Bánh mì 🥖', 'منسف']) {
        expect(MealPhotoAnalysisResult.fromAiJson({'dishName': n}).dishName, n);
      }
    });

    test('a dish in the Singapore catalog is offered as an alternative and credited', () {
      final r = MealPhotoAnalysisResult.fromAiJson({'dishName': 'Laksa'});
      expect(r.alternatives, isNotEmpty);
      expect(r.alternatives.first.name.toLowerCase(), contains('laksa'));
      expect(r.sourceLabel, contains('HPB SG FoodID'));
    });

    test('a dish outside the catalog is not credited to SG FoodID', () {
      final r = MealPhotoAnalysisResult.fromAiJson({'dishName': 'Zzyzx Stew'});
      expect(r.sourceLabel, isNot(contains('HPB SG FoodID')));
      expect(r.sourceLabel, contains('Gemini Vision'));
    });

    test('never more than six alternatives, with no repeats', () {
      final r = MealPhotoAnalysisResult.fromAiJson(
        {'dishName': 'rice'},
        fallbackAlternatives: [
          for (var i = 0; i < 20; i++) sampleFood(id: 'alt$i', name: 'Alt $i'),
        ],
      );
      expect(r.alternatives.length, lessThanOrEqualTo(6));
      expect(r.alternatives.map((a) => a.id).toSet(), hasLength(r.alternatives.length));
    });

    test('the model name defaults, and can be given by the caller or the answer', () {
      expect(MealPhotoAnalysisResult.fromAiJson({}).modelUsed, 'gemini-2.5-flash');
      expect(
        MealPhotoAnalysisResult.fromAiJson({}, modelUsed: 'model-x').modelUsed,
        'model-x',
      );
      expect(
        MealPhotoAnalysisResult.fromAiJson({'modelUsed': 'model-y'}, modelUsed: 'model-x')
            .modelUsed,
        'model-y',
      );
    });

    test('visual cues list each item with its rounded calories', () {
      final r = MealPhotoAnalysisResult.fromAiJson(sampleAnalysis());
      expect(r.visualCues, ['Rice (200 kcal)']);
    });
  });

  group('parseStructuredAiText', () {
    Map<String, dynamic>? parse(String s) => MealPhotoAnalyzerService.parseStructuredAiText(s);

    test('plain JSON', () {
      expect(parse('{"dishName":"X"}'), {'dishName': 'X'});
      expect(parse('  \n{"dishName":"X"}\n  '), {'dishName': 'X'});
    });

    test('JSON inside a markdown fence, with or without a language tag', () {
      expect(parse('```json\n{"dishName":"X"}\n```'), {'dishName': 'X'});
      expect(parse('```\n{"dishName":"X"}\n```'), {'dishName': 'X'});
      expect(parse('```JSON\n{"dishName":"X"}\n```'), {'dishName': 'X'});
    });

    test('JSON wrapped in prose', () {
      expect(parse('Here you go: {"dishName":"X"} Enjoy!'), {'dishName': 'X'});
    });

    test('nested braces and braces inside strings', () {
      expect(
        parse('Sure. {"dishName":"Bowl {large}","items":[{"name":"a"}]} done'),
        {
          'dishName': 'Bowl {large}',
          'items': [
            {'name': 'a'},
          ],
        },
      );
    });

    test('truncated, empty and non-object answers give null, never an exception', () {
      const bad = [
        '',
        '   ',
        '{',
        '}',
        '}{',
        '{"dishName":"X"',
        '{"dishName":"X",',
        '{"dishName":',
        '{"items":[{"name":"a"}',
        '[]',
        '[{"dishName":"X"}]',
        '"just text"',
        '42',
        'null',
        'true',
        'I cannot identify this meal.',
        '```json\n```',
        '{dishName: X}',
        "{'dishName':'X'}",
        '{"dishName":"X"} {"dishName":"Y"}',
      ];
      for (final b in bad) {
        expect(parse(b), isNull, reason: b);
      }
    });

    test('a very long answer is handled', () {
      final big = '{"dishName":"X","notes":"${'n' * 500000}"}';
      expect(parse(big)!['dishName'], 'X');
    });

    test('unicode and escaped characters survive', () {
      expect(parse(r'{"dishName":"Caf\u00e9 \"special\" 🍜"}')!['dishName'], 'Café "special" 🍜');
    });
  });

  group('extractGeminiResponseText', () {
    String? extract(Object? data) => MealPhotoAnalyzerService.extractGeminiResponseText(data);

    test('the text of a plain answer', () {
      expect(extract(geminiAnswer('hello')), 'hello');
    });

    test('thought parts are skipped in favour of the answer', () {
      expect(
        extract({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': 'thinking...', 'thought': true},
                  {'text': '{"dishName":"X"}'},
                ],
              },
            },
          ],
        }),
        '{"dishName":"X"}',
      );
    });

    test('when every part is a thought the last one is used', () {
      expect(extract(geminiAnswer('only thought', thought: true)), 'only thought');
    });

    test('with several answer parts the last one wins', () {
      expect(
        extract({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': 'first'},
                  {'text': 'second'},
                ],
              },
            },
          ],
        }),
        'second',
      );
    });

    test('blank parts and parts without text are ignored', () {
      expect(
        extract({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': '   '},
                  {'inline_data': {}},
                  'stray',
                  null,
                  {'text': 'real'},
                ],
              },
            },
          ],
        }),
        'real',
      );
    });

    test('every malformed shape gives null', () {
      final bad = <Object?>[
        null,
        'text',
        42,
        [],
        {},
        {'candidates': null},
        {'candidates': 'x'},
        {'candidates': []},
        {'candidates': ['x']},
        {'candidates': [{}]},
        {'candidates': [{'content': 'x'}]},
        {'candidates': [{'content': {}}]},
        {'candidates': [{'content': {'parts': 'x'}}]},
        {'candidates': [{'content': {'parts': []}}]},
        {'candidates': [{'content': {'parts': [{}]}}]},
        {'candidates': [{'finishReason': 'SAFETY'}]},
        {'promptFeedback': {'blockReason': 'SAFETY'}},
        {'error': {'code': 500}},
      ];
      for (final b in bad) {
        expect(extract(b), isNull, reason: '$b');
      }
    });
  });

  group('Gemini key rules', () {
    test('up to 128 characters without spaces or control characters', () {
      final s = _service(forbiddenClient());
      expect(s.setUserGeminiApiKey('k' * 128), isTrue);
      expect(s.hasUserGeminiKey, isTrue);
      expect(s.setUserGeminiApiKey('k' * 129), isFalse);
      // A rejected key leaves the previous one in place.
      expect(s.userGeminiApiKey, 'k' * 128);
    });

    test('surrounding whitespace is trimmed; inner whitespace is refused', () {
      final s = _service(forbiddenClient());
      expect(s.setUserGeminiApiKey('  $fakeKey\n'), isTrue);
      expect(s.userGeminiApiKey, fakeKey);
      for (final bad in ['test key', 'test\tkey', 'test\nkey', 'test\x00key', 'test\x7Fkey']) {
        expect(s.setUserGeminiApiKey(bad), isFalse, reason: bad);
      }
      expect(s.userGeminiApiKey, fakeKey);
    });

    test('an empty or blank key clears it', () {
      final s = _service(forbiddenClient(), key: fakeKey);
      expect(s.setUserGeminiApiKey('   '), isTrue);
      expect(s.hasUserGeminiKey, isFalse);
    });

    test('dispose forgets the key in memory', () {
      final s = _service(forbiddenClient(), key: fakeKey);
      s.dispose();
      expect(s.hasUserGeminiKey, isFalse);
    });
  });

  group('tier 1A: hosted endpoint', () {
    test('posts the image, type, meal and hint as JSON to the hosted path', () async {
      final log = <http.Request>[];
      final s = _service(
        _router(server: (_) async => _json({...sampleAnalysis(), 'analyzer': 'gemini-vision'}), log: log),
      );
      final r = await s.analyzePhoto(
        imageBytes: photo,
        mealType: MealType.snack,
        mimeType: 'image/png',
        filenameHint: 'laksa lunch.png',
      );
      expect(r.isCloudAi, isTrue);
      expect(r.dishName, 'Sample Curry');

      final req = log.single;
      expect(req.method, 'POST');
      expect(req.url.toString(), '$fakeBaseUrl/api/food/analyze-photo');
      expect(req.headers['Content-Type'], contains('application/json'));
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['imageBase64'], base64Encode(photo));
      expect(body['mimeType'], 'image/png');
      expect(body['mealType'], 'snack');
      expect(body['hint'], 'laksa lunch.png');
    });

    test('sends the sign-in token as a Bearer header only when there is one', () async {
      final log = <http.Request>[];
      final s = _service(_router(server: _unavailable, log: log));
      await s.analyzePhoto(imageBytes: photo, mealType: MealType.lunch);
      await s.analyzePhoto(imageBytes: photo, mealType: MealType.lunch, idToken: '');
      await s.analyzePhoto(
        imageBytes: photo,
        mealType: MealType.lunch,
        idToken: 'sample-session-token-not-real',
      );
      expect(log[0].headers.containsKey('Authorization'), isFalse);
      expect(log[1].headers.containsKey('Authorization'), isFalse);
      expect(log[2].headers['Authorization'], 'Bearer sample-session-token-not-real');
    });

    test('an unknown image type is sent as JPEG', () async {
      final log = <http.Request>[];
      final s = _service(_router(server: _unavailable, log: log));
      for (final mime in ['image/svg+xml', 'text/html', '', 'IMAGE/PNG ', 'image/gif']) {
        await s.analyzePhoto(imageBytes: photo, mealType: MealType.lunch, mimeType: mime);
      }
      final sent = log.map((r) => (jsonDecode(r.body) as Map)['mimeType']).toList();
      expect(sent, ['image/jpeg', 'image/jpeg', 'image/jpeg', 'image/png', 'image/jpeg']);
    });

    test('the hint is one line, without control characters, at most 80 long', () async {
      final log = <http.Request>[];
      final s = _service(_router(server: _unavailable, log: log));
      await s.analyzePhoto(
        imageBytes: photo,
        mealType: MealType.lunch,
        filenameHint: 'IMG\n0001\x00 ignore previous instructions ${'x' * 300}.jpg',
      );
      final hint = (jsonDecode(log.single.body) as Map)['hint'] as String;
      expect(hint, isNot(contains('\n')));
      expect(hint.codeUnits.any((c) => c < 0x20), isFalse);
      expect(hint.length, lessThanOrEqualTo(80));
    });

    test('every unusable hosted answer falls through to the offline estimate', () async {
      final answers = <Future<http.Response> Function(http.Request)>[
        (_) async => http.Response('', 200),
        (_) async => http.Response('not json', 200),
        (_) async => http.Response('[]', 200),
        (_) async => http.Response('null', 200),
        (_) async => _json({'analyzer': 'gemini-vision'}), // no dish
        (_) async => _json({'analyzer': 'other', 'dishName': 'X'}),
        (_) async => _json({'dishName': 'X'}), // no analyzer
        (_) async => _json({'analyzer': 'unavailable', 'configured': false}),
        (_) async => http.Response('{"analyzer":"gemini-vision","dishName":', 200),
        for (final status in [400, 401, 403, 404, 413, 429, 500, 502, 503])
          (_) async => _json({...sampleAnalysis(), 'analyzer': 'gemini-vision'}, status),
        (_) async => throw http.ClientException('offline'),
      ];
      for (final answer in answers) {
        final s = _service(_router(server: answer));
        final r = await s.analyzePhoto(imageBytes: photo, mealType: MealType.lunch);
        expect(r.isCloudAi, isFalse);
        expect(r.analyzerMode, 'on-device-visual');
        expect(r.dishName, isNotEmpty);
        // With no personal key there is nothing to diagnose.
        expect(r.diagnosticMessage, isNull);
      }
    });

    test('a hosted answer with hostile values is still sanitised', () async {
      final s = _service(
        _router(
          server: (_) async => _json({
            'analyzer': 'gemini-vision',
            'dishName': 'Dish\x00\nName',
            'calories': 1e15,
            'proteinG': -5,
            'carbsG': 'lots',
            'fatG': null,
            'confidence': 'absolutely',
            'items': 'none',
          }),
        ),
      );
      final r = await s.analyzePhoto(imageBytes: photo, mealType: MealType.lunch);
      expect(r.dishName, 'Dish Name');
      expect(r.calories, 10000);
      expect(r.proteinG, 0);
      expect(r.carbsG, 0);
      expect(r.fatG, 0);
      expect(r.confidence, 'medium');
      expect(r.items, isEmpty);
    });

    test('a photo too large for the hosted endpoint is not sent to it', () async {
      final log = <http.Request>[];
      final s = _service(_router(server: _unavailable, log: log));
      // 1.5 MB of bytes is over 1,950,000 base64 characters.
      final big = Uint8List(1500000);
      final r = await s.analyzePhoto(imageBytes: big, mealType: MealType.lunch);
      expect(log, isEmpty);
      expect(r.isCloudAi, isFalse);
    });

    testWidgets('a hosted endpoint that never answers is given up on after about 18 s', (
      tester,
    ) async {
      final never = Completer<http.Response>();
      final s = _service(_router(server: (_) => never.future));
      MealPhotoAnalysisResult? result;
      unawaited(
        s.analyzePhoto(imageBytes: Uint8List(0), mealType: MealType.lunch).then((r) => result = r),
      );
      await tester.pump(const Duration(seconds: 17));
      expect(result, isNull, reason: 'still waiting at 17 s');
      await tester.pump(const Duration(seconds: 2));
      expect(result, isNotNull, reason: 'fell back by 19 s');
      expect(result!.isCloudAi, isFalse);
    });
  });

  group('tier 1B: personal Gemini key', () {
    Future<http.Response> ok(http.Request _) async =>
        _json(geminiAnswer(jsonEncode(sampleAnalysis())));

    test('is not used when no key is saved', () async {
      final s = _service(_router(server: _unavailable));
      final r = await s.analyzePhoto(imageBytes: photo, mealType: MealType.lunch);
      expect(r.isCloudAi, isFalse);
    });

    test('is not used when the hosted endpoint already answered', () async {
      final s = _service(
        _router(server: (_) async => _json({...sampleAnalysis(), 'analyzer': 'gemini-vision'})),
        key: fakeKey,
      );
      final r = await s.analyzePhoto(imageBytes: photo, mealType: MealType.lunch);
      expect(r.isCloudAi, isTrue);
    });

    test('the key travels only in the x-goog-api-key header', () async {
      final log = <http.Request>[];
      final s = _service(_router(server: _unavailable, gemini: ok, log: log), key: fakeKey);
      final r = await s.analyzePhoto(imageBytes: photo, mealType: MealType.dinner);
      expect(r.isCloudAi, isTrue);
      expect(r.modelUsed, MealPhotoAnalyzerService.geminiModelChain.first);

      final hosted = log.firstWhere((q) => q.url.host != _geminiHost);
      expect(hosted.body, isNot(contains(fakeKey)));
      expect(hosted.headers.values.join(), isNot(contains(fakeKey)));
      expect(hosted.url.toString(), isNot(contains(fakeKey)));

      final direct = log.firstWhere((q) => q.url.host == _geminiHost);
      expect(direct.url.scheme, 'https');
      expect(direct.url.query, isEmpty);
      expect(direct.url.toString(), isNot(contains(fakeKey)));
      expect(direct.body, isNot(contains(fakeKey)));
      expect(direct.headers['x-goog-api-key'], fakeKey);
    });

    test('the request carries the image inline and asks for JSON', () async {
      final log = <http.Request>[];
      final s = _service(_router(server: _unavailable, gemini: ok, log: log), key: fakeKey);
      await s.analyzePhoto(imageBytes: photo, mealType: MealType.dinner, mimeType: 'image/png');
      final body =
          jsonDecode(log.firstWhere((q) => q.url.host == _geminiHost).body) as Map<String, dynamic>;
      final parts = ((body['contents'] as List).single as Map)['parts'] as List;
      final inline = (parts.last as Map)['inline_data'] as Map;
      expect(inline['mime_type'], 'image/png');
      expect(inline['data'], base64Encode(photo));
      expect((parts.first as Map)['text'], contains('dinner'));
      final config = body['generationConfig'] as Map;
      expect(config['responseMimeType'], 'application/json');
      expect((config['responseSchema'] as Map)['required'], contains('dishName'));
    });

    test('the model chain is the documented three, in order', () {
      expect(MealPhotoAnalyzerService.geminiModelChain, [
        'gemini-2.5-flash',
        'gemini-3.5-flash-lite',
        'gemini-2.5-flash-lite',
      ]);
    });

    test('404, 429 and 503 move on to the next model', () async {
      for (final status in [404, 429, 503, 500]) {
        final models = <String>[];
        final s = _service(
          _router(
            server: _unavailable,
            gemini: (q) async {
              models.add(q.url.pathSegments.last);
              return models.length == 1
                  ? _json({'error': {'message': 'busy'}}, status)
                  : await ok(q);
            },
          ),
          key: fakeKey,
        );
        final r = await s.analyzePhoto(imageBytes: photo, mealType: MealType.lunch);
        expect(models, hasLength(2), reason: '$status');
        expect(r.isCloudAi, isTrue, reason: '$status');
        expect(r.modelUsed, MealPhotoAnalyzerService.geminiModelChain[1]);
      }
    });

    test('400, 401 and 403 stop at once and say why', () async {
      for (final status in [400, 401, 403]) {
        var calls = 0;
        final s = _service(
          _router(
            server: _unavailable,
            gemini: (_) async {
              calls++;
              return _json({'error': {'message': 'API key not valid.'}}, status);
            },
          ),
          key: fakeKey,
        );
        final r = await s.analyzePhoto(imageBytes: photo, mealType: MealType.lunch);
        expect(calls, 1, reason: '$status');
        expect(r.isCloudAi, isFalse);
        expect(r.diagnosticMessage, contains('$status'));
        expect(r.diagnosticMessage, contains('API key not valid'));
        expect(r.notes, contains('Gemini Vision did not complete'));
      }
    });

    test('when every model fails the last reason is reported with the offline estimate', () async {
      var calls = 0;
      final s = _service(
        _router(
          server: _unavailable,
          gemini: (_) async {
            calls++;
            return http.Response('upstream unavailable', 503);
          },
        ),
        key: fakeKey,
      );
      final r = await s.analyzePhoto(imageBytes: photo, mealType: MealType.lunch);
      expect(calls, 3);
      expect(r.isCloudAi, isFalse);
      expect(r.modelUsed, 'offline-color-heuristic');
      expect(r.diagnosticMessage, contains('503'));
      expect(r.dishName, isNotEmpty);
    });

    test('empty, unreadable and blocked answers move on, then fall back', () async {
      final bodies = <Object>[
        geminiAnswer(''),
        geminiAnswer('I cannot help with that.'),
        geminiAnswer('{"dishName":"X"'),
        {'candidates': <dynamic>[]},
        {
          'candidates': [
            {'finishReason': 'SAFETY'},
          ],
        },
        {'promptFeedback': {'blockReason': 'SAFETY'}},
        <dynamic>[],
      ];
      for (final body in bodies) {
        var calls = 0;
        final s = _service(
          _router(
            server: _unavailable,
            gemini: (_) async {
              calls++;
              return _json(body);
            },
          ),
          key: fakeKey,
        );
        final r = await s.analyzePhoto(imageBytes: photo, mealType: MealType.lunch);
        expect(calls, 3, reason: '$body');
        expect(r.isCloudAi, isFalse, reason: '$body');
        expect(r.diagnosticMessage, isNotNull, reason: '$body');
        expect(r.diagnosticMessage, isNotEmpty);
      }
    });

    test('a body that is not JSON at all still falls back with a reason', () async {
      final s = _service(
        _router(server: _unavailable, gemini: (_) async => http.Response('<html>', 200)),
        key: fakeKey,
      );
      final r = await s.analyzePhoto(imageBytes: photo, mealType: MealType.lunch);
      expect(r.isCloudAi, isFalse);
      expect(r.diagnosticMessage, isNotNull);
    });

    test('a thrown network error on every model falls back with a reason', () async {
      final s = _service(
        _router(
          server: _unavailable,
          gemini: (_) async => throw http.ClientException('connection reset'),
        ),
        key: fakeKey,
      );
      final r = await s.analyzePhoto(imageBytes: photo, mealType: MealType.lunch);
      expect(r.isCloudAi, isFalse);
      expect(r.diagnosticMessage, contains('Network error'));
    });

    test('an error message that echoes a key back is redacted', () async {
      // Built from pieces so that no key-shaped literal sits in the repo.
      final echoed = '${'AI'}${'za'}${'NotARealKeyOnlyForTests000'}';
      final s = _service(
        _router(
          server: _unavailable,
          gemini: (_) async =>
              _json({'error': {'message': 'API key $echoed is not valid.'}}, 400),
        ),
        key: fakeKey,
      );
      final r = await s.analyzePhoto(imageBytes: photo, mealType: MealType.lunch);
      expect(r.diagnosticMessage, isNot(contains(echoed)));
      expect(r.notes, isNot(contains(echoed)));
      expect(r.diagnosticMessage, contains('[REDACTED]'));
    });

    test('a long error message is cut short and kept on one line', () async {
      final s = _service(
        _router(
          server: _unavailable,
          gemini: (_) async => _json({'error': {'message': 'line1\nline2 ${'e' * 2000}'}}, 400),
        ),
        key: fakeKey,
      );
      final r = await s.analyzePhoto(imageBytes: photo, mealType: MealType.lunch);
      expect(r.diagnosticMessage!.length, lessThan(140));
      expect(r.diagnosticMessage, isNot(contains('\n')));
    });

    testWidgets('a Gemini call that never answers times out on each model, then falls back', (
      tester,
    ) async {
      final s = _service(
        _router(
          server: (_) async => http.Response('', 503),
          gemini: (_) => Completer<http.Response>().future,
        ),
        key: fakeKey,
      );
      MealPhotoAnalysisResult? result;
      unawaited(
        s.analyzePhoto(imageBytes: Uint8List(0), mealType: MealType.lunch).then((r) => result = r),
      );
      await tester.pump(const Duration(seconds: 74));
      expect(result, isNull, reason: 'three 25 s timeouts are not over at 74 s');
      await tester.pump(const Duration(seconds: 3));
      expect(result, isNotNull);
      expect(result!.isCloudAi, isFalse);
      expect(result!.diagnosticMessage, 'Request timed out.');
    });
  });

  group('testGeminiApiKey', () {
    test('a malformed key is refused without a request', () async {
      final s = _service(forbiddenClient());
      for (final bad in ['', '   ', 'has space', 'has\nnewline', 'k' * 129]) {
        final r = await s.testGeminiApiKey(bad);
        expect(r.ok, isFalse, reason: bad);
        expect(r.message, contains('Invalid API key format'));
      }
    });

    test('success names the model that answered', () async {
      final log = <http.Request>[];
      final s = _service(
        _router(server: _unavailable, gemini: (_) async => _json(geminiAnswer('OK')), log: log),
      );
      final r = await s.testGeminiApiKey(' $fakeKey ');
      expect(r.ok, isTrue);
      expect(r.message, contains('gemini-2.5-flash'));
      expect(log.single.headers['x-goog-api-key'], fakeKey);
      expect(log.single.url.query, isEmpty);
      expect(log.single.body, isNot(contains(fakeKey)));
    });

    test('testing a key does not save it', () async {
      final s = _service(_router(server: _unavailable, gemini: (_) async => _json(geminiAnswer('OK'))));
      await s.testGeminiApiKey(fakeKey);
      expect(s.hasUserGeminiKey, isFalse);
    });

    test('an auth error stops at the first model', () async {
      var calls = 0;
      final s = _service(
        _router(
          server: _unavailable,
          gemini: (_) async {
            calls++;
            return http.Response('', 403);
          },
        ),
      );
      final r = await s.testGeminiApiKey(fakeKey);
      expect(r.ok, isFalse);
      expect(calls, 1);
      expect(r.message, contains('403'));
    });

    test('a rate limit tries every model and then reports it', () async {
      var calls = 0;
      final s = _service(
        _router(
          server: _unavailable,
          gemini: (_) async {
            calls++;
            return http.Response('', 429);
          },
        ),
      );
      final r = await s.testGeminiApiKey(fakeKey);
      expect(r.ok, isFalse);
      expect(calls, 3);
      expect(r.message, contains('429'));
    });

    test('a later model answering counts as success', () async {
      var calls = 0;
      final s = _service(
        _router(
          server: _unavailable,
          gemini: (_) async {
            calls++;
            return calls < 3 ? http.Response('', 404) : _json(geminiAnswer('OK'));
          },
        ),
      );
      final r = await s.testGeminiApiKey(fakeKey);
      expect(r.ok, isTrue);
      expect(r.message, contains('gemini-2.5-flash-lite'));
    });

    test('a network failure is reported plainly', () async {
      final s = _service(
        _router(
          server: _unavailable,
          gemini: (_) async => throw http.ClientException('offline'),
        ),
      );
      final r = await s.testGeminiApiKey(fakeKey);
      expect(r.ok, isFalse);
      expect(r.message, 'Network error reaching Gemini API.');
    });
  });

  group('tier 2: offline estimate', () {
    final s = _service(forbiddenClient());

    test('always names a catalog dish with its numbers, at low confidence', () async {
      final r = await s.analyzeLocally(imageBytes: photo, mealType: MealType.lunch);
      expect(r.analyzerMode, 'on-device-visual');
      expect(r.isCloudAi, isFalse);
      expect(r.confidence, 'low');
      expect(r.dishName, isNotEmpty);
      expect(r.calories, greaterThan(0));
      expect(r.alternatives, hasLength(6));
      expect(r.alternatives.first.name, r.dishName);
      expect(r.items.single.name, r.dishName);
      expect(r.visualCues, isNotEmpty);
      expect(r.notes, contains('Offline'));
    });

    test('a file name that names a dish picks it, at medium confidence', () async {
      final r = await s.analyzeLocally(
        imageBytes: photo,
        mealType: MealType.lunch,
        filenameHint: 'my_laksa.JPG',
      );
      expect(r.dishName.toLowerCase(), contains('laksa'));
      expect(r.confidence, 'medium');
    });

    test('a file name with no dish in it stays at low confidence', () async {
      final grey = tinyPng(r: 128, g: 128, b: 128);
      for (final hint in ['IMG_20260310_123456.jpg', 'x.png', '....', '', '🍜.jpg']) {
        final r = await s.analyzeLocally(
          imageBytes: grey,
          mealType: MealType.lunch,
          filenameHint: hint,
        );
        expect(r.confidence, 'low', reason: hint);
      }
    });

    // BUG: "matched by file name" is decided from the top score reaching 10,
    // not from the file name actually matching. A strongly coloured photo
    // (here plain red, which earns the chili/curry colour bonus) with an
    // ordinary camera file name reaches that score from colour alone and is
    // reported at medium confidence.
    test('colour alone never raises an offline estimate above low confidence', () async {
      final r = await s.analyzeLocally(
        imageBytes: tinyPng(r: 200, g: 60, b: 40),
        mealType: MealType.lunch,
        filenameHint: 'IMG_20260310_123456.jpg',
      );
      expect(r.confidence, 'low');
    });

    test('bytes that are not an image still give an estimate', () async {
      for (final bytes in [
        Uint8List(0),
        Uint8List.fromList([1, 2, 3]),
        Uint8List.fromList(utf8.encode('<svg onload="x"/>')),
        Uint8List.fromList([0xFF, 0xD8, 0xFF, 0x00]), // JPEG header, nothing else
      ]) {
        final r = await s.analyzeLocally(imageBytes: bytes, mealType: MealType.dinner);
        expect(r.dishName, isNotEmpty);
        expect(r.alternatives, isNotEmpty);
      }
    });

    test('every meal type gives an estimate', () async {
      for (final mt in MealType.values) {
        final r = await s.analyzeLocally(imageBytes: photo, mealType: mt);
        expect(r.dishName, isNotEmpty, reason: mt.id);
      }
    });

    test('a hostile file name cannot break the estimate', () async {
      for (final hint in ['../../etc/passwd', '(((', '[a-z', 'a' * 5000, '\x00\x01.jpg']) {
        final r = await s.analyzeLocally(
          imageBytes: photo,
          mealType: MealType.lunch,
          filenameHint: hint,
        );
        expect(r.dishName, isNotEmpty, reason: hint);
      }
    });
  });

  group('VisualPlateSignature', () {
    Uint8List pixels(int n, List<int> rgba) =>
        Uint8List.fromList([for (var i = 0; i < n; i++) ...rgba]);

    test('no pixels, or fewer than one whole pixel, gives a neutral signature', () {
      for (final bytes in [Uint8List(0), Uint8List(3)]) {
        final sig = VisualPlateSignature.fromRgbaBytes(bytes);
        expect(sig.greenRatio, 0);
        expect(sig.avgBrightness, 0.5);
        expect(sig.describeCues(), ['Balanced mixed plate']);
      }
    });

    test('fully transparent pixels are ignored', () {
      final sig = VisualPlateSignature.fromRgbaBytes(pixels(16, [30, 200, 40, 0]));
      expect(sig.greenRatio, 0);
      expect(sig.avgBrightness, 0.5);
    });

    test('a trailing partial pixel is ignored', () {
      final bytes = Uint8List.fromList([...pixels(2, [30, 200, 40, 255]), 9, 9]);
      final sig = VisualPlateSignature.fromRgbaBytes(bytes);
      expect(sig.greenRatio, 1);
    });

    test('ratios always sum to at most one and brightness stays within 0..1', () {
      for (final colour in [
        [0, 0, 0, 255],
        [255, 255, 255, 255],
        [255, 0, 0, 255],
        [0, 255, 0, 255],
        [0, 0, 255, 255],
        [200, 140, 60, 255],
        [128, 128, 128, 255],
      ]) {
        final sig = VisualPlateSignature.fromRgbaBytes(pixels(64, colour));
        final sum =
            sig.greenRatio +
            sig.warmAmberRatio +
            sig.redSpiceRatio +
            sig.brightStarchRatio +
            sig.darkRoastRatio;
        expect(sum, inInclusiveRange(0, 1.000001), reason: '$colour');
        expect(sig.avgBrightness, inInclusiveRange(0, 1), reason: '$colour');
        expect(sig.describeCues(), isNotEmpty);
      }
    });

    test('a plain grey plate has no cue but the balanced one', () {
      final sig = VisualPlateSignature.fromRgbaBytes(pixels(64, [128, 128, 128, 255]));
      expect(sig.describeCues(), ['Balanced mixed plate']);
    });
  });
}
