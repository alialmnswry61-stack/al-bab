import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:al_bab_core/al_bab_core.dart' show qwkLime;
import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../device.dart';

/// Smart document check, done on the phone with Google ML Kit (free, works
/// offline). It makes cheating harder; it cannot prove a card is genuine,
/// which needs the government's records, so the admin still reviews.

enum CardKind { nationalFront, nationalBack, residence, residenceBack }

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
      CardKind.residence ||
      CardKind.residenceBack => letters >= 8 || digits >= 4,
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
              CardKind.residenceBack =>
                'لم نجد الوجه الخلفي لبطاقة السكن. صوّره كاملاً بإضاءة جيدة.',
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

/// What [LiveSelfieScreen] returns: the photo, and whether the liveness
/// steps (smile + blink) were passed. A manual photo ([live] false) is still
/// accepted, but the account then waits for the admin's review.
class LiveSelfieResult {
  const LiveSelfieResult(this.bytes, {required this.live});
  final Uint8List bytes;
  final bool live;
}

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
      minFaceSize: 0.15,
    ),
  );
  _Step _step = _Step.findFace;
  bool _processing = false;
  String? _error;
  String _hint = '';
  String _status = 'جارٍ تشغيل الفحص...';
  Timer? _timeout;

  /// After a while without success the courier may take the photo by hand.
  bool _offerManual = false;

  /// The face is centred in the oval at a good distance: the oval turns
  /// green, and only then do the steps go on or can a photo be taken.
  bool _inFrame = false;

  /// Frames go to ML Kit as JPEG files (see [_fileInput]).
  bool _useFile = false;
  int _fileSlot = 0;

  /// Where the face is (shown small under the instructions, so a screenshot
  /// tells what the detector sees).
  String _place = '';

  /// Frame rotations to try. Phones differ in how the front camera is
  /// mounted; when no face is found for a while the next one is tried, and
  /// the one that finds a face is kept.
  List<InputImageRotation> _rotations = const [];
  int _rotation = 0;
  bool _rotationLocked = false;
  int _framesWithoutFace = 0;
  int _frameErrors = 0;

  /// The last camera frame (NV21) and its rotation, kept so the selfie can
  /// be made from it when the camera can't take a still photo.
  ({Uint8List bytes, int width, int height, int rotation})? _lastFrame;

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
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      final sensor = InputImageRotationValue.fromRawValue(
        front.sensorOrientation,
      );
      _rotations = [
        ?sensor,
        for (final r in const [
          InputImageRotation.rotation270deg,
          InputImageRotation.rotation90deg,
          InputImageRotation.rotation0deg,
          InputImageRotation.rotation180deg,
        ])
          if (r != sensor) r,
      ];
      setState(() {
        _camera = controller;
        _step = _Step.findFace;
        _error = null;
        _offerManual = false;
      });
      await controller.startImageStream(_onFrame);
      _timeout?.cancel();
      _timeout = Timer(const Duration(seconds: 20), () {
        if (_step != _Step.done && mounted) {
          setState(() => _offerManual = true);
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
    final rotation = _rotations.isEmpty
        ? (InputImageRotationValue.fromRawValue(
                c.description.sensorOrientation,
              ) ??
              InputImageRotation.rotation270deg)
        : _rotations[_rotation % _rotations.length];
    final Uint8List bytes;
    if (image.planes.length == 1) {
      bytes = image.planes.first.bytes; // already NV21
    } else if (image.planes.length == 3 || image.planes.length == 2) {
      bytes = _yuv420ToNv21(image);
    } else {
      return null;
    }
    _lastFrame = (
      bytes: bytes,
      width: image.width,
      height: image.height,
      rotation: rotation.rawValue,
    );
    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: InputImageFormat.nv21,
        bytesPerRow: image.width,
      ),
    );
  }

  static Uint8List _yuv420ToNv21(CameraImage image) {
    final w = image.width, h = image.height;
    final out = Uint8List(w * h * 3 ~/ 2);
    final y = image.planes[0], u = image.planes[1];
    final v = image.planes.length > 2 ? image.planes[2] : image.planes[1];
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
      var input = _toInput(image);
      if (input == null) return;
      if (_useFile) input = await _fileInput();
      if (input == null) return;
      final faces = await _detector.processImage(input);
      if (!mounted) return;
      _frameErrors = 0;
      if (faces.isEmpty) {
        _inFrame = false;
        _framesWithoutFace++;
        // Nothing found for a while: try the next rotation.
        if (!_rotationLocked && _framesWithoutFace % 6 == 0) _rotation++;
        setState(() {
          _hint = 'ضع وجهك داخل الإطار، وقرّب الهاتف قليلاً';
          _status = 'لم يظهر وجه بعد';
        });
        return;
      }
      _rotationLocked = true;
      _framesWithoutFace = 0;
      if (faces.length > 1) {
        setState(() {
          _inFrame = false;
          _hint = 'يجب أن يظهر وجه واحد فقط';
        });
        return;
      }
      final f = faces.first;
      final smile = f.smilingProbability;
      final left = f.leftEyeOpenProbability;
      final right = f.rightEyeOpenProbability;
      final eyes = left == null || right == null ? null : (left + right) / 2;
      final facingCamera =
          (f.headEulerAngleY ?? 0).abs() < 30 &&
          (f.headEulerAngleZ ?? 0).abs() < 30;
      // Is the face inside the oval guide? Measured in the upright image:
      // centred, and neither too small (far) nor too big (too close).
      final fr = _lastFrame;
      String? placeHint;
      if (fr != null) {
        final sideways = fr.rotation == 90 || fr.rotation == 270;
        final w = (sideways ? fr.height : fr.width).toDouble();
        final h = (sideways ? fr.width : fr.height).toDouble();
        final box = f.boundingBox;
        final cx = box.center.dx / w, cy = box.center.dy / h;
        final size = box.width / w;
        _place =
            'الموضع ${(cx * 100).round()}% / ${(cy * 100).round()}%'
            '   الحجم ${(size * 100).round()}%';
        if (size < 0.18) {
          placeHint = 'قرّب الهاتف من وجهك';
        } else if (size > 0.90) {
          placeHint = 'أبعد الهاتف قليلاً';
        } else if ((cx - 0.5).abs() > 0.22 || (cy - 0.5).abs() > 0.25) {
          placeHint = 'ضع وجهك في وسط الإطار';
        }
      }
      final inFrame = placeHint == null && facingCamera;
      setState(() {
        _inFrame = inFrame;
        _hint = placeHint ?? (facingCamera ? '' : 'انظر مباشرة إلى الكاميرا');
        _status =
            '$_place\nوجه ✓   ابتسامة ${smile == null ? '-' : '${(smile * 100).round()}%'}'
            '   العينان ${eyes == null ? '-' : '${(eyes * 100).round()}%'}';
      });
      if (!inFrame) return;
      switch (_step) {
        case _Step.findFace:
          setState(() => _step = _Step.smile);
        case _Step.smile:
          // No smile score on this phone: go on to the blink.
          if (smile == null || smile > 0.6) {
            setState(() => _step = _Step.blinkClose);
          }
        case _Step.blinkClose:
          if (eyes == null) {
            await _capture(live: false);
          } else if (eyes < 0.35) {
            setState(() => _step = _Step.blinkOpen);
          }
        case _Step.blinkOpen:
          if (eyes == null || eyes > 0.6) await _capture(live: true);
        case _Step.done:
          break;
      }
    } on PlatformException catch (e) {
      // On some phones ML Kit can't read raw camera frames. From then on each
      // frame goes through a JPEG file, the way the card photos are read.
      if (e.code == 'InputImageConverterError' && !_useFile) {
        _useFile = true;
        return;
      }
      _showError(e);
    } catch (e) {
      _showError(e);
    } finally {
      _processing = false;
    }
  }

  /// The last frame as an upright JPEG file, for ML Kit.
  Future<InputImage?> _fileInput() async {
    final fr = _lastFrame;
    if (fr == null) return null;
    final jpeg = await Device.nv21ToJpeg(
      fr.bytes,
      fr.width,
      fr.height,
      fr.rotation,
    );
    if (jpeg == null) return null;
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/selfie-frame-${_fileSlot++ % 2}.jpg');
    await file.writeAsBytes(jpeg, flush: true);
    return InputImage.fromFilePath(file.path);
  }

  /// A bad frame; the next one is tried. Many in a row: the live check
  /// doesn't work on this phone, so offer the manual photo at once. The
  /// error is shown small on screen so a screenshot tells what failed.
  void _showError(Object e) {
    _frameErrors++;
    if (!mounted) return;
    final msg = e.toString().split('\n').first;
    setState(() {
      _status =
          'خطأ في الفحص: ${msg.length > 120 ? msg.substring(0, 120) : msg}';
      if (_frameErrors >= 10) _offerManual = true;
    });
  }

  Future<void> _capture({required bool live}) async {
    final frame = _lastFrame;
    setState(() => _step = _Step.done);
    await _stop();
    Uint8List? bytes;
    try {
      final shot = await _camera!.takePicture();
      bytes = await shot.readAsBytes();
    } catch (_) {
      bytes = null; // some phones fail here; use the last camera frame
    }
    if (bytes == null && frame != null) {
      bytes = await Device.nv21ToJpeg(
        frame.bytes,
        frame.width,
        frame.height,
        frame.rotation,
      );
    }
    if (!mounted) return;
    if (bytes == null) {
      setState(() => _error = 'تعذر التقاط الصورة. أعد المحاولة.');
      return;
    }
    var count = 1;
    try {
      count = await countFaces(bytes);
    } catch (_) {
      count = 1; // the check failed on this phone: the admin looks instead
    }
    if (!mounted) return;
    if (count > 1 || (live && count == 0)) {
      setState(() {
        _error = 'لم تظهر الصورة وجهاً واحداً واضحاً. أعد المحاولة.';
      });
      return;
    }
    Navigator.pop(context, LiveSelfieResult(bytes, live: live));
  }

  Future<void> _retry() async {
    await _camera?.dispose();
    setState(() {
      _camera = null;
      _error = null;
      _step = _Step.findFace;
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
      _Step.findFace => 'ضع وجهك داخل الإطار حتى يصبح أخضر',
      _Step.smile => 'ابتسم 😊',
      _Step.blinkClose => 'أغمض عينيك لحظة ثم افتحهما',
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
                            border: Border.all(
                              color: _inFrame ? qwkLime : Colors.white,
                              width: _inFrame ? 5 : 3,
                            ),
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
                      if (_status.isNotEmpty)
                        Text(
                          _status,
                          textDirection: TextDirection.rtl,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                      if (_offerManual && _step != _Step.done) ...[
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white54),
                          ),
                          // Only with the face in place (green oval).
                          onPressed: _inFrame
                              ? () => _capture(live: false)
                              : null,
                          icon: const Icon(Icons.camera_alt),
                          label: const Text('التقط الصورة الآن'),
                        ),
                        const Text(
                          'إذا التقطتها يدوياً تراجعها الإدارة قبل تفعيل حسابك.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white54, fontSize: 12),
                        ),
                      ],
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
