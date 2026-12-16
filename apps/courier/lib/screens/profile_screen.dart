import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

/// Courier settings: account details. The photo is the selfie taken at
/// signup and can't be changed here.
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
              const SizedBox(height: 8),
              const Text(
                'صورتك هي الصورة التي التقطتها عند التسجيل. لتغييرها تواصل مع الإدارة.',
                textAlign: TextAlign.center,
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
}
