import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/scan_throttle_service.dart';
import '../../../core/utils/barcode_util.dart';

class ScannerCameraView extends StatefulWidget {
  final Future<bool> Function(String result, bool isOcr) onResult;
  final Widget Function(BuildContext context, CameraController controller) builder;

  const ScannerCameraView({
    super.key,
    required this.onResult,
    required this.builder,
  });

  @override
  State<ScannerCameraView> createState() => ScannerCameraViewState();
}

class ScannerCameraViewState extends State<ScannerCameraView> with WidgetsBindingObserver {
  CameraController? _controller;
  Future<void>? _initFuture;
  int _cameraIndex = -1;
  List<CameraDescription> _cameras = [];

  final BarcodeScanner _barcodeScanner = BarcodeScanner(formats: [BarcodeFormat.all]);
  final TextRecognizer _textRecognizer = TextRecognizer();

  bool _isProcessing = false;
  bool _isDisposed = false;
  bool _permissionDenied = false;
  bool _cameraUnavailable = false;
  DateTime? _lastOcrAttempt;

  String? _lastFrameBarcode;
  DateTime? _lastFrameBarcodeAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initialize();
  }

  Future<void> _initialize() async {
    final status = await Permission.camera.request();
    if (_isDisposed || !mounted) return;

    if (status.isDenied || status.isPermanentlyDenied) {
      setState(() => _permissionDenied = true);
      return;
    }

    if (_cameras.isEmpty) {
      try {
        _cameras = await availableCameras();
      } catch (e) {
        if (kDebugMode) debugPrint('Error fetching cameras: $e');
        if (mounted && !_isDisposed) setState(() => _cameraUnavailable = true);
        return;
      }
    }

    if (_isDisposed || !mounted) return;
    if (_cameras.isEmpty) {
      setState(() => _cameraUnavailable = true);
      return;
    }

    for (var i = 0; i < _cameras.length; i++) {
      if (_cameras[i].lensDirection == CameraLensDirection.back) {
        _cameraIndex = i;
        break;
      }
    }
    if (_cameraIndex == -1) _cameraIndex = 0;

    await _startLiveFeed();
  }

  Future<void> _startLiveFeed() async {
    if (_isDisposed || !mounted || _cameras.isEmpty || _cameraIndex < 0) return;

    final camera = _cameras[_cameraIndex];
    final controller = CameraController(
      camera,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
    );
    _controller = controller;

    try {
      _initFuture = controller.initialize();
      await _initFuture;
      if (_isDisposed || !mounted) {
        return;
      }
      await controller.setFocusMode(FocusMode.auto);
      if (_isDisposed || !mounted) return;

      await controller.startImageStream(_processCameraImage);
      if (mounted && !_isDisposed) {
        setState(() {
          _permissionDenied = false;
          _cameraUnavailable = false;
        });
      }
    } catch (e) {
      if (kDebugMode) debugPrint('Error initializing camera: $e');
      if (mounted && !_isDisposed) {
        setState(() => _cameraUnavailable = true);
      }
    }
  }

  Future<void> _pauseFeed() async {
    final controller = _controller;
    if (controller != null && controller.value.isInitialized && controller.value.isStreamingImages) {
      try {
        await controller.stopImageStream();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    final controller = _controller;
    final initFuture = _initFuture;
    _controller = null;
    _initFuture = null;
    if (controller != null) {
      Future<void>(() async {
        try {
          if (initFuture != null) await initFuture;
        } catch (_) {}
        try {
          if (controller.value.isInitialized && controller.value.isStreamingImages) {
            await controller.stopImageStream();
          }
        } catch (_) {}
        try {
          await controller.dispose();
        } catch (_) {}
      });
    }
    _barcodeScanner.close();
    _textRecognizer.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (_isDisposed || controller == null || !controller.value.isInitialized) return;

    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _pauseFeed();
    } else if (state == AppLifecycleState.resumed) {
      restartFeed();
    }
  }

  void _processCameraImage(CameraImage image) async {
    if (_isProcessing || _isDisposed || !mounted) return;
    _isProcessing = true;

    final inputImage = _inputImageFromCameraImage(image);
    if (inputImage == null) {
      _isProcessing = false;
      return;
    }

    try {
      final barcodes = await _barcodeScanner.processImage(inputImage);
      if (_isDisposed || !mounted) return;

      if (barcodes.isNotEmpty) {
        for (final barcode in barcodes) {
          final rawVal = barcode.rawValue;
          if (rawVal != null && rawVal.trim().isNotEmpty) {
            final normalized = ScanThrottleController.normalizeBarcode(rawVal);
            final now = DateTime.now();
            if (_lastFrameBarcode == normalized &&
                _lastFrameBarcodeAt != null &&
                now.difference(_lastFrameBarcodeAt!) < const Duration(milliseconds: 1200)) {
              continue; // Debounce repeated detections of the same visible barcode
            }
            _lastFrameBarcode = normalized;
            _lastFrameBarcodeAt = now;

            final success = await widget.onResult(rawVal, false);
            if (_isDisposed || !mounted) return;
            if (success) {
              _isProcessing = true;
              await _pauseFeed();
              return;
            }
          }
        }
        return;
      }

      // TIER 2: OCR Fallback (throttled to max 1/sec)
      final now = DateTime.now();
      final lastAttempt = _lastOcrAttempt;
      if (lastAttempt != null && now.difference(lastAttempt).inMilliseconds < 1000) {
        return;
      }
      _lastOcrAttempt = now;

      final recognizedText = await _textRecognizer.processImage(inputImage);
      if (_isDisposed || !mounted) return;

      final fullText = recognizedText.text;
      if (fullText.trim().isEmpty) return;

      final candidates = PartNumberParser.extractCandidates(fullText);
      for (final candidate in candidates) {
        if (_isDisposed || !mounted) return;
        final success = await widget.onResult(candidate, true);
        if (_isDisposed || !mounted) return;
        if (success) {
          _isProcessing = true;
          await _pauseFeed();
          return;
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[Scanner] Frame error: $e');
    } finally {
      final controller = _controller;
      if (!_isDisposed && mounted && controller != null && controller.value.isStreamingImages) {
        _isProcessing = false;
      }
    }
  }

  InputImage? _inputImageFromCameraImage(CameraImage image) {
    final controller = _controller;
    if (controller == null || _cameras.isEmpty || _cameraIndex < 0) return null;

    final camera = _cameras[_cameraIndex];
    final sensorOrientation = camera.sensorOrientation;

    InputImageRotation? rotation;
    if (Platform.isIOS) {
      rotation = InputImageRotationValue.fromRawValue(sensorOrientation);
    } else if (Platform.isAndroid) {
      var rotationCompensation = _orientationToDegrees(controller.value.deviceOrientation);
      if (camera.lensDirection == CameraLensDirection.front) {
        rotationCompensation = (sensorOrientation + rotationCompensation) % 360;
      } else {
        rotationCompensation = (sensorOrientation - rotationCompensation + 360) % 360;
      }
      rotation = InputImageRotationValue.fromRawValue(rotationCompensation);
    }
    if (rotation == null) return null;

    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null ||
        (Platform.isAndroid && format != InputImageFormat.nv21) ||
        (Platform.isIOS && format != InputImageFormat.bgra8888)) {
      return null;
    }

    if (image.planes.isEmpty) return null;

    final plane = image.planes.first;
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  int _orientationToDegrees(DeviceOrientation orientation) {
    switch (orientation) {
      case DeviceOrientation.portraitUp:
        return 0;
      case DeviceOrientation.landscapeLeft:
        return 90;
      case DeviceOrientation.portraitDown:
        return 180;
      case DeviceOrientation.landscapeRight:
        return 270;
    }
  }

  Future<void> toggleFlash() async {
    final controller = _controller;
    if (_isDisposed || !mounted || controller == null || !controller.value.isInitialized) return;
    final mode = controller.value.flashMode;
    final newMode = mode == FlashMode.off ? FlashMode.torch : FlashMode.off;
    await controller.setFlashMode(newMode);
    if (mounted && !_isDisposed) setState(() {});
  }

  Future<void> setTorch(bool turnOn) async {
    final controller = _controller;
    if (_isDisposed || !mounted || controller == null || !controller.value.isInitialized) return;
    final newMode = turnOn ? FlashMode.torch : FlashMode.off;
    await controller.setFlashMode(newMode);
    if (mounted && !_isDisposed) setState(() {});
  }

  bool get isFlashOn => _controller?.value.flashMode == FlashMode.torch;
  FlashMode get flashMode => _controller?.value.flashMode ?? FlashMode.off;

  Future<void> restartFeed() async {
    if (_isDisposed || !mounted) return;
    _isProcessing = false;
    _lastFrameBarcode = null;
    final controller = _controller;
    if (controller == null) {
      await _startLiveFeed();
    } else if (controller.value.isInitialized && !controller.value.isStreamingImages) {
      await controller.startImageStream(_processCameraImage);
    }
  }

  Future<XFile?> takePicture() async {
    final controller = _controller;
    if (_isDisposed || controller == null || !controller.value.isInitialized || controller.value.isTakingPicture) {
      return null;
    }
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
      return await controller.takePicture();
    } catch (e) {
      if (kDebugMode) debugPrint('Error taking picture: $e');
      await restartFeed();
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_permissionDenied) {
      return Container(
        color: Colors.black,
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_off_rounded, color: Colors.white70, size: 48),
              const SizedBox(height: 12),
              const Text(
                'Camera permission is required to scan barcodes.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: 15),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => openAppSettings(),
                child: const Text('Open App Settings'),
              ),
            ],
          ),
        ),
      );
    }

    if (_cameraUnavailable) {
      return Container(
        color: Colors.black,
        padding: const EdgeInsets.all(24),
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline_rounded, color: Colors.white70, size: 48),
              SizedBox(height: 12),
              Text(
                'Camera unavailable on this device. Use Manual Search below.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 14),
              ),
            ],
          ),
        ),
      );
    }

    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return Container(
        color: Colors.black,
        child: const Center(child: CircularProgressIndicator(color: AppColors.primary)),
      );
    }

    return widget.builder(context, controller);
  }
}
