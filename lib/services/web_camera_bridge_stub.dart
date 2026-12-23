import 'web_camera_bridge.dart';

/// Non-web stub (Android & iOS use native ImagePicker rear camera directly).
Future<CapturedCameraPhoto?> captureLiveWebCameraPhoto() async => null;
