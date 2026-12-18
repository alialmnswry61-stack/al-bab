import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

/// Business rules: commission, minimum top-up, offer timer, working hours,
/// fines and delivery fee bands.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AppSettings>(
      stream: AlBabApi.instance.settings(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return _SettingsForm(
          key: ValueKey(snap.data.hashCode),
          settings: snap.data!,
        );
      },
    );
  }
}

class _SettingsForm extends StatefulWidget {
  const _SettingsForm({super.key, required this.settings});
  final AppSettings settings;

  @override
  State<_SettingsForm> createState() => _SettingsFormState();
}

class _SettingsFormState extends State<_SettingsForm> {
  late final _fields = <String, (String, TextEditingController)>{
    'commission_per_order': (
      'عمولة كل طلب (دينار)',
      _c(widget.settings.commissionPerOrder),
    ),
    'min_top_up': ('أقل مبلغ شحن (دينار)', _c(widget.settings.minTopUp)),
    'offer_timeout_sec': (
      'مهلة قبول الطلب (ثانية)',
      _c(widget.settings.offerTimeoutSec),
    ),
    'min_daily_online_hours': (
      'أقل ساعات عمل يومياً',
      _c(widget.settings.minDailyOnlineHours),
    ),
    'warnings_before_fine': (
      'عدد الإنذارات الأسبوعية قبل الغرامة',
      _c(widget.settings.warningsBeforeFine),
    ),
    'fine_amount': ('مبلغ الغرامة (دينار)', _c(widget.settings.fineAmount)),
    'referral_points_per_invite': (
      'نقاط دعوة صديق (لكل مندوب مدعو يُفعَّل)',
      _c(widget.settings.referralPointsPerInvite),
    ),
    'referral_points_threshold': (
      'عدد النقاط المطلوب للمكافأة',
      _c(widget.settings.referralPointsThreshold),
    ),
    'referral_reward_amount': (
      'مبلغ المكافأة في المحفظة (دينار)',
      _c(widget.settings.referralRewardAmount),
    ),
    'dispatch_search_sec': (
      'مدة البحث عن مندوب قبل "لا يوجد مندوب" (ثانية)',
      _c(widget.settings.dispatchSearchSec),
    ),
    'badge_courier_orders': (
      'شارة المندوب المميز: عدد الطلبات المسلّمة خلال 30 يوماً',
      _c(widget.settings.badgeCourierOrders),
    ),
    'car_extra_fee': (
      'زيادة أجرة السيارة على الدراجة لكل طلب (دينار)',
      _c(widget.settings.carExtraFee),
    ),
    'badge_merchant_orders': (
      'شارة المحل المميز: عدد الطلبات المسلّمة خلال 30 يوماً',
      _c(widget.settings.badgeMerchantOrders),
    ),
  };
  late final _zain = TextEditingController(
    text: widget.settings.zainCashNumber,
  );
  late final _qi = TextEditingController(text: widget.settings.qiCardNumber);
  late final _hexKm = _c(widget.settings.dispatchHexKm);
  late bool _autoApprove = widget.settings.autoApprove;
  late bool _requireEmail = widget.settings.requireEmail;
  late final _bands = [
    for (final b in widget.settings.feeBands) (_c(b.maxKm), _c(b.fee)),
  ];

  static TextEditingController _c(num v) =>
      TextEditingController(text: v == v.toInt() ? '${v.toInt()}' : '$v');

  Future<void> _save() async {
    final data = <String, dynamic>{
      for (final e in _fields.entries)
        e.key: int.tryParse(e.value.$2.text.trim()) ?? -1,
      'zain_cash_number': _zain.text.trim(),
      'qi_card_number': _qi.text.trim(),
      'dispatch_hex_km': double.tryParse(_hexKm.text.trim()) ?? -1,
      'auto_approve': _autoApprove,
      'require_email': _requireEmail,
      'fee_bands': [
        for (final b in _bands)
          if (b.$1.text.trim().isNotEmpty)
            {
              'max_km': double.tryParse(b.$1.text.trim()) ?? 0,
              'fee': int.tryParse(b.$2.text.trim()) ?? 0,
            },
      ],
    };
    await runWithFeedback(
      context,
      () => AlBabApi.instance.rpc('update_settings', {'p': data}),
      success: 'تم الحفظ',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: SwitchListTile(
              value: _autoApprove,
              onChanged: (v) => setState(() => _autoApprove = v),
              title: const Text('تفعيل المناديب والمحلات الجدد تلقائياً'),
              subtitle: const Text(
                'بعد التدقيق التلقائي (أرقام البطاقات غير مكررة والصور غير مستخدمة)، '
                'ويصلك إشعار لتراجعهم لاحقاً. عند الإيقاف ينتظرون موافقتك.',
              ),
            ),
          ),
          Card(
            child: SwitchListTile(
              value: _requireEmail,
              onChanged: (v) => setState(() => _requireEmail = v),
              title: const Text('إلزام كل الحسابات بإضافة بريد إلكتروني'),
              subtitle: const Text(
                'يطلب التطبيق من كل مندوب ومحل ومدير إضافة بريده وتأكيده برمز '
                'يصل إلى Gmail قبل استخدام التطبيق. شغّله بعد ربط Gmail في Supabase.',
              ),
            ),
          ),
          const Card(child: EmailSettingTile()),
          const SizedBox(height: 12),
          for (final e in _fields.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                controller: e.$2,
                decoration: InputDecoration(labelText: e.$1),
              ),
            ),
          TextField(
            controller: _hexKm,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'مساحة البحث عن مندوب: سداسي حول المحل (كم)',
              helperText:
                  'يُعرض الطلب أولاً على أقرب المناديب ثم حلقة بعد حلقة حتى حافة السداسي',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _zain,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'رقم زين كاش لاستلام شحن المحافظ',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _qi,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'رقم كي كارد لاستلام شحن المحافظ',
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'أجرة التوصيل حسب بُعد المنطقة عن المحل',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          for (final b in _bands)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: b.$1,
                      decoration: const InputDecoration(labelText: 'حتى (كم)'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: b.$2,
                      decoration: const InputDecoration(
                        labelText: 'الأجرة (دينار)',
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => setState(() => _bands.remove(b)),
                    icon: const Icon(Icons.delete),
                  ),
                ],
              ),
            ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => setState(
                () => _bands.add((
                  TextEditingController(),
                  TextEditingController(),
                )),
              ),
              icon: const Icon(Icons.add),
              label: const Text('إضافة شريحة'),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: _save, child: const Text('حفظ الإعدادات')),
        ],
      ),
    );
  }
}
