import 'package:flutter/material.dart';
import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';

/// Draws bounding boxes + labels for every [DetectedObject] over the
/// camera preview. Coordinates from ML Kit are relative to the input
/// image size, so we scale them to the widget's render size here.
class BoundingBoxPainter extends CustomPainter {
  BoundingBoxPainter({
    required this.objects,
    required this.imageSize,   // original camera frame dimensions
    required this.previewSize, // widget dimensions on screen
    required this.isFrontCamera,
  });

  final List<DetectedObject> objects;
  final Size imageSize;
  final Size previewSize;
  final bool isFrontCamera;

  static const _boxPaint = null; // lazy-initialised below

  @override
  void paint(Canvas canvas, Size size) {
    final boxPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = Colors.greenAccent;

    final bgPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = Colors.black54;

    final labelStyle = const TextStyle(
      color: Colors.white,
      fontSize: 12,
      fontWeight: FontWeight.w600,
    );

    // Scale factors from image coords → screen coords.
    final scaleX = size.width / imageSize.width;
    final scaleY = size.height / imageSize.height;

    for (final obj in objects) {
      final raw = obj.boundingBox;

      // Mirror x-axis for front camera (ML Kit doesn't mirror).
      double left = raw.left * scaleX;
      double right = raw.right * scaleX;
      if (isFrontCamera) {
        left = size.width - raw.right * scaleX;
        right = size.width - raw.left * scaleX;
      }

      final rect = Rect.fromLTRB(
        left,
        raw.top * scaleY,
        right,
        raw.bottom * scaleY,
      );

      canvas.drawRect(rect, boxPaint);

      // Build label: top label + confidence (or "Unknown" if unclassified).
      final label = _buildLabel(obj);
      final tp = TextPainter(
        text: TextSpan(text: label, style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: rect.width.abs());

      final labelRect = Rect.fromLTWH(
        rect.left,
        rect.top - tp.height - 4,
        tp.width + 8,
        tp.height + 4,
      );
      canvas.drawRect(labelRect, bgPaint);
      tp.paint(canvas, Offset(rect.left + 4, labelRect.top + 2));
    }
  }

  String _buildLabel(DetectedObject obj) {
    if (obj.labels.isEmpty) return 'Unknown';
    final top = obj.labels.reduce((a, b) => a.confidence > b.confidence ? a : b);
    final pct = (top.confidence * 100).toStringAsFixed(0);
    return '${top.text} $pct%';
  }

  @override
  bool shouldRepaint(BoundingBoxPainter old) =>
      old.objects != objects ||
      old.imageSize != imageSize ||
      old.isFrontCamera != isFrontCamera;
}
