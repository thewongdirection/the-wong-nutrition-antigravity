import 'dart:convert';
import 'dart:js_interop';

import 'web_camera_bridge.dart';

@JS('__wongCaptureCameraPhoto')
external JSPromise<JSString?> _jsCaptureCameraPhoto();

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
