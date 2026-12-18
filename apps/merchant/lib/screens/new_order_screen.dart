import 'package:al_bab_core/al_bab_core.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'order_screen.dart';

/// Merchant fills the order by hand, or attaches a photo of the receipt.
/// The shop first picks a bike or a car courier (a car costs more) and how
/// many orders the courier takes. One order: customer phone, area and the
/// full price are required. The full price is what the customer pays,
/// delivery fee included; the courier pays the shop that price minus the fee
/// in cash at pickup. Several orders: only what the courier pays the shop
/// for all of them; the courier saves each customer's place on arrival.
class NewOrderScreen extends StatefulWidget {
  const NewOrderScreen({super.key, required this.merchant});
  final Merchant merchant;

  @override
  State<NewOrderScreen> createState() => _NewOrderScreenState();
}

class _NewOrderScreenState extends State<NewOrderScreen> {
  final _form = GlobalKey<FormState>();
  final _phone = TextEditingController();
  final _price = TextEditingController();
  final _address = TextEditingController();
  final _notes = TextEditingController();
  Zone? _zone;
  String _vehicle = 'bike';
  int _count = 1;
  bool get _trip => _count > 1;

  int? get _total =>
      int.tryParse(_price.text.replaceAll(RegExp(r'[^0-9]'), ''));
  XFile? _receipt;

  Future<void> _pickReceipt(ImageSource source) async {
    final x = await ImagePicker().pickImage(
      source: source,
      imageQuality: 70,
      maxWidth: 1600,
    );
    if (x != null) setState(() => _receipt = x);
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate() || (!_trip && _zone == null)) return;
    String? orderId;
    final ok = await runWithFeedback(context, () async {
      String? receiptPath;
      if (_receipt != null) {
        receiptPath = await uploadImage(
          await _receipt!.readAsBytes(),
          'receipt',
          folder: 'receipts',
        );
      }
      orderId = await AlBabApi.instance.rpc<String>(
        'create_order',
        _trip
            ? {
                'p_zone_id': null,
                'p_customer_phone': null,
                'p_items_price': _total,
                'p_notes': _notes.text.trim(),
                'p_receipt_photo_path': receiptPath,
                'p_vehicle_type': _vehicle,
                'p_order_count': _count,
              }
            : {
                'p_zone_id': _zone!.id,
                'p_customer_phone': normalizeIraqiPhone(_phone.text),
                'p_items_price': 0,
                'p_total_price': _total,
                'p_customer_address': _address.text.trim(),
                'p_notes': _notes.text.trim(),
                'p_receipt_photo_path': receiptPath,
                'p_vehicle_type': _vehicle,
              },
      );
    }, success: 'تم إرسال الطلب للمناديب');
    if (ok && mounted && orderId != null) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => OrderScreen(orderId: orderId!)),
      );
    }
  }

  String _zoneLabel(Zone z, AppSettings settings) {
    final here = widget.merchant.location;
    if (here == null || z.center == null) return z.name;
    final fee = settings.feeForVehicle(distanceKm(here, z.center!), _vehicle);
    return fee == null
        ? '${z.name} (خارج النطاق)'
        : '${z.name} • ${formatIqd(fee)}';
  }

  /// Searchable list of areas, nearest to the shop first.
  Future<Zone?> _pickZone(List<Zone> zones, AppSettings settings) {
    final here = widget.merchant.location;
    final sorted = [...zones];
    if (here != null) {
      double d(Zone z) =>
          z.center == null ? double.infinity : distanceKm(here, z.center!);
      sorted.sort((a, b) => d(a).compareTo(d(b)));
    }
    var query = '';
    return showModalBottomSheet<Zone>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) {
          final shown = sorted
              .where((z) => query.isEmpty || z.name.contains(query))
              .toList();
          return SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.85,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'ابحث عن الحي، مثل: الأمير أو كندة',
                    ),
                    onChanged: (v) => setSheet(() => query = v.trim()),
                  ),
                ),
                Expanded(
                  child: shown.isEmpty
                      ? const Center(child: Text('لا توجد منطقة بهذا الاسم'))
                      : ListView.builder(
                          itemCount: shown.length,
                          itemBuilder: (context, i) => ListTile(
                            leading: const Icon(Icons.place_outlined),
                            title: Text(_zoneLabel(shown[i], settings)),
                            onTap: () => Navigator.pop(context, shown[i]),
                          ),
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _line(String label, String value, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(
          value,
          style: TextStyle(fontWeight: bold ? FontWeight.bold : null),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final here = widget.merchant.location;
    return Scaffold(
      appBar: AppBar(title: const Text('طلب مندوب جديد')),
      body: StreamBuilder<AppSettings>(
        stream: AlBabApi.instance.settings(),
        builder: (context, settingsSnap) {
          final settings = settingsSnap.data ?? AppSettings.fromRow(null);
          final km = (_zone?.center != null && here != null)
              ? distanceKm(here, _zone!.center!)
              : null;
          final fee = km == null ? null : settings.feeForVehicle(km, _vehicle);
          return Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'نوع المندوب',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'bike',
                      icon: Icon(Icons.two_wheeler),
                      label: Text('دراجة'),
                    ),
                    ButtonSegment(
                      value: 'car',
                      icon: Icon(Icons.directions_car),
                      label: Text('سيارة'),
                    ),
                  ],
                  selected: {_vehicle},
                  onSelectionChanged: (v) => setState(() => _vehicle = v.first),
                ),
                if (_vehicle == 'car')
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'أجرة السيارة أكثر من الدراجة بـ ${formatIqd(settings.carExtraFee)} لكل طلب',
                    ),
                  ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'عدد الطلبات مع المندوب',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    IconButton.outlined(
                      onPressed: _count > 1
                          ? () => setState(() => _count--)
                          : null,
                      icon: const Icon(Icons.remove),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        '$_count',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                    IconButton.outlined(
                      onPressed: _count < 10
                          ? () => setState(() => _count++)
                          : null,
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
                if (_trip) ...[
                  const SizedBox(height: 8),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        'يستلم المندوب $_count طلبات مرة واحدة ويوصلها بالتدريج. '
                        'عند كل زبون يحفظ المندوب موقعه، وتُحسب أجرة كل زبون حسب بعده عن محلك'
                        '${_vehicle == 'car' ? ' (مع زيادة السيارة)' : ''}. '
                        'اكتب أرقام الزبائن وأسعارهم على الوصولات.',
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _price,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'المبلغ الذي يدفعه لك المندوب عن كل الطلبات',
                      helperText: 'مجموع أسعار الطلبات بدون أجرة التوصيل',
                    ),
                    validator: (v) =>
                        int.tryParse(
                              (v ?? '').replaceAll(RegExp(r'[^0-9]'), ''),
                            ) ==
                            null
                        ? 'اكتب المبلغ'
                        : null,
                  ),
                ],
                const SizedBox(height: 16),
                if (!_trip) ...[
                  StreamBuilder<List<Zone>>(
                    stream: AlBabApi.instance.zones(),
                    builder: (context, snap) => FormField<Zone>(
                      initialValue: _zone,
                      validator: (_) => _zone == null ? 'اختر المنطقة' : null,
                      builder: (field) => InkWell(
                        onTap: () async {
                          final z = await _pickZone(
                            snap.data ?? const <Zone>[],
                            settings,
                          );
                          if (z != null) {
                            setState(() => _zone = z);
                            field.didChange(z);
                          }
                        },
                        child: InputDecorator(
                          decoration: InputDecoration(
                            labelText: 'منطقة الزبون',
                            errorText: field.errorText,
                            suffixIcon: const Icon(Icons.search),
                          ),
                          child: Text(
                            _zone == null
                                ? 'اضغط لاختيار الحي أو المنطقة'
                                : _zone!.name,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_zone != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        fee == null
                            ? 'المنطقة خارج نطاق التوصيل'
                            : 'أجرة التوصيل: ${formatIqd(fee)}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(
                      labelText: 'رقم هاتف الزبون',
                    ),
                    validator: (v) => normalizeIraqiPhone(v ?? '') == null
                        ? 'رقم غير صحيح'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _price,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'السعر الكامل للزبون (شامل التوصيل)',
                      helperText:
                          'المبلغ الذي يدفعه الزبون كاملاً، مع أجرة التوصيل',
                    ),
                    validator: (v) {
                      final t = int.tryParse(
                        (v ?? '').replaceAll(RegExp(r'[^0-9]'), ''),
                      );
                      if (t == null) return 'اكتب السعر';
                      if (fee != null && t <= fee) {
                        return 'السعر يجب أن يكون أكبر من أجرة التوصيل';
                      }
                      return null;
                    },
                  ),
                  if (fee != null && (_total ?? 0) > fee)
                    Card(
                      margin: const EdgeInsets.only(top: 8),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _line('يدفع الزبون', formatIqd(_total!)),
                            _line('منها أجرة التوصيل', formatIqd(fee)),
                            _line(
                              'يدفع لك المندوب عند الاستلام',
                              formatIqd(_total! - fee),
                              bold: true,
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _address,
                    decoration: const InputDecoration(
                      labelText: 'عنوان الزبون (اختياري)',
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _notes,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'ملاحظات / تفاصيل الطلب (اختياري)',
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'صورة الوصل أو الفاتورة (اختياري)',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickReceipt(ImageSource.camera),
                        icon: const Icon(Icons.photo_camera),
                        label: const Text('كاميرا'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickReceipt(ImageSource.gallery),
                        icon: const Icon(Icons.photo),
                        label: const Text('المعرض'),
                      ),
                    ),
                  ],
                ),
                if (_receipt != null)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('✓ تم إرفاق صورة الوصل'),
                  ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: (fee == null && !_trip) ? null : _submit,
                  child: Text(
                    _trip
                        ? 'اطلب ${vehicleLabelOf(_vehicle)} لـ $_count طلبات'
                        : 'اطلب ${vehicleLabelOf(_vehicle)}',
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
