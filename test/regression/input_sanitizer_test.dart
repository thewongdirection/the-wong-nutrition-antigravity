// InputSanitizer: the rules in docs/SECURITY.md section 3 and section 5.
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';

void main() {
  group('cleanText', () {
    test('null, empty and whitespace-only give the fallback', () {
      expect(InputSanitizer.cleanText(null), '');
      expect(InputSanitizer.cleanText(null, fallback: 'x'), 'x');
      expect(InputSanitizer.cleanText('', fallback: 'x'), 'x');
      expect(InputSanitizer.cleanText('   \t\n  ', fallback: 'x'), 'x');
    });

    test('text made only of control characters gives the fallback', () {
      expect(
        InputSanitizer.cleanText('\x00\x01\x02\x7F', fallback: 'Meal'),
        'Meal',
      );
    });

    test('strips every documented control character', () {
      // [\x00-\x08\x0B\x0C\x0E-\x1F\x7F]
      final codes = [
        for (var c = 0x00; c <= 0x08; c++) c,
        0x0B,
        0x0C,
        for (var c = 0x0E; c <= 0x1F; c++) c,
        0x7F,
      ];
      for (final code in codes) {
        final out = InputSanitizer.cleanText('a${String.fromCharCode(code)}b');
        expect(out, 'ab', reason: 'U+${code.toRadixString(16)} must go');
      }
    });

    test('keeps tab, newline and carriage return inside text', () {
      expect(InputSanitizer.cleanText('a\tb'), 'a\tb');
      expect(InputSanitizer.cleanText('a\nb'), 'a\nb');
      expect(InputSanitizer.cleanText('a\rb'), 'a\rb');
    });

    test('trims surrounding whitespace', () {
      expect(InputSanitizer.cleanText('  nasi lemak \n'), 'nasi lemak');
    });

    test('length limit: at, one under and one over', () {
      expect(InputSanitizer.cleanText('a' * 159, maxLength: 160).length, 159);
      expect(InputSanitizer.cleanText('a' * 160, maxLength: 160).length, 160);
      expect(InputSanitizer.cleanText('a' * 161, maxLength: 160).length, 160);
      expect(InputSanitizer.cleanText('a' * 100000).length, 160);
    });

    test('the limit applies after trimming and stripping', () {
      final raw = '  ${'\x00' * 50}${'b' * 10}  ';
      expect(InputSanitizer.cleanText(raw, maxLength: 10), 'b' * 10);
    });

    test('keeps unicode: CJK, accents, Arabic, Hebrew, emoji', () {
      const samples = [
        '海南鸡饭',
        'Crème brûlée',
        'كبسة دجاج',
        'שקשוקה',
        'Roti 🫓 prata',
        'Phở bò',
        'ข้าวมันไก่',
      ];
      for (final s in samples) {
        expect(InputSanitizer.cleanText(s), s);
      }
    });

    test('keeps right-to-left marks and mixed-direction text unchanged', () {
      const mixed = 'Hummus \u200Fحمص\u200E (200g)';
      expect(InputSanitizer.cleanText(mixed), mixed);
    });

    test('does not treat HTML or script text specially: it is plain text', () {
      const raw = '<script>alert(1)</script>';
      expect(InputSanitizer.cleanText(raw), raw);
    });

    test('a maxLength of zero gives an empty string, not an error', () {
      expect(InputSanitizer.cleanText('abc', maxLength: 0), '');
    });

    // BUG: cleanText cuts with String.substring, which counts UTF-16 code
    // units. When the limit falls in the middle of an emoji (a surrogate
    // pair) the result ends with half a character, which is not valid text:
    // it shows as a replacement box and cannot be encoded as UTF-8 for sync.
    test('truncation never leaves half of an emoji at the end', () {
      final raw = '${'a' * 159}😀 extra';
      final out = InputSanitizer.cleanText(raw, maxLength: 160);
      final last = out.codeUnitAt(out.length - 1);
      final isLoneHighSurrogate = last >= 0xD800 && last <= 0xDBFF;
      expect(
        isLoneHighSurrogate,
        isFalse,
        reason: 'the cut text ends with an unpaired surrogate',
      );
    });
  });

  group('sanitizeBarcode', () {
    test('accepts the common barcode lengths', () {
      for (final code in [
        '12345670', // EAN-8
        '012345678905', // UPC-A
        '8888021200018', // EAN-13
        '10012345678902', // ITF-14
      ]) {
        expect(InputSanitizer.sanitizeBarcode(code), code);
      }
    });

    test('length bounds: 3 rejected, 4 and 64 accepted, 65 rejected', () {
      expect(InputSanitizer.sanitizeBarcode('123'), '');
      expect(InputSanitizer.sanitizeBarcode('1234'), '1234');
      expect(InputSanitizer.sanitizeBarcode('9' * 64), '9' * 64);
      expect(InputSanitizer.sanitizeBarcode('9' * 65), '');
    });

    test('letters and hyphens are allowed by the documented pattern', () {
      expect(InputSanitizer.sanitizeBarcode('ABC-123'), 'ABC-123');
      expect(InputSanitizer.sanitizeBarcode('abcd'), 'abcd');
    });

    test('removes inner and outer whitespace before validating', () {
      expect(InputSanitizer.sanitizeBarcode(' 8888 0212 00018 '), '8888021200018');
      expect(InputSanitizer.sanitizeBarcode('8888\t0212\n00018'), '8888021200018');
    });

    test('null, empty and whitespace-only give empty', () {
      expect(InputSanitizer.sanitizeBarcode(null), '');
      expect(InputSanitizer.sanitizeBarcode(''), '');
      expect(InputSanitizer.sanitizeBarcode('    '), '');
    });

    test('rejects anything outside letters, digits and hyphen', () {
      const bad = [
        '1234.5678',
        '1234/5678',
        r'1234\5678',
        '1234?x=1',
        '1234#frag',
        '1234%2e%2e',
        '1234_5678',
        '１２３４５６７８', // full-width digits
        '١٢٣٤٥٦٧٨', // Arabic-Indic digits
        '12345678😀',
        '1234;5678',
        "1234'--",
        '1234\x005678',
        '+12345678',
      ];
      for (final b in bad) {
        expect(InputSanitizer.sanitizeBarcode(b), '', reason: b);
      }
    });
  });

  group('sanitizeDateKey', () {
    final fallback = DateTime(2026, 3, 10);

    test('accepts real calendar dates', () {
      for (final k in ['2026-01-01', '2026-12-31', '2024-02-29', '2000-02-29']) {
        expect(InputSanitizer.sanitizeDateKey(k, fallbackDate: fallback), k);
      }
    });

    test('rejects impossible dates and falls back', () {
      const bad = [
        '2026-02-29', // not a leap year
        '2100-02-29', // century, not a leap year
        '2026-02-30',
        '2026-04-31',
        '2026-00-10',
        '2026-13-01',
        '2026-01-00',
        '2026-01-32',
        '0000-00-00',
      ];
      for (final k in bad) {
        expect(
          InputSanitizer.sanitizeDateKey(k, fallbackDate: fallback),
          '2026-03-10',
          reason: k,
        );
      }
    });

    test('rejects wrong shapes and falls back', () {
      const bad = [
        '',
        '2026-3-10',
        '26-03-10',
        '2026/03/10',
        '10-03-2026',
        '2026-03-10T00:00:00',
        '2026-03-10 ',
        '２０２６-03-10',
        '../2026-03-10',
        '2026-03-1o',
      ];
      for (final k in bad) {
        final out = InputSanitizer.sanitizeDateKey(k, fallbackDate: fallback);
        // A key with only surrounding spaces is trimmed and accepted.
        if (k.trim() == '2026-03-10') {
          expect(out, '2026-03-10');
        } else {
          expect(out, '2026-03-10', reason: k);
        }
      }
      expect(InputSanitizer.sanitizeDateKey(null, fallbackDate: fallback), '2026-03-10');
    });

    test('with no fallback given it uses today, in the phone\'s own zone', () {
      final now = DateTime.now();
      final out = InputSanitizer.sanitizeDateKey('nonsense');
      // Allow for the clock ticking past midnight between the two reads.
      final after = DateTime.now();
      expect(
        [InputSanitizer.formatDateKey(now), InputSanitizer.formatDateKey(after)],
        contains(out),
      );
    });

    test('the output always matches the Firestore date pattern', () {
      final pattern = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$');
      for (final raw in ['x', '', '2026-02-31', '2026-03-10']) {
        expect(
          pattern.hasMatch(InputSanitizer.sanitizeDateKey(raw, fallbackDate: fallback)),
          isTrue,
        );
      }
    });
  });

  group('formatDateKey', () {
    test('pads month, day and small years', () {
      expect(InputSanitizer.formatDateKey(DateTime(2026, 1, 5)), '2026-01-05');
      expect(InputSanitizer.formatDateKey(DateTime(987, 6, 5)), '0987-06-05');
    });

    test('uses the calendar date the DateTime itself carries', () {
      // A UTC instant late on 31 Dec keeps its own date when formatted.
      expect(
        InputSanitizer.formatDateKey(DateTime.utc(2026, 12, 31, 23, 59, 59)),
        '2026-12-31',
      );
      expect(
        InputSanitizer.formatDateKey(DateTime(2027, 1, 1, 0, 0, 0)),
        '2027-01-01',
      );
    });

    test('date arithmetic by calendar fields rolls over correctly', () {
      String plus(DateTime d, int days) =>
          InputSanitizer.formatDateKey(DateTime(d.year, d.month, d.day + days));
      expect(plus(DateTime(2026, 12, 31), 1), '2027-01-01');
      expect(plus(DateTime(2027, 1, 1), -1), '2026-12-31');
      expect(plus(DateTime(2024, 2, 28), 1), '2024-02-29');
      expect(plus(DateTime(2024, 2, 29), 1), '2024-03-01');
      expect(plus(DateTime(2026, 2, 28), 1), '2026-03-01');
      expect(plus(DateTime(2026, 4, 30), 1), '2026-05-01');
    });
  });

  group('sanitizeIsoTime', () {
    final iso = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}.*$');

    test('keeps a valid timestamp, with or without zone', () {
      expect(InputSanitizer.sanitizeIsoTime('2026-03-10T12:00:00'), '2026-03-10T12:00:00');
      expect(
        InputSanitizer.sanitizeIsoTime('2026-03-10T12:00:00.123Z'),
        '2026-03-10T12:00:00.123Z',
      );
      expect(
        InputSanitizer.sanitizeIsoTime('2026-03-10T12:00:00+08:00'),
        '2026-03-10T12:00:00+08:00',
      );
    });

    test('replaces anything else with a valid current timestamp', () {
      for (final raw in [null, '', 'yesterday', '2026-03-10', '2026-03-10 12:00:00', '12:00:00']) {
        final out = InputSanitizer.sanitizeIsoTime(raw);
        expect(iso.hasMatch(out), isTrue, reason: '$raw -> $out');
        expect(out.length, inInclusiveRange(19, 64));
      }
    });

    test('never returns more than 64 characters', () {
      final out = InputSanitizer.sanitizeIsoTime('2026-03-10T12:00:00${'9' * 200}');
      expect(out.length, lessThanOrEqualTo(64));
      expect(iso.hasMatch(out), isTrue);
    });
  });

  group('sanitizePhotoDataUrl', () {
    const body = 'iVBORw0KGgo=';

    test('accepts the four allowed image types', () {
      for (final type in ['jpeg', 'jpg', 'png', 'webp']) {
        final url = 'data:image/$type;base64,$body';
        expect(InputSanitizer.sanitizePhotoDataUrl(url), url);
      }
    });

    test('rejects other types and schemes', () {
      const bad = [
        'data:image/gif;base64,$body',
        'data:image/svg+xml;base64,$body',
        'data:image/bmp;base64,$body',
        'data:image/PNG;base64,$body',
        'DATA:image/png;base64,$body',
        'data:text/html;base64,$body',
        'data:application/pdf;base64,$body',
        'https://example.invalid/a.png',
        'file:///etc/passwd',
        'javascript:alert(1)',
        'blob:abc',
        ' data:image/png;base64,$body',
        'data:image/png;base64,$body ',
        'data:image/png;base64,$body\n',
        'data:image/png;charset=utf-8;base64,$body',
        'data:image/png,$body',
        'data:image/png;base64,',
        'data:image/png;base64,abc def',
        'data:image/png;base64,abc-_', // URL-safe alphabet is not allowed
        'data:image/png;base64,abc"onerror="x',
      ];
      for (final b in bad) {
        expect(InputSanitizer.sanitizePhotoDataUrl(b), '', reason: b);
      }
    });

    test('size cap: 110,000 characters accepted, one more rejected', () {
      const head = 'data:image/jpeg;base64,';
      final atCap = head + 'A' * (110000 - head.length);
      expect(atCap.length, 110000);
      expect(InputSanitizer.sanitizePhotoDataUrl(atCap), atCap);
      expect(InputSanitizer.sanitizePhotoDataUrl('${atCap}A'), '');
    });

    test('null and empty give empty', () {
      expect(InputSanitizer.sanitizePhotoDataUrl(null), '');
      expect(InputSanitizer.sanitizePhotoDataUrl(''), '');
    });
  });

  group('clampDouble and clampInt', () {
    test('values inside, at and beyond each bound', () {
      expect(InputSanitizer.clampDouble(5, 0, 10), 5);
      expect(InputSanitizer.clampDouble(0, 0, 10), 0);
      expect(InputSanitizer.clampDouble(10, 0, 10), 10);
      expect(InputSanitizer.clampDouble(-0.0001, 0, 10), 0);
      expect(InputSanitizer.clampDouble(10.0001, 0, 10), 10);
      expect(InputSanitizer.clampDouble(1e308, 0, 10), 10);
      expect(InputSanitizer.clampDouble(-1e308, 0, 10), 0);
    });

    test('null, NaN and both infinities give the fallback', () {
      for (final v in <num?>[null, double.nan, double.infinity, double.negativeInfinity]) {
        expect(InputSanitizer.clampDouble(v, 0, 10, fallback: 3), 3);
        expect(InputSanitizer.clampInt(v, 0, 10, fallback: 3), 3);
      }
    });

    test('the default fallback is zero', () {
      expect(InputSanitizer.clampDouble(double.nan, 5, 10), 0);
      expect(InputSanitizer.clampInt(null, 5, 10), 0);
    });

    test('clampInt rounds to the nearest whole number', () {
      expect(InputSanitizer.clampInt(2.4, 0, 10), 2);
      expect(InputSanitizer.clampInt(2.5, 0, 10), 3);
      expect(InputSanitizer.clampInt(-2.5, -10, 10), -3);
      expect(InputSanitizer.clampInt(9.6, 0, 10), 10);
    });

    test('clampInt copes with numbers far beyond the integer range', () {
      expect(InputSanitizer.clampInt(1e300, 0, 100), 100);
      expect(InputSanitizer.clampInt(-1e300, 0, 100), 0);
    });

    test('negative zero behaves as zero', () {
      expect(InputSanitizer.clampDouble(-0.0, 0, 10), 0);
    });
  });

  group('safeString, safeNum and safeBool', () {
    test('safeString only passes real strings', () {
      expect(InputSanitizer.safeString('a'), 'a');
      expect(InputSanitizer.safeString(1), isNull);
      expect(InputSanitizer.safeString(null), isNull);
      expect(InputSanitizer.safeString(['a']), isNull);
      expect(InputSanitizer.safeString({'a': 1}), isNull);
    });

    test('safeNum passes numbers and numeric strings only', () {
      expect(InputSanitizer.safeNum(3), 3);
      expect(InputSanitizer.safeNum(3.5), 3.5);
      expect(InputSanitizer.safeNum('42'), 42);
      expect(InputSanitizer.safeNum('4.2'), 4.2);
      expect(InputSanitizer.safeNum('1e3'), 1000);
      expect(InputSanitizer.safeNum('-7'), -7);
      for (final v in <Object?>[null, '', 'abc', '12abc', '1,234', true, [], {}]) {
        expect(InputSanitizer.safeNum(v), isNull, reason: '$v');
      }
    });

    test('a numeric string that is not finite is caught by the clamp', () {
      for (final s in ['NaN', 'Infinity', '-Infinity', '1e999']) {
        expect(
          InputSanitizer.clampDouble(InputSanitizer.safeNum(s), 0, 100, fallback: 7),
          anyOf(7, 100),
          reason: s,
        );
        expect(
          InputSanitizer.clampDouble(InputSanitizer.safeNum(s), 0, 100, fallback: 7).isFinite,
          isTrue,
        );
      }
    });

    test('safeBool passes real booleans only', () {
      expect(InputSanitizer.safeBool(true), isTrue);
      expect(InputSanitizer.safeBool(false, fallback: true), isFalse);
      expect(InputSanitizer.safeBool('true'), isFalse);
      expect(InputSanitizer.safeBool(1), isFalse);
      expect(InputSanitizer.safeBool(null, fallback: true), isTrue);
    });
  });

  group('enum ids', () {
    test('MealType ids match the Firestore allowlist and unknowns fall back', () {
      expect(MealType.values.map((m) => m.id), ['breakfast', 'lunch', 'dinner', 'snack']);
      expect(MealType.fromId('dinner'), MealType.dinner);
      for (final raw in [null, '', 'Dinner', 'brunch', 'snacks']) {
        expect(MealType.fromId(raw), MealType.lunch, reason: '$raw');
      }
    });

    test('FoodSource ids match the Firestore allowlist and unknowns fall back', () {
      expect(
        FoodSource.values.map((s) => s.id).toSet(),
        {'sg_food_id', 'open_food_facts', 'custom', 'photo', 'barcode'},
      );
      expect(FoodSource.fromId('photo'), FoodSource.photo);
      for (final raw in [null, '', 'PHOTO', 'usda']) {
        expect(FoodSource.fromId(raw), FoodSource.custom, reason: '$raw');
      }
    });

    test('FitnessGoalMode ids, deltas and protein factors match the docs', () {
      expect(FitnessGoalMode.cut.id, 'cut');
      expect(FitnessGoalMode.maintain.id, 'maintain');
      expect(FitnessGoalMode.recomp.id, 'recomp');
      expect(FitnessGoalMode.leanBulk.id, 'lean_bulk');
      expect(FitnessGoalMode.cut.calorieDelta, -350);
      expect(FitnessGoalMode.maintain.calorieDelta, 0);
      expect(FitnessGoalMode.recomp.calorieDelta, -150);
      expect(FitnessGoalMode.leanBulk.calorieDelta, 250);
      expect(FitnessGoalMode.cut.proteinPerKg, 2.2);
      expect(FitnessGoalMode.maintain.proteinPerKg, 1.8);
      expect(FitnessGoalMode.recomp.proteinPerKg, 2.3);
      expect(FitnessGoalMode.leanBulk.proteinPerKg, 2.0);
      for (final raw in [null, '', 'bulk', 'leanBulk']) {
        expect(FitnessGoalMode.fromId(raw), FitnessGoalMode.maintain, reason: '$raw');
      }
    });
  });
}
