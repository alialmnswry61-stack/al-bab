import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

import 'doc_checker.dart';

/// Courier settings: account details. A new photo is a live selfie that the
/// admin approves before it replaces the current one.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, required this.courierId});
  final String courierId;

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
                child: Container(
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
              ),
              if (c.featured) ...[
                const SizedBox(height: 8),
                const Center(child: FeaturedBadge(label: 'مندوب مميز')),
              ],
              const SizedBox(height: 8),
              if (c.pendingPhotoPath != null)
                const Text(
                  'أرسلت صورة جديدة، وهي بانتظار موافقة الإدارة.',
                  textAlign: TextAlign.center,
                )
              else
                Center(
                  child: OutlinedButton.icon(
                    onPressed: () => _changePhoto(context),
                    icon: const Icon(Icons.camera_alt),
                    label: const Text('تغيير الصورة'),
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
              const EmailSettingTile(),
              const DeleteAccountTile(),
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

  Future<void> _changePhoto(BuildContext context) async {
    final shot = await Navigator.push<LiveSelfieResult>(
      context,
      MaterialPageRoute(builder: (_) => const LiveSelfieScreen()),
    );
    if (shot == null || !context.mounted) return;
    await runWithFeedback(context, () async {
      final path = await uploadImage(shot.bytes, 'photo');
      await AlBabApi.instance.rpc('request_photo_change', {'p_path': path});
    }, success: 'أرسلنا صورتك للإدارة، وستظهر بعد الموافقة');
  }
}
