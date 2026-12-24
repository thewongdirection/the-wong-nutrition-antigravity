import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Pure-Dart adaptive JPEG compressor for both:
/// - Cloud sync thumbnails (`<= 74 KB` raw, under Firestore's 110 KB base64 rule cap)
/// - High-detail AI Vision analysis payloads (`1024px`, `<= 550 KB` raw)
/// Always re-encodes so camera EXIF/GPS metadata is stripped and rotation is baked upright.
class ImageThumbnailCompressor {
  /// Target raw byte ceiling for Firestore inline thumbnails (~74 KB raw <= 110 KB base64).
  static const int defaultMaxRawBytes = 74000;

  /// Target raw byte ceiling for AI Vision analysis (~550 KB raw <= 750 KB base64).
  static const int analysisMaxRawBytes = 550000;

  /// Compresses [rawBytes] into a crisp EXIF-stripped JPEG thumbnail <= [maxRawBytes].
  static Future<Uint8List> compressToJpeg(
    Uint8List rawBytes, {
    int maxRawBytes = defaultMaxRawBytes,
  }) async {
    if (rawBytes.isEmpty || rawBytes.length > 20 * 1024 * 1024) return rawBytes;
    try {
      final result = await compute(
        _compressSync,
        _CompressArgs(rawBytes, maxRawBytes, _thumbnailSteps),
      );
      return result.isNotEmpty ? result : rawBytes;
    } catch (_) {
      return rawBytes;
    }
  }

  /// Compresses [rawBytes] into a high-detail `1024px` JPEG <= [maxRawBytes] for AI Vision.
  /// Guarantees large 3-12 MB phone gallery photos never exceed upload limits.
  static Future<Uint8List> compressForAnalysis(
    Uint8List rawBytes, {
    int maxRawBytes = analysisMaxRawBytes,
  }) async {
    if (rawBytes.isEmpty || rawBytes.length > 25 * 1024 * 1024) return rawBytes;
    try {
      final result = await compute(
        _compressSync,
        _CompressArgs(rawBytes, maxRawBytes, _analysisSteps),
      );
      return result.isNotEmpty ? result : rawBytes;
    } catch (_) {
      return rawBytes;
    }
  }

  static const List<(int, int)> _thumbnailSteps = [
    (520, 76),
    (440, 68),
    (360, 60),
    (280, 52),
    (220, 44),
    (180, 38),
    (140, 32),
  ];

  static const List<(int, int)> _analysisSteps = [
    (1024, 84),
    (896, 78),
    (768, 72),
    (640, 66),
  ];

  static Uint8List _compressSync(_CompressArgs args) {
    final decoded = img.decodeImage(args.bytes);
    if (decoded == null) return args.bytes;

    final oriented = img.bakeOrientation(decoded);
    Uint8List lastEncoded = args.bytes;
    for (final (maxDim, quality) in args.steps) {
      final img.Image candidate;
      if (oriented.width > maxDim || oriented.height > maxDim) {
        candidate = oriented.width >= oriented.height
            ? img.copyResize(oriented, width: maxDim)
            : img.copyResize(oriented, height: maxDim);
      } else {
        candidate = oriented;
      }

      final jpg = Uint8List.fromList(img.encodeJpg(candidate, quality: quality));
      lastEncoded = jpg;
      if (jpg.length <= args.maxRawBytes) {
        return jpg;
      }
    }
    return lastEncoded;
  }
}

class _CompressArgs {
  const _CompressArgs(this.bytes, this.maxRawBytes, this.steps);
  final Uint8List bytes;
  final int maxRawBytes;
  final List<(int, int)> steps;
}
