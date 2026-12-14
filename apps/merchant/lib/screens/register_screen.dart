import 'package:al_bab_core/al_bab_core.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Business name, type, location and photo. Phone comes from the login.
class RegisterMerchantScreen extends StatefulWidget {
  const RegisterMerchantScreen({super.key});

  @override
  State<RegisterMerchantScreen> createState() => _RegisterMerchantScreenState();
}

class _RegisterMerchantScreenState extends State<RegisterMerchantScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  String _category = 'restaurant';
  LatLngPoint? _location;
  XFile? _photo;

  Future<void> _pickLocation() async {
    final p = await Navigator.push<LatLngPoint>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            LocationPickerScreen(initial: _location, title: 'موقع النشاط'),
      ),
    );
    if (p != null) setState(() => _location = p);
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (_location == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('حدد موقع النشاط على الخريطة')),
      );
      return;
    }
    await runWithFeedback(context, () async {
      String? photoPath;
      if (_photo != null) {
        photoPath = await uploadImage(
          await _photo!.readAsBytes(),
          'merchant_photo',
        );
      }
      await AlBabApi.instance.rpc('register_merchant', {
        'p_name': _name.text.trim(),
        'p_category': _category,
        'p_address': _address.text.trim(),
        'p_lat': _location!.lat,
        'p_lng': _location!.lng,
        'p_photo_path': photoPath,
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('تسجيل النشاط التجاري'),
        actions: [
          IconButton(onPressed: signOut, icon: const Icon(Icons.logout)),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: GestureDetector(
                onTap: () async {
                  final x = await ImagePicker().pickImage(
                    source: ImageSource.gallery,
                    imageQuality: 70,
                    maxWidth: 1200,
                  );
                  if (x != null) setState(() => _photo = x);
                },
                child: CircleAvatar(
                  radius: 48,
                  child: _photo == null
                      ? const Icon(Icons.add_a_photo, size: 32)
                      : const Icon(Icons.check_circle, size: 40),
                ),
              ),
            ),
            const SizedBox(height: 4),
            const Text('صورة النشاط (اختياري)', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'اسم النشاط التجاري',
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'مطلوب' : null,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'نوع النشاط'),
              items: [
                for (final e in merchantCategories.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _category = v!),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _address,
              decoration: const InputDecoration(
                labelText: 'العنوان (المنطقة، أقرب نقطة دالة)',
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _pickLocation,
              icon: Icon(_location == null ? Icons.map : Icons.check),
              label: Text(
                _location == null
                    ? 'حدد الموقع على الخريطة'
                    : 'تم تحديد الموقع (اضغط للتعديل)',
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _submit,
              child: const Text('إرسال للمراجعة'),
            ),
          ],
        ),
      ),
    );
  }
}
