import 'package:al_bab_core/al_bab_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:material_ui/material_ui.dart';

/// Today's numbers and a live map of online couriers and merchants.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final db = AlBabApi.instance.db;
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: StreamBuilder(
            stream: db
                .collection('orders')
                .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay))
                .snapshots(),
            builder: (context, snap) {
              final orders = snap.data?.docs.map(DeliveryOrder.fromDoc).toList() ?? const [];
              int count(OrderStatus s) => orders.where((o) => o.status == s).length;
              final delivered = count(OrderStatus.delivered);
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _Stat('طلبات اليوم', '${orders.length}'),
                  _Stat('قيد التنفيذ', '${orders.where((o) => o.isOpen).length}'),
                  _Stat('تم التوصيل', '$delivered'),
                  _Stat('مرفوضة / مرتجعة', '${count(OrderStatus.refused) + count(OrderStatus.returned)}'),
                  _Stat('بلا مندوب', '${count(OrderStatus.no_courier)}'),
                  StreamBuilder(
                    stream: db.collection('couriers').where('online', isEqualTo: true).snapshots(),
                    builder: (context, c) => _Stat('مناديب متصلون', '${c.data?.size ?? 0}'),
                  ),
                  StreamBuilder(
                    stream: db.collection('couriers').where('status', isEqualTo: 'pending').snapshots(),
                    builder: (context, c) => _Stat('مناديب بانتظار الموافقة', '${c.data?.size ?? 0}'),
                  ),
                ],
              );
            },
          ),
        ),
        const Expanded(child: _LiveMap()),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 170,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label),
              Text(value, style: Theme.of(context).textTheme.headlineMedium),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveMap extends StatelessWidget {
  const _LiveMap();

  @override
  Widget build(BuildContext context) {
    final db = AlBabApi.instance.db;
    return StreamBuilder(
      stream: db.collection('merchants').where('status', isEqualTo: 'active').snapshots(),
      builder: (context, m) => StreamBuilder(
        stream: db.collection('couriers').where('online', isEqualTo: true).snapshots(),
        builder: (context, c) {
          final merchants = m.data?.docs.map(Merchant.fromDoc).where((x) => x.location != null) ?? const [];
          final couriers = c.data?.docs.map(Courier.fromDoc).where((x) => x.location != null) ?? const [];
          return GoogleMap(
            initialCameraPosition: CameraPosition(target: toLatLng(baghdadCenter), zoom: 12),
            markers: {
              for (final x in merchants)
                Marker(
                  markerId: MarkerId('m_${x.id}'),
                  position: toLatLng(x.location!),
                  infoWindow: InfoWindow(title: x.name, snippet: x.categoryLabel),
                  icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
                ),
              for (final x in couriers)
                Marker(
                  markerId: MarkerId('c_${x.id}'),
                  position: toLatLng(x.location!),
                  infoWindow: InfoWindow(
                    title: x.name,
                    snippet: x.activeOrderId == null ? 'متاح' : 'في طلب',
                  ),
                  icon: BitmapDescriptor.defaultMarkerWithHue(
                    x.activeOrderId == null ? BitmapDescriptor.hueGreen : BitmapDescriptor.hueAzure,
                  ),
                ),
            },
          );
        },
      ),
    );
  }
}
