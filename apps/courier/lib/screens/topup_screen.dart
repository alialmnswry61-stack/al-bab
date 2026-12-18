import 'package:al_bab_core/al_bab_core.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Wallet top-up: choose Zain Cash or Qi Card, send the money to the shown
/// number, upload the transfer receipt; the administration then credits it.
class TopUpScreen extends StatefulWidget {
  const TopUpScreen({
    super.key,
    required this.courierId,
    this.vehicleType = 'bike',
  });
  final String courierId;
  final String vehicleType;

  @override
  State<TopUpScreen> createState() => _TopUpScreenState();
}

class _TopUpScreenState extends State<TopUpScreen> {
  String? _method;
  final _amount = TextEditingController();
  XFile? _receipt;
  bool _amountSet = false;
  late final _settings = AlBabApi.instance.settingsForVehicle(
    widget.vehicleType,
  );

  Future<void> _pick(ImageSource source) async {
    final x = await ImagePicker().pickImage(
      source: source,
      imageQuality: 75,
      maxWidth: 1600,
    );
    if (x != null) setState(() => _receipt = x);
  }

  Future<void> _submit(AppSettings settings) async {
    final amount = int.tryParse(_amount.text.replaceAll(RegExp(r'[^0-9]'), ''));
    if (amount == null || amount < settings.minTopUp) {
      _snack('أقل مبلغ للشحن ${formatIqd(settings.minTopUp)}');
      return;
    }
    if (_receipt == null) {
      _snack('ارفع صورة وصل الإرسال');
      return;
    }
    final ok = await runWithFeedback(context, () async {
      final path = await uploadImage(
        await _receipt!.readAsBytes(),
        'receipt',
        folder: 'topups',
      );
      await AlBabApi.instance.rpc('request_top_up', {
        'p_method': _method,
        'p_amount': amount,
        'p_receipt_path': path,
      });
    });
    if (!ok || !mounted) return;
    setState(() {
      _method = null;
      _receipt = null;
    });
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        icon: Icon(Icons.check_circle, color: Colors.green.shade700, size: 56),
        title: const Text('تم إرسال الوصل'),
        content: const Text(
          'سيتم شحن محفظتك بعد قليل بعد مراجعة الإدارة، وستصلك رسالة عند الشحن.',
          textAlign: TextAlign.center,
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(c),
            style: FilledButton.styleFrom(minimumSize: const Size(120, 44)),
            child: const Text('حسناً'),
          ),
        ],
      ),
    );
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('شحن المحفظة')),
      body: StreamBuilder<AppSettings>(
        stream: _settings,
        builder: (context, snap) {
          final s = snap.data ?? AppSettings.fromRow(null);
          if (!_amountSet && snap.hasData) {
            _amount.text = '${s.minTopUp}';
            _amountSet = true;
          }
          final number = _method == 'qi_card'
              ? s.qiCardNumber
              : s.zainCashNumber;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('1. اختر طريقة الدفع', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              _MethodCard(
                selected: _method == 'zain_cash',
                title: 'زين كاش',
                number: s.zainCashNumber,
                color: const Color(0xFF8E44AD),
                onTap: () => setState(() => _method = 'zain_cash'),
              ),
              _MethodCard(
                selected: _method == 'qi_card',
                title: 'كي كارد',
                number: s.qiCardNumber,
                color: const Color(0xFFE67E22),
                onTap: () => setState(() => _method = 'qi_card'),
              ),
              if (_method != null) ...[
                const SizedBox(height: 16),
                Card(
                  color: theme.colorScheme.secondaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      '2. أرسل المبلغ إلى الرقم $number عبر '
                      '${_method == 'qi_card' ? 'كي كارد' : 'زين كاش'}، '
                      'ثم ارفع صورة وصل الإرسال هنا.',
                      style: const TextStyle(height: 1.6),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _amount,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'المبلغ الذي أرسلته (دينار)',
                    helperText: 'أقل مبلغ ${formatIqd(s.minTopUp)}',
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '3. إرفاق وصل التحويل',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                _ReceiptBox(
                  receipt: _receipt,
                  onCamera: () => _pick(ImageSource.camera),
                  onGallery: () => _pick(ImageSource.gallery),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => _submit(s),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 54),
                    textStyle: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  icon: const Icon(Icons.send),
                  label: const Text('إرسال الوصل للإدارة'),
                ),
              ],
              const SizedBox(height: 24),
              Text('طلبات الشحن السابقة', style: theme.textTheme.titleMedium),
              StreamBuilder<List<TopUpRequest>>(
                stream: AlBabApi.instance.topUpRequests(widget.courierId),
                builder: (context, rs) {
                  final list = rs.data ?? const <TopUpRequest>[];
                  if (list.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('لا توجد طلبات'),
                    );
                  }
                  return Column(
                    children: [
                      for (final r in list)
                        ListTile(
                          leading: Icon(
                            switch (r.status) {
                              'approved' => Icons.check_circle,
                              'rejected' => Icons.cancel,
                              _ => Icons.hourglass_top,
                            },
                            color: switch (r.status) {
                              'approved' => Colors.green.shade700,
                              'rejected' => Colors.red.shade700,
                              _ => Colors.orange.shade700,
                            },
                          ),
                          title: Text(
                            '${formatIqd(r.amount)} • ${r.methodLabel}',
                          ),
                          subtitle: Text(
                            [
                              r.statusLabel,
                              formatDateTime(r.createdAt),
                              r.note,
                            ].where((x) => x.isNotEmpty).join(' • '),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MethodCard extends StatelessWidget {
  const _MethodCard({
    required this.selected,
    required this.title,
    required this.number,
    required this.color,
    required this.onTap,
  });
  final bool selected;
  final String title, number;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? color : Colors.transparent,
          width: 3,
        ),
      ),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: color,
          child: const Icon(Icons.account_balance_wallet, color: Colors.white),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(
          number,
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.right,
        ),
        trailing: IconButton(
          tooltip: 'نسخ الرقم',
          icon: const Icon(Icons.copy),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: number));
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('تم نسخ الرقم')));
          },
        ),
      ),
    );
  }
}

/// Big, obvious "attach receipt" area with a preview of the chosen photo.
class _ReceiptBox extends StatelessWidget {
  const _ReceiptBox({
    required this.receipt,
    required this.onCamera,
    required this.onGallery,
  });
  final XFile? receipt;
  final VoidCallback onCamera, onGallery;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.primary, width: 2),
      ),
      child: Column(
        children: [
          if (receipt == null) ...[
            Icon(Icons.attach_file, size: 48, color: scheme.primary),
            const Text(
              'بعد إرسال المبلغ، صوّر الوصل أو اختر لقطة الشاشة من المعرض',
              textAlign: TextAlign.center,
            ),
          ] else
            FutureBuilder(
              future: receipt!.readAsBytes(),
              builder: (context, snap) => snap.hasData
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(snap.data!, height: 180),
                    )
                  : const SizedBox(height: 180),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: onGallery,
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
                  icon: const Icon(Icons.photo_library),
                  label: Text(receipt == null ? 'إرفاق لقطة الشاشة' : 'تغيير'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: onCamera,
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
                  icon: const Icon(Icons.photo_camera),
                  label: const Text('تصوير الوصل'),
                ),
              ),
            ],
          ),
          if (receipt != null)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('✓ تم إرفاق الوصل'),
            ),
        ],
      ),
    );
  }
}
