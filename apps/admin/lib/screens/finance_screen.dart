import 'package:al_bab_core/al_bab_core.dart';
import 'package:material_ui/material_ui.dart';

/// Money page: profit from each trip (the commission), wallet top-ups
/// received, fines, invite rewards paid, and the admin's own income and
/// expenses, for a chosen period.
class FinanceScreen extends StatefulWidget {
  const FinanceScreen({super.key});

  @override
  State<FinanceScreen> createState() => _FinanceScreenState();
}

enum _Period { today, week, month, all }

class _FinanceScreenState extends State<FinanceScreen> {
  _Period _period = _Period.month;
  int _reload = 0;

  (DateTime, DateTime) get _range {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final end = today.add(const Duration(days: 1));
    return switch (_period) {
      _Period.today => (today, end),
      // Work week starts on Saturday (as the hours rules do).
      _Period.week => (
        today.subtract(Duration(days: (today.weekday + 1) % 7)),
        end,
      ),
      _Period.month => (DateTime(now.year, now.month), end),
      _Period.all => (DateTime(2020), end),
    };
  }

  Future<Map<String, dynamic>> _summary() async {
    final (from, to) = _range;
    final r = await AlBabApi.instance
        .rpc<Map<String, dynamic>>('finance_summary', {
          'p_from': from.toUtc().toIso8601String(),
          'p_to': to.toUtc().toIso8601String(),
        });
    return r ?? const {};
  }

  Future<List<Map<String, dynamic>>> _trips() async {
    final (from, to) = _range;
    final rows = await AlBabApi.instance.db
        .from('orders')
        .select(
          'id, merchant_name, courier_name, zone_name, delivery_fee, '
          'commission, delivered_at',
        )
        .eq('status', 'delivered')
        .gte('delivered_at', from.toUtc().toIso8601String())
        .lt('delivered_at', to.toUtc().toIso8601String())
        .order('delivered_at', ascending: false)
        .limit(500);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Manual entries and wallet top-ups, newest first.
  Future<List<Map<String, dynamic>>> _ledger() async {
    final (from, to) = _range;
    final db = AlBabApi.instance.db;
    final entries = await db
        .from('finance_entries')
        .select()
        .gte('at', _day(from))
        .lt('at', _day(to.add(const Duration(days: 1))))
        .order('at', ascending: false)
        .limit(500);
    final topups = await db
        .from('wallet_transactions')
        .select('id, amount, method, note, created_at, couriers(name)')
        .eq('type', 'topup')
        .gte('created_at', from.toUtc().toIso8601String())
        .lt('created_at', to.toUtc().toIso8601String())
        .order('created_at', ascending: false)
        .limit(500);
    final out = <Map<String, dynamic>>[
      for (final e in entries)
        {
          ...e,
          'when': DateTime.tryParse('${e['at']}') ?? DateTime(2020),
          'manual': true,
        },
      for (final t in topups)
        {
          'id': t['id'],
          'kind': 'deposit',
          'amount': t['amount'],
          'category': 'شحن محفظة: ${(t['couriers'] as Map?)?['name'] ?? ''}',
          'note': t['note'] ?? '',
          'when':
              DateTime.tryParse('${t['created_at']}')?.toLocal() ??
              DateTime(2020),
          'manual': false,
        },
    ];
    out.sort(
      (a, b) => (b['when'] as DateTime).compareTo(a['when'] as DateTime),
    );
    return out;
  }

  static String _day(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _addEntry() async {
    final added = await showDialog<bool>(
      context: context,
      builder: (_) => const _EntryDialog(),
    );
    if (added == true) setState(() => _reload++);
  }

  Future<void> _deleteEntry(String id) async {
    final ok = await runWithFeedback(
      context,
      () => AlBabApi.instance.db.from('finance_entries').delete().eq('id', id),
      success: 'تم الحذف',
    );
    if (ok) setState(() => _reload++);
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الإدارة المالية'),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              onPressed: () => setState(() => _reload++),
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: const TabBar(
            labelColor: qwkLime,
            unselectedLabelColor: Colors.white70,
            indicatorColor: qwkLime,
            tabs: [
              Tab(text: 'ربح الرحلات'),
              Tab(text: 'الإيداعات والمصروفات'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _addEntry,
          icon: const Icon(Icons.add),
          label: const Text('إضافة إيراد أو مصروف'),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final (p, label) in const [
                    (_Period.today, 'اليوم'),
                    (_Period.week, 'هذا الأسبوع'),
                    (_Period.month, 'هذا الشهر'),
                    (_Period.all, 'الكل'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _period == p,
                      onSelected: (_) => setState(() => _period = p),
                    ),
                ],
              ),
            ),
            FutureBuilder<Map<String, dynamic>>(
              key: ValueKey('s$_period$_reload'),
              future: _summary(),
              builder: (context, snap) => _SummaryCards(
                data: snap.data,
                error: snap.hasError ? '${snap.error}' : null,
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  FutureBuilder<List<Map<String, dynamic>>>(
                    key: ValueKey('t$_period$_reload'),
                    future: _trips(),
                    builder: (context, snap) {
                      if (!snap.hasData) {
                        return snap.hasError
                            ? Center(child: Text('${snap.error}'))
                            : const Center(child: CircularProgressIndicator());
                      }
                      final rows = snap.data!;
                      if (rows.isEmpty) {
                        return const Center(
                          child: Text('لا توجد رحلات مكتملة في هذه الفترة'),
                        );
                      }
                      return ListView.separated(
                        padding: const EdgeInsets.only(bottom: 88),
                        itemCount: rows.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, i) {
                          final r = rows[i];
                          return ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: qwkPurple,
                              child: Icon(
                                Icons.delivery_dining,
                                color: qwkLime,
                              ),
                            ),
                            title: Text(
                              '${r['merchant_name']} ← ${r['zone_name']}',
                            ),
                            subtitle: Text(
                              '${r['courier_name'] ?? ''} • '
                              '${formatDateTime(DateTime.tryParse('${r['delivered_at']}')?.toLocal())}'
                              ' • أجرة التوصيل ${formatIqd(r['delivery_fee'] ?? 0)}',
                            ),
                            trailing: Text(
                              '+${formatIqd(r['commission'] ?? 0)}',
                              style: const TextStyle(
                                color: Colors.green,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                  FutureBuilder<List<Map<String, dynamic>>>(
                    key: ValueKey('l$_period$_reload'),
                    future: _ledger(),
                    builder: (context, snap) {
                      if (!snap.hasData) {
                        return snap.hasError
                            ? Center(child: Text('${snap.error}'))
                            : const Center(child: CircularProgressIndicator());
                      }
                      final rows = snap.data!;
                      if (rows.isEmpty) {
                        return const Center(
                          child: Text(
                            'لا توجد إيداعات أو مصروفات في هذه الفترة',
                          ),
                        );
                      }
                      return ListView.separated(
                        padding: const EdgeInsets.only(bottom: 88),
                        itemCount: rows.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, i) {
                          final r = rows[i];
                          final kind = r['kind'];
                          final (icon, color, sign, label) = switch (kind) {
                            'expense' => (
                              Icons.arrow_upward,
                              Colors.red,
                              '-',
                              'مصروف',
                            ),
                            'income' => (
                              Icons.arrow_downward,
                              Colors.green,
                              '+',
                              'إيراد',
                            ),
                            _ => (
                              Icons.account_balance_wallet,
                              qwkPurple,
                              '+',
                              'إيداع',
                            ),
                          };
                          final cat = '${r['category'] ?? ''}';
                          final note = '${r['note'] ?? ''}';
                          return ListTile(
                            leading: CircleAvatar(
                              backgroundColor: color.withValues(alpha: 0.12),
                              child: Icon(icon, color: color),
                            ),
                            title: Text(cat.isEmpty ? label : '$label: $cat'),
                            subtitle: Text(
                              [
                                if (note.isNotEmpty) note,
                                r['manual'] == true
                                    ? _day(r['when'] as DateTime)
                                    : formatDateTime(r['when'] as DateTime),
                              ].join(' • '),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '$sign${formatIqd(r['amount'] ?? 0)}',
                                  style: TextStyle(
                                    color: color,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                if (r['manual'] == true)
                                  IconButton(
                                    tooltip: 'حذف',
                                    onPressed: () => _deleteEntry('${r['id']}'),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryCards extends StatelessWidget {
  const _SummaryCards({required this.data, this.error});
  final Map<String, dynamic>? data;
  final String? error;

  @override
  Widget build(BuildContext context) {
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          'تعذر حساب الأرقام. شغّل ملف schema.sql في Supabase.\n$error',
          style: const TextStyle(color: Colors.red),
        ),
      );
    }
    final d = data;
    int v(String k) => (d?[k] as num?)?.toInt() ?? 0;
    String m(String k) => d == null ? '...' : formatIqd(v(k));
    final net = v('net_profit');
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          // Net profit, highlighted in the brand colours.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [qwkPurple, qwkPurpleLight],
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'صافي الربح',
                  style: TextStyle(color: Colors.white70),
                ),
                Text(
                  d == null ? '...' : formatIqd(net),
                  style: TextStyle(
                    color: net < 0 ? Colors.redAccent : qwkLime,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  'من ${v('trips')} رحلة مكتملة',
                  style: const TextStyle(color: Colors.white70),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _tile('ربح الرحلات (العمولات)', m('commissions'), Colors.green),
              _tile('الغرامات', m('fines'), Colors.green),
              _tile('إيرادات أخرى', m('income'), Colors.green),
              _tile('المصروفات', m('expenses'), Colors.red),
              _tile('مكافآت دعوة الأصدقاء', m('rewards'), Colors.red),
              _tile(
                'إيداعات المناديب (شحن المحافظ)',
                '${m('deposits')} (${v('deposit_count')})',
                qwkPurple,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tile(String label, String value, Color color) => SizedBox(
    width: 165,
    child: Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(color: color, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    ),
  );
}

class _EntryDialog extends StatefulWidget {
  const _EntryDialog();

  @override
  State<_EntryDialog> createState() => _EntryDialogState();
}

class _EntryDialogState extends State<_EntryDialog> {
  String _kind = 'expense';
  final _amount = TextEditingController();
  final _category = TextEditingController();
  final _note = TextEditingController();
  DateTime _day = DateTime.now();

  static const _suggestions = {
    'expense': ['إيجار', 'رواتب', 'إعلانات', 'إنترنت واشتراكات', 'أخرى'],
    'income': ['اشتراك محل', 'إعلان', 'أخرى'],
  };

  Future<void> _save() async {
    final amount = int.tryParse(_amount.text.trim());
    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('اكتب المبلغ بالدينار')));
      return;
    }
    final ok = await runWithFeedback(
      context,
      () => AlBabApi.instance.db.from('finance_entries').insert({
        'kind': _kind,
        'amount': amount,
        'category': _category.text.trim(),
        'note': _note.text.trim(),
        'at':
            '${_day.year}-${_day.month.toString().padLeft(2, '0')}-${_day.day.toString().padLeft(2, '0')}',
      }),
      success: 'تم الحفظ',
    );
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('إيراد أو مصروف جديد'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'expense', label: Text('مصروف')),
                ButtonSegment(value: 'income', label: Text('إيراد')),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() => _kind = s.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'المبلغ (دينار)'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _category,
              decoration: const InputDecoration(labelText: 'النوع'),
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final c in _suggestions[_kind]!)
                  ActionChip(
                    label: Text(c),
                    onPressed: () => setState(() => _category.text = c),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'ملاحظة'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _day,
                  firstDate: DateTime(2024),
                  lastDate: DateTime.now().add(const Duration(days: 1)),
                );
                if (d != null) setState(() => _day = d);
              },
              icon: const Icon(Icons.event),
              label: Text('التاريخ: ${_day.year}/${_day.month}/${_day.day}'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('إلغاء'),
        ),
        // Not full width: the theme's FilledButton is full width.
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(96, 44)),
          onPressed: _save,
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}
