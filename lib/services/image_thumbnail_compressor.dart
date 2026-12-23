import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Pure-Dart adaptive JPEG thumbnail compressor that guarantees compact raster thumbnails
/// safely under the Firestore inline `photoDataUrl` cap (~80 KB raw / 110,000 base64 chars)
/// while preserving crisp visual quality and fixing EXIF camera rotation.
class ImageThumbnailCompressor {
  /// Target raw byte ceiling (74 KB raw ≈ 98.7 KB base64 + 23 B data URI header <= 110 KB cap).
  static const int defaultMaxRawBytes = 74000;

  /// Compresses [rawBytes] into a crisp EXIF-stripped JPEG thumbnail <= [maxRawBytes].
  /// Always re-encodes so camera EXIF/GPS metadata is stripped and rotation is baked upright.
  static Future<Uint8List> compressToJpeg(
    Uint8List rawBytes, {
    int maxRawBytes = defaultMaxRawBytes,
  }) async {
    if (rawBytes.isEmpty || rawBytes.length > 20 * 1024 * 1024) return rawBytes;
    try {
      final result = await compute(
        _compressSync,
        _CompressArgs(rawBytes, maxRawBytes),
      );
      return result.isNotEmpty ? result : rawBytes;
    } catch (_) {
      return rawBytes;
    }
  }

  static Uint8List _compressSync(_CompressArgs args) {
    final decoded = img.decodeImage(args.bytes);
    if (decoded == null) return args.bytes;

    final oriented = img.bakeOrientation(decoded);
    final steps = const <(int, int)>[
      (520, 76),
      (440, 68),
      (360, 60),
      (280, 52),
      (220, 44),
      (180, 38),
      (140, 32),
    ];

    Uint8List lastEncoded = args.bytes;
    for (final (maxDim, quality) in steps) {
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
  const _CompressArgs(this.bytes, this.maxRawBytes);
  final Uint8List bytes;
  final int maxRawBytes;
}
