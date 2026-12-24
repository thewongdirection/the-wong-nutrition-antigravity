import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'web_camera_bridge.dart';

@JS('__wongCaptureCameraPhoto')
external JSPromise<JSString?> _jsCaptureCameraPhoto();

@JS('__wongCompressImageToJpeg')
external JSPromise<JSString?> _jsCompressImageToJpeg(
  JSString base64Input,
  JSString mimeType,
  JSNumber maxBase64Chars,
  JSNumber startMaxDim,
);

/// Invokes the live dark-mode camera viewfinder defined in web/index.html.
Future<CapturedCameraPhoto?> captureLiveWebCameraPhoto() async {
  try {
    final result = await _jsCaptureCameraPhoto().toDart;
    if (result == null) return null;
    final raw = result.toDart;
    if (raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return null;
    final analysisB64 = decoded['analysisBase64']?.toString() ?? '';
    final thumbB64 = decoded['thumbnailBase64']?.toString() ?? '';
    if (analysisB64.isEmpty) return null;
    final analysisBytes = base64Decode(analysisB64);
    final thumbBytes = thumbB64.isNotEmpty ? base64Decode(thumbB64) : analysisBytes;
    return CapturedCameraPhoto(
      analysisBytes: analysisBytes,
      thumbnailBytes: thumbBytes,
      mimeType: decoded['mimeType']?.toString() ?? 'image/jpeg',
    );
  } catch (_) {
    return null;
  }
}

/// Compresses any gallery/camera image to an adaptive JPEG via HTML5 Canvas.
Future<Uint8List?> compressWebImageToJpegThumbnail(
  Uint8List rawBytes, {
  String mimeType = 'image/jpeg',
  int maxRawBytes = 74000,
  int startMaxDim = 520,
}) async {
  try {
    final maxB64 = ((maxRawBytes * 4) / 3).floor();
    final result = await _jsCompressImageToJpeg(
      base64Encode(rawBytes).toJS,
      mimeType.toJS,
      maxB64.toJS,
      startMaxDim.toJS,
    ).toDart;
    if (result == null) return null;
    final b64 = result.toDart;
    if (b64.isEmpty) return null;
    return base64Decode(b64);
  } catch (_) {
    return null;
  }
}
