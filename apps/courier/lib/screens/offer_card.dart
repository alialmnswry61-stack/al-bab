import 'dart:async';

import 'package:al_bab_core/al_bab_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../device.dart';

/// An incoming order with a countdown. It disappears when time runs out,
/// when the courier answers, or when another courier accepts first.
class OfferCard extends StatefulWidget {
  const OfferCard({super.key, required this.offer, this.me});
  final Offer offer;
  final LatLngPoint? me;

  @override
  State<OfferCard> createState() => _OfferCardState();
}

class _OfferCardState extends State<OfferCard> {
  late Timer _timer;
  late int _left;
  bool _hidden = false;

  int get _remaining =>
      widget.offer.expiresAt.difference(DateTime.now()).inSeconds.clamp(0, 99);

  @override
  void initState() {
    super.initState();
    _left = _remaining;
    HapticFeedback.heavyImpact();
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final r = _remaining;
      if (r != _left) {
        setState(() => _left = r);
        // Countdown sound: a beep every second, faster and sharper at the end.
        if (r > 0) Device.tone(r <= 3 ? 'urgent' : 'tick');
        if (r > 0 && r <= 3) Device.vibrate(150);
      }
      if (r == 0) {
        _timer.cancel();
        setState(() => _hidden = true);
      }
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  Future<void> _answer(bool accept) async {
    _timer.cancel();
    setState(() => _hidden = true);
    final api = AlBabApi.instance;
    if (accept) {
      // No loading dialog here: on success the home screen opens the order
      // (shop location) by itself as soon as it is assigned.
      final messenger = ScaffoldMessenger.of(context);
      try {
        await api.rpc('accept_offer', {'p_order': widget.offer.orderId});
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              widget.offer.isPersonal
                  ? 'تم قبول الطلب، توجّه إلى مكان الاستلام'
                  : 'تم قبول الطلب، توجّه إلى المحل',
            ),
          ),
        );
      } catch (e) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              e is AlBabException
                  ? e.message
                  : 'تعذر قبول الطلب، حاول مرة أخرى',
            ),
          ),
        );
      }
    } else {
      await api
          .rpc('reject_offer', {'p_order': widget.offer.orderId})
          .catchError((_) => null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_hidden) return const SizedBox.shrink();
    final o = widget.offer;
    final theme = Theme.of(context);
    final km = (widget.me != null && o.merchantLocation != null)
        ? distanceKm(widget.me!, o.merchantLocation!)
        : o.distanceToMerchantKm;
    return Card(
      margin: const EdgeInsets.all(12),
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    o.isPersonal
                        ? (o.service == 'passengers'
                              ? 'رحلة ركاب جديدة'
                              : 'طلب نقل شخصي جديد')
                        : o.orderCount > 1
                        ? '${o.orderCount} طلبات من ${o.merchantName}'
                        : 'طلب جديد من ${o.merchantName}',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                SizedBox(
                  width: 48,
                  height: 48,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CircularProgressIndicator(
                        value: _left / 10,
                        strokeWidth: 5,
                      ),
                      Text('$_left', style: theme.textTheme.titleLarge),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (o.isPersonal) ...[
              _row('المسافة إلى الاستلام', '${km.toStringAsFixed(1)} كم'),
              _row('من', o.pickupName),
              _row('إلى', o.zoneName),
              _row('الأجرة (نقداً عند التحميل)', formatIqd(o.deliveryFee)),
            ] else if (o.orderCount > 1) ...[
              _row('المسافة إلى المحل', '${km.toStringAsFixed(1)} كم'),
              if (o.vehicleType == 'car') _row('نوع الطلب', 'سيارة'),
              _row('عدد الطلبات', '${o.orderCount} طلبات'),
              _row('تدفع للمحل عن كلها', formatIqd(o.itemsPrice)),
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'توصلها بالتدريج، وعند كل زبون تحفظ موقعه فتُحسب أجرتك حسب بعده عن المحل.',
                ),
              ),
            ] else ...[
              _row('المسافة إلى المحل', '${km.toStringAsFixed(1)} كم'),
              if (o.vehicleType == 'car') _row('نوع الطلب', 'سيارة'),
              _row('التوصيل إلى', o.zoneName),
              _row('تدفع للمحل', formatIqd(o.itemsPrice)),
              _row('تستلم من الزبون', formatIqd(o.itemsPrice + o.deliveryFee)),
              _row('ربحك (أجرة التوصيل)', formatIqd(o.deliveryFee)),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: () => _answer(true),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.green.shade700,
                    ),
                    child: const Text('قبول'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _answer(false),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: const Text('رفض'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
      ],
    ),
  );
}
