import 'dart:typed_data';

import 'web_camera_bridge.dart';

/// Non-web stub (Android & iOS use native ImagePicker + isolate JPEG compressor).
Future<CapturedCameraPhoto?> captureLiveWebCameraPhoto() async => null;

Future<Uint8List?> compressWebImageToJpegThumbnail(
  Uint8List rawBytes, {
  String mimeType = 'image/jpeg',
  int maxRawBytes = 74000,
  int startMaxDim = 520,
}) async =>
    null;
