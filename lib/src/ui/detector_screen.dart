import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';
import 'package:permission_handler/permission_handler.dart';

import '../camera/camera_manager.dart';
import '../detection/object_detector_service.dart';
import 'bounding_box_painter.dart';

/// Root screen: full-screen camera preview with overlaid bounding boxes.
class DetectorScreen extends StatefulWidget {
  const DetectorScreen({super.key});

  @override
  State<DetectorScreen> createState() => _DetectorScreenState();
}

class _DetectorScreenState extends State<DetectorScreen>
    with WidgetsBindingObserver {
  // ── Services ──────────────────────────────────────────────────────────────
  late final CameraManager _cameraManager;
  late final ObjectDetectorService _detectorService;

  // ── State ─────────────────────────────────────────────────────────────────
  bool _permissionGranted = false;
  bool _isInitialised = false;
  bool _isDetectionPaused = false;
  bool _isFrontCamera = false;

  List<DetectedObject> _detectedObjects = [];
  Size _imageSize = Size.zero;

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _detectorService = ObjectDetectorService();
    _cameraManager = CameraManager(onImage: _handleFrame);
    _requestPermissionAndInit();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _cameraManager.pauseStream();
    } else if (state == AppLifecycleState.resumed && !_isDetectionPaused) {
      _cameraManager.resumeStream();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cameraManager.dispose();
    _detectorService.dispose();
    super.dispose();
  }

  // ── Initialisation ────────────────────────────────────────────────────────

  Future<void> _requestPermissionAndInit() async {
    final status = await Permission.camera.request();
    if (!mounted) return;
    if (status.isGranted) {
      setState(() => _permissionGranted = true);
      await _cameraManager.init();
      if (mounted) setState(() => _isInitialised = true);
    } else {
      setState(() => _permissionGranted = false);
    }
  }

  // ── Frame pipeline ────────────────────────────────────────────────────────

  /// Receives every un-throttled camera frame and runs ML Kit on it.
  Future<void> _handleFrame(CameraImage image, int sensorOrientation) async {
    final lensDir = _isFrontCamera
        ? CameraLensDirection.front
        : CameraLensDirection.back;

    final results = await _detectorService.processFrame(
      image,
      sensorOrientation,
      lensDir,
    );

    // Always signal we are done so the next frame can be accepted.
    _cameraManager.markFrameDone();

    if (!mounted) return;
    setState(() {
      _detectedObjects = results;
      // Store frame size for coordinate scaling in the painter.
      _imageSize = Size(image.width.toDouble(), image.height.toDouble());
    });
  }

  // ── Controls ──────────────────────────────────────────────────────────────

  Future<void> _toggleDetection() async {
    if (_isDetectionPaused) {
      await _cameraManager.resumeStream();
    } else {
      await _cameraManager.pauseStream();
      if (mounted) setState(() => _detectedObjects = []);
    }
    if (mounted) setState(() => _isDetectionPaused = !_isDetectionPaused);
  }

  Future<void> _switchCamera() async {
    setState(() {
      _isInitialised = false;
      _detectedObjects = [];
    });
    await _cameraManager.switchCamera();
    if (mounted) {
      setState(() {
        _isFrontCamera = !_isFrontCamera;
        _isInitialised = true;
      });
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (!_permissionGranted) return _PermissionDeniedView(onRetry: _requestPermissionAndInit);
    if (!_isInitialised) return const _LoadingView();

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _CameraPreviewWidget(controller: _cameraManager.controller!),
          if (_detectedObjects.isNotEmpty && _imageSize != Size.zero)
            LayoutBuilder(
              builder: (_, constraints) => CustomPaint(
                painter: BoundingBoxPainter(
                  objects: _detectedObjects,
                  imageSize: _imageSize,
                  previewSize: constraints.biggest,
                  isFrontCamera: _isFrontCamera,
                ),
              ),
            ),
          _ControlsOverlay(
            isPaused: _isDetectionPaused,
            onToggle: _toggleDetection,
            onSwitch: _switchCamera,
            isFront: _isFrontCamera,
            objectCount: _detectedObjects.length,
          ),
        ],
      ),
    );
  }
}

// ── Extracted widgets ─────────────────────────────────────────────────────────

/// Scales the camera preview to fill the screen while maintaining aspect ratio.
class _CameraPreviewWidget extends StatelessWidget {
  const _CameraPreviewWidget({required this.controller});
  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: controller.value.previewSize?.height ?? 1,
          height: controller.value.previewSize?.width ?? 1,
          child: CameraPreview(controller),
        ),
      ),
    );
  }
}

class _ControlsOverlay extends StatelessWidget {
  const _ControlsOverlay({
    required this.isPaused,
    required this.onToggle,
    required this.onSwitch,
    required this.isFront,
    required this.objectCount,
  });

  final bool isPaused;
  final bool isFront;
  final int objectCount;
  final VoidCallback onToggle;
  final VoidCallback onSwitch;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        children: [
          // Top bar: object count badge
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _Badge(label: 'Objects: $objectCount'),
                _Badge(label: isFront ? 'Front' : 'Back'),
              ],
            ),
          ),

          const Spacer(),

          // Bottom controls
          Padding(
            padding: const EdgeInsets.only(bottom: 32),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                // Switch camera
                _IconBtn(
                  icon: Icons.flip_camera_android,
                  tooltip: 'Switch camera',
                  onTap: onSwitch,
                ),

                // Pause / resume
                _IconBtn(
                  icon: isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                  tooltip: isPaused ? 'Resume detection' : 'Pause detection',
                  onTap: onToggle,
                  size: 64,
                  iconSize: 36,
                ),

                // Spacer to balance layout
                const SizedBox(width: 56),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(label,
            style: const TextStyle(color: Colors.white, fontSize: 13)),
      );
}

class _IconBtn extends StatelessWidget {
  const _IconBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.size = 56,
    this.iconSize = 28,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Tooltip(
          message: tooltip,
          child: Container(
            width: size,
            height: size,
            decoration: const BoxDecoration(
              color: Colors.black54,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.white, size: iconSize),
          ),
        ),
      );
}

class _LoadingView extends StatelessWidget {
  const _LoadingView();

  @override
  Widget build(BuildContext context) => const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: Colors.white),
              SizedBox(height: 16),
              Text('Starting camera…',
                  style: TextStyle(color: Colors.white70)),
            ],
          ),
        ),
      );
}

class _PermissionDeniedView extends StatelessWidget {
  const _PermissionDeniedView({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.no_photography,
                    color: Colors.white54, size: 64),
                const SizedBox(height: 20),
                const Text(
                  'Camera permission is required for object detection.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 16),
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: onRetry,
                  child: const Text('Grant Permission'),
                ),
              ],
            ),
          ),
        ),
      );
}
