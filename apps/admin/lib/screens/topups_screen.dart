import 'package:al_bab_core/al_bab_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'couriers_screen.dart';

/// Couriers' wallet top-up requests with their transfer receipts.
class TopUpsScreen extends StatelessWidget {
  const TopUpsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = AlBabApi.instance;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('طلبات شحن المحفظة'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'بانتظار المراجعة'),
              Tab(text: 'تمت مراجعتها'),
            ],
          ),
        ),
        body: StreamBuilder<List<Courier>>(
          stream: api.couriers(),
          builder: (context, cSnap) => StreamBuilder<List<TopUpRequest>>(
            stream: api.topUpRequests(),
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final couriers = {
                for (final c in cSnap.data ?? const <Courier>[]) c.id: c,
              };
              final all = [...snap.data!]
                ..sort(
                  (a, b) => (b.createdAt ?? DateTime(0)).compareTo(
                    a.createdAt ?? DateTime(0),
                  ),
                );
              Widget list(List<TopUpRequest> items) => items.isEmpty
                  ? const Center(child: Text('لا يوجد'))
                  : ListView(
                      padding: const EdgeInsets.all(12),
                      children: [
                        for (final r in items)
                          _RequestCard(
                            request: r,
                            courier: couriers[r.courierId],
                          ),
                      ],
                    );
              return TabBarView(
                children: [
                  list(all.where((r) => r.pending).toList()),
                  list(all.where((r) => !r.pending).toList()),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.request, this.courier});
  final TopUpRequest request;
  final Courier? courier;

  Future<void> _approve(BuildContext context) async {
    final amount = TextEditingController(text: '${request.amount}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('شحن المحفظة'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'تأكد من وصول المبلغ قبل الشحن. يمكنك تعديل المبلغ إذا كان الواصل مختلفاً.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: amount,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'المبلغ الواصل (دينار)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
            child: const Text('شحن'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await runWithFeedback(
        context,
        () => AlBabApi.instance.rpc('review_top_up', {
          'p_id': request.id,
          'p_approve': true,
          'p_amount': int.tryParse(amount.text),
        }),
        success: 'تم شحن المحفظة',
      );
    }
  }

  Future<void> _reject(BuildContext context) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('رفض طلب الشحن'),
        content: TextField(
          controller: note,
          decoration: const InputDecoration(
            labelText: 'السبب (يصل للمندوب)',
            hintText: 'مثلاً: المبلغ لم يصل',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
            child: const Text('رفض'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await runWithFeedback(
        context,
        () => AlBabApi.instance.rpc('review_top_up', {
          'p_id': request.id,
          'p_approve': false,
          'p_note': note.text.trim(),
        }),
        success: 'تم الرفض وأُبلغ المندوب',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = request;
    final c = courier;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: AlBabAvatar(c?.avatarPath),
              title: Text(c?.name ?? 'مندوب'),
              subtitle: Text(
                '${r.methodLabel} • ${formatDateTime(r.createdAt)}'
                '${c == null ? '' : ' • الرصيد ${formatIqd(c.balance)}'}',
              ),
              trailing: Text(
                formatIqd(r.amount),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              onTap: c == null
                  ? null
                  : () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CourierDetailScreen(id: c.id),
                      ),
                    ),
            ),
            const Text('وصل الإرسال (اضغط للتكبير):'),
            StorageImage(r.receiptPath, height: 220),
            const SizedBox(height: 8),
            if (r.pending)
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _approve(context),
                      icon: const Icon(Icons.check),
                      label: const Text('شحن'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _reject(context),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                      icon: const Icon(Icons.close),
                      label: const Text('رفض'),
                    ),
                  ),
                ],
              )
            else
              Text(
                '${r.statusLabel}${r.note.isEmpty ? '' : ' • ${r.note}'}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: r.status == 'approved'
                      ? Colors.green.shade700
                      : Colors.red.shade700,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
