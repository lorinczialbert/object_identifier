import 'dart:typed_data';
import 'dart:ui' show Size;
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';

/// Wraps ML Kit's [ObjectDetector] and converts raw [CameraImage] frames
/// into a list of [DetectedObject]s.
class ObjectDetectorService {
  ObjectDetectorService() {
    // Base model: detects up to 5 objects per frame, enables classification
    // and multiple-object mode so overlapping items are each labelled.
    final options = ObjectDetectorOptions(
      mode: DetectionMode.stream,       // optimised for continuous frames
      classifyObjects: true,
      multipleObjects: true,
    );
    _detector = ObjectDetector(options: options);
  }

  late final ObjectDetector _detector;

  // ── Frame processing ──────────────────────────────────────────────────────

  /// Convert a [CameraImage] (NV21 / YUV420) into an [InputImage] and run
  /// detection. Returns an empty list on any error.
  Future<List<DetectedObject>> processFrame(
    CameraImage image,
    int sensorOrientation,
    CameraLensDirection lensDirection,
  ) async {
    final inputImage = _buildInputImage(image, sensorOrientation, lensDirection);
    if (inputImage == null) return [];

    try {
      return await _detector.processImage(inputImage);
    } catch (e) {
      debugPrint('ML Kit error: $e');
      return [];
    }
  }

  // ── InputImage construction ───────────────────────────────────────────────

  InputImage? _buildInputImage(
    CameraImage image,
    int sensorOrientation,
    CameraLensDirection lensDirection,
  ) {
    // ML Kit on Android expects a flat NV21 byte buffer.
    final WriteBuffer allBytes = WriteBuffer();
    for (final plane in image.planes) {
      allBytes.putUint8List(plane.bytes);
    }
    final bytes = allBytes.done().buffer.asUint8List();

    final rotation = _rotationFromSensor(sensorOrientation, lensDirection);
    if (rotation == null) return null;

    final metadata = InputImageMetadata(
      size: Size(image.width.toDouble(), image.height.toDouble()),
      rotation: rotation,
      format: InputImageFormat.nv21,
      bytesPerRow: image.planes[0].bytesPerRow,
    );

    return InputImage.fromBytes(bytes: bytes, metadata: metadata);
  }

  /// Maps Android sensor orientation degrees to [InputImageRotation].
  InputImageRotation? _rotationFromSensor(
    int sensorOrientation,
    CameraLensDirection lensDirection,
  ) {
    // For the front camera the image is mirrored, so flip 90 ↔ 270.
    int adjusted = sensorOrientation;
    if (lensDirection == CameraLensDirection.front) {
      adjusted = (360 - sensorOrientation) % 360;
    }
    return InputImageRotationValue.fromRawValue(adjusted);
  }

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  Future<void> dispose() => _detector.close();
}
