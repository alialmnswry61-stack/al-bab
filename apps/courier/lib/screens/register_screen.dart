import 'package:al_bab_core/al_bab_core.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:signature/signature.dart';

/// Courier sign-up: name, national ID (both sides), residence card, selfie,
/// then the pledge with a hand-drawn signature. [initial] pre-fills the form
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
  bool _pledgeAccepted = false;
  final _signature = SignatureController(
    penStrokeWidth: 3,
    exportBackgroundColor: Colors.white,
  );

  static const _docs = {
    'nationalIdFront': ('البطاقة الوطنية - الوجه الأمامي', ImageSource.camera),
    'nationalIdBack': ('البطاقة الوطنية - الوجه الخلفي', ImageSource.camera),
    'residenceCard': ('بطاقة السكن', ImageSource.camera),
    'selfie': ('صورة شخصية واضحة', ImageSource.camera),
  };

  Future<void> _take(String key, ImageSource source) async {
    final x = await ImagePicker().pickImage(
      source: source,
      imageQuality: 75,
      maxWidth: 1600,
      preferredCameraDevice: key == 'selfie'
          ? CameraDevice.front
          : CameraDevice.rear,
    );
    if (x != null) {
      final bytes = await x.readAsBytes();
      setState(() => _photos[key] = bytes);
    }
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
      final signaturePath = await uploadImage(
        signature,
        'signature',
        contentType: 'image/png',
      );
      // Fingerprints of the card photos: the same photo can't be used for
      // two accounts.
      final hashes = [
        for (final k in ['nationalIdFront', 'nationalIdBack', 'residenceCard'])
          sha256.convert(_photos[k]!).toString(),
      ];
      await AlBabApi.instance.rpc('register_courier', {
        'p_name': _name.text.trim(),
        'p_national_id_front_path': paths['nationalIdFront'],
        'p_national_id_back_path': paths['nationalIdBack'],
        'p_residence_card_path': paths['residenceCard'],
        'p_selfie_path': paths['selfie'],
        'p_signature_path': signaturePath,
        'p_pledge_accepted': true,
        'p_referrer_phone': _referrer.text.trim(),
        'p_national_id_number': _nationalId.text.trim(),
        'p_residence_card_number': _residenceCard.text.trim(),
        'p_doc_hashes': hashes,
      });
    });
  }

  void _next() {
    if (_step == 0 &&
        _name.text.trim().split(' ').where((p) => p.isNotEmpty).length < 3) {
      return _snack('اكتب الاسم الثلاثي');
    }
    if (_step == 1) {
      if (_nationalId.text.trim().length != 12) {
        return _snack('رقم البطاقة الوطنية يتكون من 12 رقماً');
      }
      if (_residenceCard.text.trim().length < 4) {
        return _snack('اكتب رقم بطاقة السكن');
      }
      if (_photos.length < _docs.length) return _snack('أكمل كل الصور');
    }
    if (_step == 2) {
      _submit();
      return;
    }
    setState(() => _step++);
  }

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
                child: Text(_step == 2 ? 'إرسال' : 'التالي'),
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
            title: const Text('المستمسكات والصورة الشخصية'),
            isActive: _step >= 1,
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
                      trailing: _photos[e.key] == null
                          ? const Icon(Icons.chevron_left)
                          : const Icon(Icons.check_circle, color: Colors.green),
                      onTap: () => _take(e.key, e.value.$2),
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
            isActive: _step >= 2,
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
