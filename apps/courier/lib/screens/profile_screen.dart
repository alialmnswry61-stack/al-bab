import 'package:al_bab_core/al_bab_core.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Courier settings: profile photo and account details.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, required this.courierId});
  final String courierId;

  Future<void> _changePhoto(BuildContext context, ImageSource source) async {
    final x = await ImagePicker().pickImage(
      source: source,
      imageQuality: 75,
      maxWidth: 800,
      preferredCameraDevice: CameraDevice.front,
    );
    if (x == null || !context.mounted) return;
    await runWithFeedback(context, () async {
      final path = await uploadImage(await x.readAsBytes(), 'profile');
      await AlBabApi.instance.rpc('set_courier_photo', {'p_path': path});
    }, success: 'تم تغيير صورتك');
  }

  void _choose(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera),
            title: const Text('التقاط صورة بالكاميرا'),
            onTap: () {
              Navigator.pop(c);
              _changePhoto(context, ImageSource.camera);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_library),
            title: const Text('اختيار من المعرض'),
            onTap: () {
              Navigator.pop(c);
              _changePhoto(context, ImageSource.gallery);
            },
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: StreamBuilder<Courier?>(
        stream: AlBabApi.instance.courier(courierId),
        builder: (context, snap) {
          final c = snap.data;
          if (c == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Center(
                child: GestureDetector(
                  onTap: () => _choose(context),
                  child: Stack(
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: theme.colorScheme.primary,
                            width: 4,
                          ),
                        ),
                        child: ClipOval(
                          child: SizedBox(
                            width: 140,
                            height: 140,
                            child: c.avatarPath == null
                                ? const Icon(Icons.person, size: 90)
                                : StorageImage(
                                    c.avatarPath,
                                    key: ValueKey(c.avatarPath),
                                    height: 140,
                                  ),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 4,
                        right: 4,
                        child: CircleAvatar(
                          radius: 22,
                          backgroundColor: theme.colorScheme.primary,
                          child: Icon(
                            Icons.photo_camera,
                            color: theme.colorScheme.onPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: TextButton.icon(
                  onPressed: () => _choose(context),
                  icon: const Icon(Icons.edit),
                  label: const Text('تغيير الصورة الشخصية'),
                ),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.person),
                title: const Text('الاسم'),
                subtitle: Text(c.name),
              ),
              ListTile(
                leading: const Icon(Icons.phone),
                title: const Text('رقم الهاتف'),
                subtitle: Text(c.phone, textDirection: TextDirection.ltr),
              ),
              ListTile(
                leading: const Icon(Icons.verified_user),
                title: const Text('حالة الحساب'),
                subtitle: Text(accountStatusLabel(c.status)),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'لتغيير الاسم أو رقم الهاتف تواصل مع الإدارة من "مساعدة".',
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
