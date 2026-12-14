import 'package:al_bab_core/al_bab_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// "Invite a friend": the courier's phone number is the invite code. The
/// friend types it when signing up, and the admin sees who invited them.
class InviteScreen extends StatefulWidget {
  const InviteScreen({super.key, required this.courier});
  final Courier courier;

  @override
  State<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends State<InviteScreen> {
  late final Future<List<Invite>> _invites = AlBabApi.instance.myInvites();

  /// +9647801234567 -> 07801234567, the way people write numbers in Iraq.
  String get _code {
    final p = widget.courier.phone;
    return p.startsWith('+964') ? '0${p.substring(4)}' : p;
  }

  String get _message {
    final link = courierAppDownloadUrl.isEmpty
        ? ''
        : '\nحمّل التطبيق من هنا: $courierAppDownloadUrl';
    return 'اشتغل وياي مندوب توصيل في تطبيق علباب 🛵\n'
        'عند التسجيل اكتب رقمي في خانة "رقم صديقك الذي دعاك": $_code'
        '$link';
  }

  Future<void> _shareWhatsApp() async {
    if (!await shareOnWhatsApp(_message)) {
      await _copy();
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _message));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('تم نسخ رسالة الدعوة')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('دعوة صديق')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Icon(Icons.group_add, size: 64),
          const SizedBox(height: 12),
          const Text(
            'ادعُ صديقك ليعمل مندوباً معنا. عند تسجيله يكتب رقمك، '
            'فيظهر عند الإدارة أنه مدعو من طرفك.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          StreamBuilder<AppSettings>(
            stream: AlBabApi.instance.settings(),
            builder: (context, settingsSnap) => StreamBuilder<Courier?>(
              stream: AlBabApi.instance.courier(widget.courier.id),
              builder: (context, courierSnap) {
                final s = settingsSnap.data ?? AppSettings.fromRow(null);
                final points =
                    (courierSnap.data ?? widget.courier).referralPoints;
                return Card(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  child: ListTile(
                    leading: const Icon(Icons.stars),
                    title: Text(
                      'نقاطك: $points من ${s.referralPointsThreshold}',
                    ),
                    subtitle: Text(
                      'كل صديق تفعّله الإدارة = ${s.referralPointsPerInvite} نقطة. '
                      'كل ${s.referralPointsThreshold} نقاط تتحول تلقائياً إلى '
                      '${formatIqd(s.referralRewardAmount)} في محفظتك.',
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              title: const Text('رمز الدعوة (رقمك)'),
              subtitle: Text(
                _code,
                textDirection: TextDirection.ltr,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              trailing: IconButton(
                tooltip: 'نسخ',
                icon: const Icon(Icons.copy),
                onPressed: _copy,
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _shareWhatsApp,
            icon: const Icon(Icons.share),
            label: const Text('إرسال الدعوة عبر واتساب'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _copy,
            icon: const Icon(Icons.copy),
            label: const Text('نسخ رسالة الدعوة'),
          ),
          const SizedBox(height: 24),
          Text(
            'أصدقاؤك المدعوون',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          FutureBuilder<List<Invite>>(
            future: _invites,
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final list = snap.data!;
              if (list.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('لم يسجّل أحد برقمك بعد'),
                );
              }
              return Column(
                children: [
                  for (final i in list)
                    ListTile(
                      leading: const Icon(Icons.person),
                      title: Text(i.name),
                      trailing: Text(accountStatusLabel(i.status)),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
