import 'package:al_bab_core/al_bab_core.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Shop settings: change the name and the photo.
class ShopSettingsScreen extends StatefulWidget {
  const ShopSettingsScreen({super.key, required this.merchantId});
  final String merchantId;

  @override
  State<ShopSettingsScreen> createState() => _ShopSettingsScreenState();
}

class _ShopSettingsScreenState extends State<ShopSettingsScreen> {
  final _name = TextEditingController();
  bool _filled = false;

  Future<void> _changePhoto(ImageSource source) async {
    final x = await ImagePicker().pickImage(
      source: source,
      imageQuality: 75,
      maxWidth: 1000,
    );
    if (x == null || !mounted) return;
    await runWithFeedback(context, () async {
      final path = await uploadImage(await x.readAsBytes(), 'shop');
      await AlBabApi.instance.rpc('update_merchant_profile', {
        'p_photo_path': path,
      });
    }, success: 'تم تغيير صورة المحل');
  }

  Future<void> _saveName() => runWithFeedback(
    context,
    () => AlBabApi.instance.rpc('update_merchant_profile', {
      'p_name': _name.text.trim(),
    }),
    success: 'تم حفظ الاسم',
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات المحل')),
      body: StreamBuilder<Merchant?>(
        stream: AlBabApi.instance.merchant(widget.merchantId),
        builder: (context, snap) {
          final m = snap.data;
          if (m == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (!_filled) {
            _name.text = m.name;
            _filled = true;
          }
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Center(
                child: AlBabAvatar(m.photoPath, size: 140, icon: Icons.store),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _changePhoto(ImageSource.camera),
                      icon: const Icon(Icons.photo_camera),
                      label: const Text('كاميرا'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _changePhoto(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library),
                      label: const Text('المعرض'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'اسم المحل'),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _saveName,
                child: const Text('حفظ الاسم'),
              ),
              const SizedBox(height: 24),
              ListTile(
                leading: const Icon(Icons.phone),
                title: const Text('رقم الهاتف'),
                subtitle: Text(m.phone, textDirection: TextDirection.ltr),
              ),
              const EmailSettingTile(),
              const DeleteAccountTile(),
              ListTile(
                leading: const Icon(Icons.category),
                title: const Text('النوع'),
                subtitle: Text(m.categoryLabel),
              ),
              const Text(
                'لتغيير رقم الهاتف أو موقع المحل تواصل مع الدعم.',
                textAlign: TextAlign.center,
              ),
            ],
          );
        },
      ),
    );
  }
}
