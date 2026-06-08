import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

/// Owns the [CameraController] lifecycle and exposes an image stream.
///
/// Callers subscribe via [onImage]; the manager throttles delivery so that
/// ML Kit is never handed a new frame while still processing the previous one.
class CameraManager {
  CameraManager({required this.onImage});

  /// Called on every camera frame that is ready to be analysed.
  final void Function(CameraImage image, int sensorOrientation) onImage;

  CameraController? _controller;
  List<CameraDescription> _cameras = [];

  /// 0 = back, 1 = front (mirrors [CameraLensDirection] ordinal).
  int _lensIndex = 0;

  bool _isStreaming = false;
  bool _isBusy = false; // true while ML Kit is processing a frame

  CameraController? get controller => _controller;
  bool get isStreaming => _isStreaming;

  // ── Initialisation ───────────────────────────────────────────────────────

  Future<void> init() async {
    _cameras = await availableCameras();
    await _startCamera();
  }

  Future<void> _startCamera() async {
    final description = _cameras[_lensIndex.clamp(0, _cameras.length - 1)];

    _controller = CameraController(
      description,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.nv21, // required by ML Kit on Android
    );

    await _controller!.initialize();
    await _startImageStream();
  }

  // ── Image stream ─────────────────────────────────────────────────────────

  Future<void> _startImageStream() async {
    if (_controller == null || !_controller!.value.isInitialized) return;

    _isStreaming = true;
    await _controller!.startImageStream((CameraImage image) {
      // Drop frames that arrive while the detector is still busy.
      if (_isBusy) return;
      _isBusy = true;
      onImage(image, _controller!.description.sensorOrientation);
    });
  }

  /// Call this once ML Kit finishes processing a frame so the next one is let through.
  void markFrameDone() => _isBusy = false;

  // ── Controls ─────────────────────────────────────────────────────────────

  Future<void> pauseStream() async {
    if (!_isStreaming) return;
    _isStreaming = false;
    await _controller?.stopImageStream();
  }

  Future<void> resumeStream() async {
    if (_isStreaming) return;
    await _startImageStream();
  }

  Future<void> switchCamera() async {
    await dispose();
    _lensIndex = (_lensIndex + 1) % _cameras.length;
    await _startCamera();
  }

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  Future<void> dispose() async {
    _isStreaming = false;
    await _controller?.stopImageStream().catchError((_) {});
    await _controller?.dispose();
    _controller = null;
  }
}
