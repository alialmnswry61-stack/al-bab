import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// Smart document check, done on the phone with Google ML Kit (free, works
/// offline). It makes cheating harder; it cannot prove a card is genuine,
/// which needs the government's records, so the admin still reviews.

enum CardKind { nationalFront, nationalBack, residence }

class CardCheck {
  CardCheck({required this.isCard, required this.reason, required this.text});

  /// The photo looks like a card (text, and a face photo on the ID front).
  final bool isCard;

  /// Why it was refused (Arabic), when [isCard] is false.
  final String reason;

  /// Text read from the card (Latin letters and digits).
  final String text;

  /// Digit runs on the card with spaces and dashes removed.
  Set<String> get numbers {
    final out = <String>{};
    for (final line in text.split('\n')) {
      final digits = line.replaceAll(RegExp(r'[\s\-]'), '');
      for (final m in RegExp(r'\d{4,}').allMatches(digits)) {
        out.add(m.group(0)!);
      }
    }
    return out;
  }
}

Future<File> _tempFile(Uint8List bytes, String name) async {
  final dir = await getTemporaryDirectory();
  final f = File(
    '${dir.path}/$name-${DateTime.now().microsecondsSinceEpoch}.jpg',
  );
  await f.writeAsBytes(bytes, flush: true);
  return f;
}

/// Reads a card photo: is it a card, and what does it say.
Future<CardCheck> checkCard(Uint8List bytes, CardKind kind) async {
  final file = await _tempFile(bytes, 'card');
  final input = InputImage.fromFilePath(file.path);
  final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  final faces = FaceDetector(
    options: FaceDetectorOptions(performanceMode: FaceDetectorMode.accurate),
  );
  try {
    final text = (await recognizer.processImage(input)).text;
    final found = await faces.processImage(input);
    final size = await decodeImageFromList(bytes);
    final width = size.width.toDouble();
    final letters = text.replaceAll(RegExp(r'\s'), '').length;
    final digits = RegExp(r'\d').allMatches(text).length;

    // A face filling the picture: a photo of a person, not of a card.
    final bigFace = found.any((f) => f.boundingBox.width > width * 0.35);
    if (bigFace) {
      return CardCheck(
        isCard: false,
        reason: 'هذه صورة شخص وليست بطاقة. صوّر البطاقة نفسها.',
        text: text,
      );
    }
    final ok = switch (kind) {
      // The ID front carries the holder's small photo and printed details.
      CardKind.nationalFront => found.isNotEmpty && letters >= 12,
      // The back has the machine-readable lines (<<<) and numbers.
      CardKind.nationalBack =>
        text.contains('<<') || (digits >= 12 && letters >= 20),
      CardKind.residence => letters >= 8 || digits >= 4,
    };
    return CardCheck(
      isCard: ok,
      reason: ok
          ? ''
          : switch (kind) {
              CardKind.nationalFront =>
                'لم نجد بطاقة وطنية واضحة في الصورة. صوّر الوجه الأمامي '
                    'كاملاً بإضاءة جيدة وبدون لمعان.',
              CardKind.nationalBack =>
                'لم نجد الوجه الخلفي للبطاقة الوطنية. صوّره كاملاً وبوضوح.',
              CardKind.residence =>
                'لم نجد بطاقة سكن واضحة في الصورة. صوّرها كاملة بإضاءة جيدة.',
            },
      text: text,
    );
  } finally {
    await recognizer.close();
    await faces.close();
    unawaited(file.delete().catchError((_) => file));
  }
}

/// Exactly one face in a photo (used for the selfie taken by [LiveSelfieScreen]).
Future<int> countFaces(Uint8List bytes) async {
  final file = await _tempFile(bytes, 'face');
  final faces = FaceDetector(
    options: FaceDetectorOptions(performanceMode: FaceDetectorMode.accurate),
  );
  try {
    return (await faces.processImage(
      InputImage.fromFilePath(file.path),
    )).length;
  } finally {
    await faces.close();
    unawaited(file.delete().catchError((_) => file));
  }
}

enum _Step { findFace, smile, blinkClose, blinkOpen, done }

/// Live selfie: the front camera watches the face and asks the courier to
/// smile, then to blink. A printed photo or a picture on another screen
/// can't do that. The photo is taken automatically at the end and returned.
class LiveSelfieScreen extends StatefulWidget {
  const LiveSelfieScreen({super.key});

  @override
  State<LiveSelfieScreen> createState() => _LiveSelfieScreenState();
}

class _LiveSelfieScreenState extends State<LiveSelfieScreen> {
  CameraController? _camera;
  final _detector = FaceDetector(
    options: FaceDetectorOptions(
      enableClassification: true,
      performanceMode: FaceDetectorMode.fast,
      minFaceSize: 0.25,
    ),
  );
  _Step _step = _Step.findFace;
  bool _processing = false;
  String? _error;
  String _hint = '';
  Timer? _timeout;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final cameras = await availableCameras();
      final front = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        front,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _camera = controller;
        _step = _Step.findFace;
        _error = null;
      });
      await controller.startImageStream(_onFrame);
      _timeout?.cancel();
      _timeout = Timer(const Duration(seconds: 60), () {
        if (_step != _Step.done && mounted) {
          _stop();
          setState(
            () => _error =
                'انتهى الوقت. تأكد من الإضاءة وأن وجهك وحده داخل الإطار ثم أعد المحاولة.',
          );
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذر فتح الكاميرا: $e');
    }
  }

  Future<void> _stop() async {
    _timeout?.cancel();
    final c = _camera;
    if (c != null && c.value.isStreamingImages) {
      await c.stopImageStream().catchError((_) {});
    }
  }

  InputImage? _toInput(CameraImage image) {
    final c = _camera!;
    final rotation =
        InputImageRotationValue.fromRawValue(c.description.sensorOrientation) ??
        InputImageRotation.rotation270deg;
    final Uint8List bytes;
    if (image.planes.length == 1) {
      bytes = image.planes.first.bytes; // already NV21
    } else if (image.planes.length == 3) {
      bytes = _yuv420ToNv21(image);
    } else {
      return null;
    }
    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: InputImageFormat.nv21,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
  }

  static Uint8List _yuv420ToNv21(CameraImage image) {
    final w = image.width, h = image.height;
    final out = Uint8List(w * h * 3 ~/ 2);
    final y = image.planes[0], u = image.planes[1], v = image.planes[2];
    var i = 0;
    for (var row = 0; row < h; row++) {
      out.setRange(i, i + w, y.bytes, row * y.bytesPerRow);
      i += w;
    }
    final uvPixel = u.bytesPerPixel ?? 1;
    for (var row = 0; row < h ~/ 2; row++) {
      for (var col = 0; col < w ~/ 2; col++) {
        final idx = row * u.bytesPerRow + col * uvPixel;
        out[i++] = v.bytes[idx];
        out[i++] = u.bytes[idx];
      }
    }
    return out;
  }

  Future<void> _onFrame(CameraImage image) async {
    if (_processing || _step == _Step.done || !mounted) return;
    _processing = true;
    try {
      final input = _toInput(image);
      if (input == null) return;
      final faces = await _detector.processImage(input);
      if (!mounted) return;
      if (faces.length != 1) {
        setState(
          () => _hint = faces.isEmpty
              ? 'ضع وجهك داخل الإطار'
              : 'يجب أن يظهر وجه واحد فقط',
        );
        return;
      }
      final f = faces.first;
      final smile = f.smilingProbability ?? 0;
      final eyes = [
        f.leftEyeOpenProbability ?? 1,
        f.rightEyeOpenProbability ?? 1,
      ];
      final facingCamera =
          (f.headEulerAngleY ?? 0).abs() < 20 &&
          (f.headEulerAngleZ ?? 0).abs() < 20;
      setState(() => _hint = facingCamera ? '' : 'انظر مباشرة إلى الكاميرا');
      if (!facingCamera) return;
      switch (_step) {
        case _Step.findFace:
          setState(() => _step = _Step.smile);
        case _Step.smile:
          if (smile > 0.8) setState(() => _step = _Step.blinkClose);
        case _Step.blinkClose:
          if (eyes.every((e) => e < 0.2)) {
            setState(() => _step = _Step.blinkOpen);
          }
        case _Step.blinkOpen:
          if (eyes.every((e) => e > 0.7)) await _capture();
        case _Step.done:
          break;
      }
    } catch (_) {
      // A bad frame; the next one is tried.
    } finally {
      _processing = false;
    }
  }

  Future<void> _capture() async {
    setState(() => _step = _Step.done);
    await _stop();
    try {
      final shot = await _camera!.takePicture();
      final bytes = await shot.readAsBytes();
      final count = await countFaces(bytes);
      if (!mounted) return;
      if (count != 1) {
        setState(() {
          _error = 'لم تظهر الصورة وجهاً واحداً واضحاً. أعد المحاولة.';
        });
        return;
      }
      Navigator.pop(context, bytes);
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذر التقاط الصورة: $e');
    }
  }

  Future<void> _retry() async {
    await _camera?.dispose();
    setState(() {
      _camera = null;
      _error = null;
    });
    await _start();
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _camera?.dispose();
    _detector.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _camera;
    final instruction = switch (_step) {
      _Step.findFace => 'ضع وجهك داخل الإطار',
      _Step.smile => 'ابتسم 😊',
      _Step.blinkClose => 'أغمض عينيك',
      _Step.blinkOpen => 'افتح عينيك',
      _Step.done => 'جاري التقاط الصورة...',
    };
    final progress = switch (_step) {
      _Step.findFace => 0.1,
      _Step.smile => 0.35,
      _Step.blinkClose => 0.6,
      _Step.blinkOpen => 0.8,
      _Step.done => 1.0,
    };
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: const Text('الصورة الشخصية الحية')),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error, color: Colors.orange, size: 64),
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _retry,
                      child: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              ),
            )
          : c == null || !c.value.isInitialized
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                LinearProgressIndicator(value: progress, minHeight: 6),
                Expanded(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Center(child: CameraPreview(c)),
                      IgnorePointer(
                        child: Container(
                          width: 240,
                          height: 320,
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.white, width: 3),
                            borderRadius: BorderRadius.circular(160),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: double.infinity,
                  color: Colors.black,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Text(
                        instruction,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (_hint.isNotEmpty)
                        Text(
                          _hint,
                          style: const TextStyle(color: Colors.amber),
                        ),
                      const SizedBox(height: 4),
                      const Text(
                        'نتأكد أنك شخص حقيقي أمام الكاميرا. لا تُقبل صورة مطبوعة أو من شاشة.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
