import 'dart:typed_data';

import 'web_camera_bridge_stub.dart'
    if (dart.library.js_interop) 'web_camera_bridge_web.dart' as impl;

/// Captured photo bytes returned from the direct in-browser live camera viewfinder.
class CapturedCameraPhoto {
  const CapturedCameraPhoto({
    required this.analysisBytes,
    required this.thumbnailBytes,
    this.mimeType = 'image/jpeg',
  });

  /// Higher-resolution bytes (up to ~1024px) used for AI meal identification.
  final Uint8List analysisBytes;

  /// Compact JPEG thumbnail bytes (<= 74 KB) guaranteed to fit cloud sync storage.
  final Uint8List thumbnailBytes;
  final String mimeType;
}

/// Launches the live in-app camera viewfinder on Web (getUserMedia rear camera with
/// native capture="environment" fallback). Returns null if canceled or unsupported.
Future<CapturedCameraPhoto?> captureLiveWebCameraPhoto() {
  return impl.captureLiveWebCameraPhoto();
}

/// Uses hardware-accelerated browser `<canvas>` to adaptively compress any uploaded
/// photo into a crisp JPEG thumbnail guaranteed under [maxRawBytes] (~74 KB).
/// Returns null on non-web platforms (where Dart isolate compressor is used).
Future<Uint8List?> compressWebImageToJpegThumbnail(
  Uint8List rawBytes, {
  String mimeType = 'image/jpeg',
  int maxRawBytes = 74000,
}) {
  return impl.compressWebImageToJpegThumbnail(
    rawBytes,
    mimeType: mimeType,
    maxRawBytes: maxRawBytes,
  );
}
