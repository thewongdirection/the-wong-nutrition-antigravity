// ImageThumbnailCompressor: size caps, dimensions, metadata stripping and
// behaviour on bad input (docs/ARCHITECTURE.md section 7, SECURITY section 5).
// Every image is generated in code.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/image_thumbnail_compressor.dart';

import 'support.dart';

bool _isJpeg(Uint8List b) => b.length > 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF;

/// A JPEG that carries camera metadata: a GPS position, a camera make and an
/// orientation flag. The coordinates are made up.
Uint8List _jpegWithMetadata({int width = 80, int height = 40, int? orientation}) {
  final image = noisyImage(width, height);
  image.exif.imageIfd['Make'] = 'SampleCam';
  image.exif.imageIfd['Model'] = 'Regression 1';
  if (orientation != null) image.exif.imageIfd.orientation = orientation;
  image.exif.gpsIfd['GPSLatitudeRef'] = 'N';
  image.exif.gpsIfd['GPSLatitude'] = img.IfdValueRational(1, 1);
  image.exif.gpsIfd['GPSLongitudeRef'] = 'E';
  image.exif.gpsIfd['GPSLongitude'] = img.IfdValueRational(103, 1);
  return Uint8List.fromList(img.encodeJpg(image, quality: 90));
}

void main() {
  group('limits', () {
    test('the documented byte ceilings', () {
      expect(ImageThumbnailCompressor.defaultMaxRawBytes, 74000);
      expect(ImageThumbnailCompressor.analysisMaxRawBytes, 550000);
    });

    test('a thumbnail at the ceiling fits the 110,000 character photo cap', () {
      final worstCase = Uint8List(ImageThumbnailCompressor.defaultMaxRawBytes);
      final url = 'data:image/jpeg;base64,${base64Encode(worstCase)}';
      expect(url.length, lessThanOrEqualTo(110000));
    });
  });

  group('thumbnail', () {
    test('a noisy 1600x1200 photo becomes a JPEG within 74,000 bytes and 520 px', () async {
      final png = Uint8List.fromList(img.encodePng(noisyImage(1600, 1200)));
      final out = await ImageThumbnailCompressor.compressToJpeg(png);
      expect(_isJpeg(out), isTrue);
      expect(out.length, lessThanOrEqualTo(74000));
      final decoded = img.decodeJpg(out)!;
      expect(decoded.width, lessThanOrEqualTo(520));
      expect(decoded.height, lessThanOrEqualTo(520));
      // Aspect ratio 4:3 is kept.
      expect(decoded.width / decoded.height, closeTo(4 / 3, 0.02));
      final url = 'data:image/jpeg;base64,${base64Encode(out)}';
      expect(InputSanitizer.sanitizePhotoDataUrl(url), url);
    });

    test('a portrait photo is limited by its height', () async {
      final png = Uint8List.fromList(img.encodePng(noisyImage(600, 1200)));
      final decoded = img.decodeJpg(await ImageThumbnailCompressor.compressToJpeg(png))!;
      expect(decoded.height, lessThanOrEqualTo(520));
      expect(decoded.width, lessThan(decoded.height));
    });

    test('a small image is not enlarged', () async {
      final out = await ImageThumbnailCompressor.compressToJpeg(tinyPng(width: 12, height: 8));
      final decoded = img.decodeJpg(out)!;
      expect(decoded.width, 12);
      expect(decoded.height, 8);
    });

    test('a 1x1 image works', () async {
      final out = await ImageThumbnailCompressor.compressToJpeg(tinyPng(width: 1, height: 1));
      expect(_isJpeg(out), isTrue);
      expect(img.decodeJpg(out)!.width, 1);
    });

    test('a very wide panorama works and stays inside the caps', () async {
      final png = Uint8List.fromList(img.encodePng(noisyImage(4000, 40)));
      final out = await ImageThumbnailCompressor.compressToJpeg(png);
      expect(_isJpeg(out), isTrue);
      expect(out.length, lessThanOrEqualTo(74000));
      final decoded = img.decodeJpg(out)!;
      expect(decoded.width, lessThanOrEqualTo(520));
      expect(decoded.height, greaterThanOrEqualTo(1));
    });

    test('a PNG with transparency becomes a JPEG', () async {
      final image = img.Image(width: 20, height: 20, numChannels: 4);
      img.fill(image, color: img.ColorRgba8(10, 200, 30, 0));
      final out = await ImageThumbnailCompressor.compressToJpeg(
        Uint8List.fromList(img.encodePng(image)),
      );
      expect(_isJpeg(out), isTrue);
    });

    test('a smaller byte budget is honoured when it can be', () async {
      final png = Uint8List.fromList(img.encodePng(noisyImage(1600, 1200)));
      final out = await ImageThumbnailCompressor.compressToJpeg(png, maxRawBytes: 20000);
      expect(out.length, lessThanOrEqualTo(20000));
    });

    test('with an impossible budget the smallest step is returned, not the original', () async {
      final png = Uint8List.fromList(img.encodePng(noisyImage(1600, 1200)));
      final out = await ImageThumbnailCompressor.compressToJpeg(png, maxRawBytes: 10);
      expect(_isJpeg(out), isTrue);
      expect(out.length, lessThan(png.length));
      final decoded = img.decodeJpg(out)!;
      expect(decoded.width, lessThanOrEqualTo(140));
    });

    test('compressing the same photo twice gives the same bytes', () async {
      final png = Uint8List.fromList(img.encodePng(noisyImage(300, 200)));
      final a = await ImageThumbnailCompressor.compressToJpeg(png);
      final b = await ImageThumbnailCompressor.compressToJpeg(png);
      expect(a, b);
    });
  });

  group('analysis image', () {
    test('a noisy 2400x1800 photo becomes a JPEG within 550,000 bytes and 1024 px', () async {
      final jpg = Uint8List.fromList(img.encodeJpg(noisyImage(2400, 1800), quality: 95));
      final out = await ImageThumbnailCompressor.compressForAnalysis(jpg);
      expect(_isJpeg(out), isTrue);
      expect(out.length, lessThanOrEqualTo(550000));
      final decoded = img.decodeJpg(out)!;
      expect(decoded.width, lessThanOrEqualTo(1024));
      expect(decoded.height, lessThanOrEqualTo(1024));
      // The analysis image keeps far more detail than the thumbnail.
      expect(decoded.width, greaterThanOrEqualTo(640));
    });

    test('an image already under 1024 px keeps its size', () async {
      // A plain image, so the byte budget is not what decides the size.
      final out = await ImageThumbnailCompressor.compressForAnalysis(
        tinyPng(width: 800, height: 600),
      );
      final decoded = img.decodeJpg(out)!;
      expect(decoded.width, 800);
      expect(decoded.height, 600);
    });
  });

  group('camera metadata', () {
    test('the test image really does carry a GPS position', () {
      final decoded = img.decodeJpg(_jpegWithMetadata())!;
      expect(decoded.exif.gpsIfd.isEmpty, isFalse);
    });

    // BUG (privacy): the docs promise thumbnails and analysis images are
    // "EXIF/GPS-stripped". The compressor re-encodes the decoded image, but
    // the decoded image still carries its EXIF block and the JPEG encoder
    // writes it back out, so the GPS position and camera make survive into
    // the bytes that are synced to the cloud and sent to the vision model.
    test('a thumbnail carries no GPS position or camera make', () async {
      final out = await ImageThumbnailCompressor.compressToJpeg(_jpegWithMetadata());
      final decoded = img.decodeJpg(out)!;
      expect(decoded.exif.gpsIfd.isEmpty, isTrue, reason: 'GPS block still present');
      expect(decoded.exif.imageIfd.containsKey(0x010F), isFalse, reason: 'camera make present');
      expect(latin1.decode(out, allowInvalid: true), isNot(contains('SampleCam')));
    });

    // BUG (privacy): same cause as above, for the image sent for analysis.
    test('an analysis image carries no GPS position or camera make', () async {
      final out = await ImageThumbnailCompressor.compressForAnalysis(
        _jpegWithMetadata(width: 1600, height: 1200),
      );
      final decoded = img.decodeJpg(out)!;
      expect(decoded.exif.gpsIfd.isEmpty, isTrue, reason: 'GPS block still present');
      expect(latin1.decode(out, allowInvalid: true), isNot(contains('SampleCam')));
    });

    test('a sideways photo is turned upright', () async {
      // Orientation 6: the stored 80x40 pixels are to be shown as 40x80.
      final out = await ImageThumbnailCompressor.compressToJpeg(
        _jpegWithMetadata(width: 80, height: 40, orientation: 6),
      );
      final decoded = img.decodeJpg(out)!;
      expect(decoded.width, 40);
      expect(decoded.height, 80);
    });

    test('an upright photo keeps its shape', () async {
      final out = await ImageThumbnailCompressor.compressToJpeg(
        _jpegWithMetadata(width: 80, height: 40, orientation: 1),
      );
      final decoded = img.decodeJpg(out)!;
      expect(decoded.width, 80);
      expect(decoded.height, 40);
    });

    test('a turned photo is not turned a second time when it is opened again', () async {
      final out = await ImageThumbnailCompressor.compressToJpeg(
        _jpegWithMetadata(width: 80, height: 40, orientation: 6),
      );
      final again = await ImageThumbnailCompressor.compressToJpeg(out);
      final decoded = img.decodeJpg(again)!;
      expect(decoded.width, 40);
      expect(decoded.height, 80);
    });
  });

  group('bad input', () {
    test('empty input comes back empty', () async {
      expect(await ImageThumbnailCompressor.compressToJpeg(Uint8List(0)), isEmpty);
      expect(await ImageThumbnailCompressor.compressForAnalysis(Uint8List(0)), isEmpty);
    });

    test('bytes that are not an image never throw', () async {
      for (final bytes in [
        Uint8List.fromList([1, 2, 3, 4, 5]),
        Uint8List.fromList(utf8.encode('<svg xmlns="http://www.w3.org/2000/svg"/>')),
        Uint8List.fromList(utf8.encode('GIF89a')),
        Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 0]), // cut-off JPEG
        Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]), // PNG header only
      ]) {
        final thumb = await ImageThumbnailCompressor.compressToJpeg(bytes);
        final analysis = await ImageThumbnailCompressor.compressForAnalysis(bytes);
        expect(thumb, isNotNull);
        expect(analysis, isNotNull);
      }
    });

    test('a file cut off half way never throws', () async {
      final whole = Uint8List.fromList(img.encodeJpg(noisyImage(400, 300)));
      final half = Uint8List.sublistView(whole, 0, whole.length ~/ 2);
      await ImageThumbnailCompressor.compressToJpeg(Uint8List.fromList(half));
    });

    test('input over the size cap is returned untouched without being decoded', () async {
      final tooBigForThumb = Uint8List(20 * 1024 * 1024 + 1);
      final watch = Stopwatch()..start();
      final out = await ImageThumbnailCompressor.compressToJpeg(tooBigForThumb);
      watch.stop();
      expect(identical(out, tooBigForThumb), isTrue);
      expect(watch.elapsedMilliseconds, lessThan(2000));

      final tooBigForAnalysis = Uint8List(25 * 1024 * 1024 + 1);
      final out2 = await ImageThumbnailCompressor.compressForAnalysis(tooBigForAnalysis);
      expect(identical(out2, tooBigForAnalysis), isTrue);
    });

    // BUG (privacy): when the bytes cannot be decoded (for example a photo
    // format the decoder does not know) the compressor hands back the
    // original file. The photo sheet then labels those bytes image/jpeg and
    // syncs them if they are small enough, with all metadata intact. The
    // promise "always re-encoding to JPEG" does not hold on this path.
    test('undecodable input is never passed through as if it were a safe thumbnail', () async {
      final unknown = Uint8List.fromList(utf8.encode('ftypheic sample bytes, not a real photo'));
      final out = await ImageThumbnailCompressor.compressToJpeg(unknown);
      expect(out.isEmpty || _isJpeg(out), isTrue, reason: 'the original bytes came back');
    });
  });
}
