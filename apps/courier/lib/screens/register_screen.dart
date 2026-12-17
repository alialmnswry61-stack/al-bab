import 'package:al_bab_core/al_bab_core.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:signature/signature.dart';

import 'doc_checker.dart';

/// Courier sign-up: name, vehicle (with its papers unless a bike), national
/// ID (both sides), residence card, selfie, then the pledge with a hand-drawn signature. [initial] pre-fills the form
/// when the admin asked the courier to correct their information.
class RegisterCourierScreen extends StatefulWidget {
  const RegisterCourierScreen({super.key, this.initial, this.onCancel});
  final Courier? initial;
  final VoidCallback? onCancel;

  @override
  State<RegisterCourierScreen> createState() => _RegisterCourierScreenState();
}

/// Must match courier_pledge() in supabase/schema.sql.
const courierPledge =
    'أتعهد بأن صاحب تطبيق QWK غير مسؤول قانونياً وعشائرياً '
    'عن أي حادث أتعرض له أثناء العمل، وأتحمل مسؤولية ذلك بالكامل.';

class _RegisterCourierScreenState extends State<RegisterCourierScreen> {
  int _step = 0;
  late final _name = TextEditingController(text: widget.initial?.name);
  final _referrer = TextEditingController();
  late final _nationalId = TextEditingController(
    text: widget.initial?.nationalIdNumber,
  );
  late final _residenceCard = TextEditingController(
    text: widget.initial?.residenceCardNumber,
  );
  final Map<String, Uint8List> _photos = {};

  /// Chosen vehicle (bike, car, stuta, kia) and its papers.
  late String? _vehicle = widget.initial?.vehicleType;
  late final _plate = TextEditingController(text: widget.initial?.vehiclePlate);
  late final _capacity = TextEditingController(
    text: widget.initial?.vehicleCapacity,
  );
  final Map<String, Uint8List> _vehiclePhotos = {};
  static const _vehicleDocs = {
    'drivingLicence': 'إجازة السوق',
    'vehicleRegistration': 'سنوية العجلة',
    'vehiclePhoto': 'صورة العجلة ويظهر فيها رقم اللوحة',
  };
  bool get _needsPapers => _vehicle != null && _vehicle != 'bike';

  Future<void> _takeVehicle(String key) async {
    final x = await ImagePicker().pickImage(
      source: ImageSource.camera,
      imageQuality: 85,
      maxWidth: 2000,
      preferredCameraDevice: CameraDevice.rear,
    );
    if (x == null) return;
    final bytes = await x.readAsBytes();
    setState(() => _vehiclePhotos[key] = bytes);
  }

  // Smart check results.
  final Map<String, CardCheck> _cardChecks = {};
  final Map<String, int> _cardFailures = {};
  bool _liveSelfie = false;
  bool _checking = false;

  /// The courier chose to continue although the card number wasn't read;
  /// the account then waits for the admin.
  bool _numberOverride = false;
  bool _pledgeAccepted = false;
  final _signature = SignatureController(
    penStrokeWidth: 3,
    exportBackgroundColor: Colors.white,
  );

  static const _docs = {
    'nationalIdFront': ('البطاقة الوطنية - الوجه الأمامي', ImageSource.camera),
    'nationalIdBack': ('البطاقة الوطنية - الوجه الخلفي', ImageSource.camera),
    'residenceCard': ('بطاقة السكن - الوجه الأمامي', ImageSource.camera),
    'residenceCardBack': ('بطاقة السكن - الوجه الخلفي', ImageSource.camera),
    'selfie': ('صورة شخصية حية (ابتسم ثم ارمش)', ImageSource.camera),
  };

  static const _cardKinds = {
    'nationalIdFront': CardKind.nationalFront,
    'nationalIdBack': CardKind.nationalBack,
    'residenceCard': CardKind.residence,
    'residenceCardBack': CardKind.residenceBack,
  };

  Future<void> _take(String key, ImageSource source) async {
    if (key == 'selfie') {
      final shot = await Navigator.push<LiveSelfieResult>(
        context,
        MaterialPageRoute(builder: (_) => const LiveSelfieScreen()),
      );
      if (shot != null) {
        setState(() {
          _photos[key] = shot.bytes;
          _liveSelfie = shot.live;
        });
      }
      return;
    }
    final x = await ImagePicker().pickImage(
      source: source,
      imageQuality: 85,
      maxWidth: 2000,
      preferredCameraDevice: CameraDevice.rear,
    );
    if (x == null) return;
    final bytes = await x.readAsBytes();
    setState(() => _checking = true);
    CardCheck? check;
    try {
      check = await checkCard(bytes, _cardKinds[key]!);
    } catch (_) {
      check = null; // the checker failed on this phone: the admin decides
    } finally {
      if (mounted) setState(() => _checking = false);
    }
    if (!mounted) return;
    if (check != null && !check.isCard) {
      final failures = (_cardFailures[key] ?? 0) + 1;
      _cardFailures[key] = failures;
      if (failures < 3) {
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('الصورة غير مقبولة'),
            content: Text(check!.reason),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('إعادة التصوير'),
              ),
            ],
          ),
        );
        return;
      }
      // After several tries keep the photo; the admin will review it.
      _snack('تم حفظ الصورة، وستراجعها الإدارة قبل تفعيل حسابك.');
    }
    setState(() {
      _photos[key] = bytes;
      if (check != null) _cardChecks[key] = check;
      _numberOverride = false;
    });
  }

  bool get _cardsOk =>
      _cardKinds.keys.every((k) => _cardChecks[k]?.isCard ?? false);

  Set<String> _numbersOf(List<String> keys) => {
    for (final k in keys) ...?_cardChecks[k]?.numbers,
  };

  bool get _nationalIdMatches {
    final typed = _nationalId.text.trim();
    return _numbersOf([
      'nationalIdFront',
      'nationalIdBack',
    ]).any((n) => n.contains(typed));
  }

  bool get _residenceMatches {
    final typed = _residenceCard.text.trim().replaceAll(RegExp(r'[\s\-]'), '');
    return _numbersOf([
      'residenceCard',
      'residenceCardBack',
    ]).any((n) => n.contains(typed));
  }

  Map<String, dynamic> get _docCheck => {
    'liveness': _liveSelfie,
    'cards_ok': _cardsOk,
    'nid_matches': _nationalIdMatches,
    'nid_read': _numbersOf([
      'nationalIdFront',
      'nationalIdBack',
    ]).any((n) => n.length >= 12),
    'rid_matches': _residenceMatches,
    'card_retries': _cardFailures,
    'checker': 'mlkit-1',
  };

  /// Before the pledge: the typed national number should be on the card.
  Future<bool> _confirmNumbers() async {
    if (_nationalIdMatches || _numberOverride) return true;
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('لم يتطابق الرقم الوطني'),
        content: Text(
          'لم نستطع قراءة الرقم ${_nationalId.text.trim()} من صور البطاقة '
          'الوطنية. تأكد أنك كتبت الرقم صحيحاً، أو أعد تصوير البطاقة بإضاءة '
          'جيدة وبدون لمعان.\n\nإذا تابعت بدون تطابق، يبقى حسابك بانتظار '
          'مراجعة الإدارة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('متابعة وانتظار المراجعة'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('تصحيح'),
          ),
        ],
      ),
    );
    if (go == true) _numberOverride = true;
    return go == true;
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _submit() async {
    if (!_pledgeAccepted) return _snack('يجب الموافقة على التعهد');
    if (_signature.isEmpty) return _snack('يجب التوقيع');
    final signature = await _signature.toPngBytes();
    if (signature == null || !mounted) return;
    await runWithFeedback(context, () async {
      final paths = <String, String>{};
      for (final e in _photos.entries) {
        paths[e.key] = await uploadImage(e.value, e.key);
      }
      final vehiclePaths = <String, String>{};
      if (_needsPapers) {
        for (final e in _vehiclePhotos.entries) {
          vehiclePaths[e.key] = await uploadImage(e.value, e.key);
        }
      }
      final signaturePath = await uploadImage(
        signature,
        'signature',
        contentType: 'image/png',
      );
      // Fingerprints of the card photos: the same photo can't be used for
      // two accounts.
      final hashes = [
        for (final k in [
          'nationalIdFront',
          'nationalIdBack',
          'residenceCard',
          'residenceCardBack',
        ])
          sha256.convert(_photos[k]!).toString(),
      ];
      await AlBabApi.instance.rpc('register_courier', {
        'p_name': _name.text.trim(),
        'p_national_id_front_path': paths['nationalIdFront'],
        'p_national_id_back_path': paths['nationalIdBack'],
        'p_residence_card_path': paths['residenceCard'],
        'p_residence_card_back_path': paths['residenceCardBack'],
        'p_selfie_path': paths['selfie'],
        'p_signature_path': signaturePath,
        'p_pledge_accepted': true,
        'p_referrer_phone': _referrer.text.trim(),
        'p_national_id_number': _nationalId.text.trim(),
        'p_residence_card_number': _residenceCard.text.trim(),
        'p_doc_hashes': hashes,
        'p_doc_check': _docCheck,
        'p_vehicle_type': _vehicle,
        'p_vehicle_plate': _plate.text.trim(),
        'p_vehicle_capacity': _capacity.text.trim(),
        'p_driving_licence_path': vehiclePaths['drivingLicence'],
        'p_vehicle_registration_path': vehiclePaths['vehicleRegistration'],
        'p_vehicle_photo_path': vehiclePaths['vehiclePhoto'],
      });
    });
  }

  Future<void> _next() async {
    if (_checking) return;
    if (_step == 0 &&
        _name.text.trim().split(' ').where((p) => p.isNotEmpty).length < 3) {
      return _snack('اكتب الاسم الثلاثي');
    }
    if (_step == 1) {
      if (_vehicle == null) return _snack('اختر نوع العجلة');
      if (_needsPapers) {
        if (_plate.text.trim().isEmpty) return _snack('اكتب رقم اللوحة');
        if (_vehicleDocs.keys.any((k) => _vehiclePhotos[k] == null)) {
          return _snack('صوّر إجازة السوق والسنوية والعجلة');
        }
      }
    }
    if (_step == 2) {
      if (_nationalId.text.trim().length != 12) {
        return _snack('رقم البطاقة الوطنية يتكون من 12 رقماً');
      }
      if (_residenceCard.text.trim().length < 4) {
        return _snack('اكتب رقم بطاقة السكن');
      }
      if (_photos.length < _docs.length) return _snack('أكمل كل الصور');
      if (!await _confirmNumbers()) return;
    }
    if (_step == 3) {
      _submit();
      return;
    }
    setState(() => _step++);
  }

  Widget _vehicleStep() => StreamBuilder<List<VehicleType>>(
    stream: AlBabApi.instance.vehicleTypes(),
    builder: (context, snap) {
      final types = snap.data;
      if (types == null) {
        return const Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('اختر العجلة التي تملكها. تصلك الطلبات المناسبة لها فقط.'),
          const SizedBox(height: 8),
          for (final v in types)
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: _vehicle == v.code ? qwkLime : Colors.transparent,
                  width: 3,
                ),
              ),
              child: ListTile(
                leading: Text(
                  vehicleEmoji[v.code] ?? '🚘',
                  style: const TextStyle(fontSize: 32),
                ),
                title: Text(
                  v.name,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  '${v.description}\n'
                  'العمولة ${formatIqd(v.commission)} لكل رحلة • '
                  'أقل تعبئة ${formatIqd(v.minTopUp)}',
                ),
                isThreeLine: true,
                trailing: _vehicle == v.code
                    ? const Icon(Icons.check_circle, color: Colors.green)
                    : null,
                onTap: () => setState(() => _vehicle = v.code),
              ),
            ),
          if (_needsPapers) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _plate,
              maxLength: 30,
              decoration: const InputDecoration(
                labelText: 'رقم اللوحة',
                hintText: 'مثال: نجف 12345',
                prefixIcon: Icon(Icons.pin),
              ),
            ),
            if (_vehicle == 'kia')
              TextField(
                controller: _capacity,
                maxLength: 30,
                decoration: const InputDecoration(
                  labelText: 'الحمولة',
                  hintText: 'مثال: 5 طن',
                  prefixIcon: Icon(Icons.scale),
                ),
              ),
            for (final e in _vehicleDocs.entries)
              Card(
                child: ListTile(
                  leading: _vehiclePhotos[e.key] == null
                      ? const Icon(Icons.photo_camera)
                      : Image.memory(
                          _vehiclePhotos[e.key]!,
                          width: 56,
                          height: 56,
                          fit: BoxFit.cover,
                        ),
                  title: Text(e.value),
                  trailing: _vehiclePhotos[e.key] == null
                      ? const Icon(Icons.chevron_left)
                      : const Icon(Icons.check_circle, color: Colors.green),
                  onTap: () => _takeVehicle(e.key),
                ),
              ),
          ],
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final phone =
        Supabase.instance.client.auth.currentUser?.userMetadata?['phone']
            as String? ??
        '';
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.initial == null ? 'تسجيل مندوب جديد' : 'تعديل معلوماتي',
        ),
        leading: widget.onCancel == null
            ? null
            : IconButton(
                onPressed: widget.onCancel,
                icon: const Icon(Icons.close),
              ),
        actions: [
          IconButton(onPressed: signOut, icon: const Icon(Icons.logout)),
        ],
      ),
      body: Stepper(
        currentStep: _step,
        onStepContinue: _next,
        onStepCancel: _step == 0 ? null : () => setState(() => _step--),
        controlsBuilder: (context, details) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Row(
            children: [
              FilledButton(
                onPressed: details.onStepContinue,
                style: FilledButton.styleFrom(minimumSize: const Size(140, 48)),
                child: Text(_step == 3 ? 'إرسال' : 'التالي'),
              ),
              if (details.onStepCancel != null)
                TextButton(
                  onPressed: details.onStepCancel,
                  child: const Text('رجوع'),
                ),
            ],
          ),
        ),
        steps: [
          Step(
            title: const Text('المعلومات'),
            isActive: _step >= 0,
            content: Column(
              children: [
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'الاسم الثلاثي'),
                ),
                const SizedBox(height: 8),
                ListTile(
                  leading: const Icon(Icons.phone),
                  title: const Text('رقم الهاتف'),
                  subtitle: Text(phone, textDirection: TextDirection.ltr),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _referrer,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'رقم صديقك الذي دعاك (اختياري)',
                    hintText: '07xxxxxxxxx',
                    prefixIcon: Icon(Icons.group_add),
                  ),
                ),
              ],
            ),
          ),
          Step(
            title: const Text('نوع العجلة'),
            isActive: _step >= 1,
            content: _vehicleStep(),
          ),
          Step(
            title: const Text('المستمسكات والصورة الشخصية'),
            isActive: _step >= 2,
            content: Column(
              children: [
                TextField(
                  controller: _nationalId,
                  keyboardType: TextInputType.number,
                  maxLength: 12,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'رقم البطاقة الوطنية (12 رقماً)',
                    prefixIcon: Icon(Icons.badge),
                  ),
                ),
                TextField(
                  controller: _residenceCard,
                  maxLength: 20,
                  decoration: const InputDecoration(
                    labelText: 'رقم بطاقة السكن',
                    prefixIcon: Icon(Icons.home_work),
                  ),
                ),
                const SizedBox(height: 4),
                for (final e in _docs.entries)
                  Card(
                    child: ListTile(
                      leading: _photos[e.key] == null
                          ? const Icon(Icons.photo_camera)
                          : Image.memory(
                              _photos[e.key]!,
                              width: 56,
                              height: 56,
                              fit: BoxFit.cover,
                            ),
                      title: Text(e.value.$1),
                      subtitle: _photos[e.key] == null
                          ? null
                          : Text(
                              e.key == 'selfie'
                                  ? 'تم التحقق أنك شخص حقيقي'
                                  : (_cardChecks[e.key]?.isCard ?? false)
                                  ? 'تم التحقق من البطاقة'
                                  : 'ستراجعها الإدارة',
                            ),
                      trailing: _photos[e.key] == null
                          ? const Icon(Icons.chevron_left)
                          : (e.key == 'selfie' ||
                                (_cardChecks[e.key]?.isCard ?? false))
                          ? const Icon(Icons.verified, color: Colors.green)
                          : const Icon(Icons.warning, color: Colors.orange),
                      onTap: _checking ? null : () => _take(e.key, e.value.$2),
                    ),
                  ),
                if (_checking)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Column(
                      children: [
                        LinearProgressIndicator(),
                        Text('جاري فحص الصورة...'),
                      ],
                    ),
                  ),
                const Text(
                  'اضغط لالتقاط الصورة بالكاميرا. الصور تُلتقط مباشرة ولا تُختار '
                  'من المعرض، والصورة الشخصية تبقى صورتك في التطبيق ولا تتغير.',
                ),
              ],
            ),
          ),
          Step(
            title: const Text('التعهد والتوقيع'),
            isActive: _step >= 3,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    border: Border.all(),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'أنا ${_name.text.trim().isEmpty ? '..........' : _name.text.trim()} $courierPledge',
                    style: const TextStyle(height: 1.6),
                  ),
                ),
                CheckboxListTile(
                  value: _pledgeAccepted,
                  onChanged: (v) =>
                      setState(() => _pledgeAccepted = v ?? false),
                  title: const Text('قرأت التعهد وأوافق عليه'),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
                const Text('وقّع داخل المربع:'),
                const SizedBox(height: 4),
                Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey),
                  ),
                  child: Signature(
                    controller: _signature,
                    height: 180,
                    backgroundColor: Colors.white,
                  ),
                ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: _signature.clear,
                    child: const Text('مسح التوقيع'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
