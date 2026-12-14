import 'package:cloud_firestore/cloud_firestore.dart';

class LatLngPoint {
  const LatLngPoint(this.lat, this.lng);
  final double lat;
  final double lng;

  static LatLngPoint? fromMap(Object? v) {
    if (v is! Map) return null;
    return LatLngPoint((v['lat'] as num).toDouble(), (v['lng'] as num).toDouble());
  }

  Map<String, double> toMap() => {'lat': lat, 'lng': lng};
}

DateTime? _ts(Object? v) => v is Timestamp ? v.toDate() : null;

enum AccountStatus { pending, active, suspended, rejected }

AccountStatus _status(Object? v) =>
    AccountStatus.values.firstWhere((s) => s.name == v, orElse: () => AccountStatus.pending);

String accountStatusLabel(AccountStatus s) => switch (s) {
      AccountStatus.pending => 'قيد المراجعة',
      AccountStatus.active => 'مفعّل',
      AccountStatus.suspended => 'موقوف',
      AccountStatus.rejected => 'مرفوض',
    };

const merchantCategories = {
  'restaurant': 'مطعم',
  'boutique': 'بوتيك',
  'stationery': 'قرطاسية',
  'pharmacy': 'صيدلية',
  'market': 'ماركت',
  'other': 'أخرى',
};

class Merchant {
  Merchant.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc)
      : id = doc.id,
        name = doc.data()?['name'] ?? '',
        category = doc.data()?['category'] ?? 'other',
        phone = doc.data()?['phone'] ?? '',
        address = doc.data()?['address'] ?? '',
        location = LatLngPoint.fromMap(doc.data()?['location']),
        photoPath = doc.data()?['photoPath'],
        status = _status(doc.data()?['status']),
        createdAt = _ts(doc.data()?['createdAt']);

  final String id, name, category, phone, address;
  final LatLngPoint? location;
  final String? photoPath;
  final AccountStatus status;
  final DateTime? createdAt;

  String get categoryLabel => merchantCategories[category] ?? category;
}

class Courier {
  Courier.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc)
      : id = doc.id,
        name = doc.data()?['name'] ?? '',
        phone = doc.data()?['phone'] ?? '',
        status = _status(doc.data()?['status']),
        balance = (doc.data()?['balance'] as num?)?.toInt() ?? 0,
        online = doc.data()?['online'] == true,
        location = LatLngPoint.fromMap(doc.data()?['location']),
        lastSeenAt = _ts(doc.data()?['lastSeenAt']),
        activeOrderId = doc.data()?['activeOrderId'],
        weeklyWarnings = (doc.data()?['warnings']?['count'] as num?)?.toInt() ?? 0,
        nationalIdFrontPath = doc.data()?['nationalIdFrontPath'],
        nationalIdBackPath = doc.data()?['nationalIdBackPath'],
        residenceCardPath = doc.data()?['residenceCardPath'],
        selfiePath = doc.data()?['selfiePath'],
        signaturePath = doc.data()?['signaturePath'],
        pledgeText = doc.data()?['pledgeText'] ?? '',
        pledgeSignedAt = _ts(doc.data()?['pledgeSignedAt']),
        createdAt = _ts(doc.data()?['createdAt']);

  final String id, name, phone, pledgeText;
  final AccountStatus status;
  final int balance, weeklyWarnings;
  final bool online;
  final LatLngPoint? location;
  final DateTime? lastSeenAt, pledgeSignedAt, createdAt;
  final String? activeOrderId;
  final String? nationalIdFrontPath, nationalIdBackPath, residenceCardPath, selfiePath, signaturePath;
}

// Names match the strings stored in Firestore.
// ignore: constant_identifier_names
enum OrderStatus { searching, no_courier, accepted, picked_up, delivered, refused, returned, cancelled }

String orderStatusLabel(OrderStatus s) => switch (s) {
      OrderStatus.searching => 'جاري البحث عن مندوب',
      OrderStatus.no_courier => 'لا يوجد مندوب متاح',
      OrderStatus.accepted => 'المندوب في الطريق للاستلام',
      OrderStatus.picked_up => 'المندوب في الطريق للزبون',
      OrderStatus.delivered => 'تم التوصيل',
      OrderStatus.refused => 'رفضه الزبون، في الطريق للإرجاع',
      OrderStatus.returned => 'تم الإرجاع',
      OrderStatus.cancelled => 'ملغي',
    };

class DeliveryOrder {
  DeliveryOrder.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc)
      : id = doc.id,
        merchantId = doc.data()?['merchantId'] ?? '',
        merchantName = doc.data()?['merchantName'] ?? '',
        merchantPhone = doc.data()?['merchantPhone'] ?? '',
        merchantLocation = LatLngPoint.fromMap(doc.data()?['merchantLocation']),
        customerPhone = doc.data()?['customerPhone'] ?? '',
        customerAddress = doc.data()?['customerAddress'] ?? '',
        zoneName = doc.data()?['zoneName'] ?? '',
        zoneCenter = LatLngPoint.fromMap(doc.data()?['zoneCenter']),
        distanceKm = (doc.data()?['distanceKm'] as num?)?.toDouble() ?? 0,
        itemsPrice = (doc.data()?['itemsPrice'] as num?)?.toInt() ?? 0,
        deliveryFee = (doc.data()?['deliveryFee'] as num?)?.toInt() ?? 0,
        receiptPhotoPath = doc.data()?['receiptPhotoPath'],
        notes = doc.data()?['notes'] ?? '',
        status = OrderStatus.values.firstWhere((s) => s.name == doc.data()?['status'],
            orElse: () => OrderStatus.searching),
        courierId = doc.data()?['courierId'],
        courierName = doc.data()?['courierName'],
        courierPhone = doc.data()?['courierPhone'],
        refusalReason = doc.data()?['refusalReason'],
        createdAt = _ts(doc.data()?['createdAt']);

  final String id, merchantId, merchantName, merchantPhone, customerPhone, customerAddress, zoneName, notes;
  final LatLngPoint? merchantLocation, zoneCenter;
  final double distanceKm;
  final int itemsPrice, deliveryFee;
  final String? receiptPhotoPath, courierId, courierName, courierPhone, refusalReason;
  final OrderStatus status;
  final DateTime? createdAt;

  /// What the courier collects from the customer.
  int get totalForCustomer => itemsPrice + deliveryFee;

  bool get isOpen => const [
        OrderStatus.searching,
        OrderStatus.accepted,
        OrderStatus.picked_up,
        OrderStatus.refused,
      ].contains(status);
}

class Offer {
  Offer.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc)
      : id = doc.id,
        orderId = doc.data()?['orderId'] ?? '',
        merchantName = doc.data()?['merchantName'] ?? '',
        merchantLocation = LatLngPoint.fromMap(doc.data()?['merchantLocation']),
        zoneName = doc.data()?['zoneName'] ?? '',
        itemsPrice = (doc.data()?['itemsPrice'] as num?)?.toInt() ?? 0,
        deliveryFee = (doc.data()?['deliveryFee'] as num?)?.toInt() ?? 0,
        distanceToMerchantKm = (doc.data()?['distanceToMerchantKm'] as num?)?.toDouble() ?? 0,
        expiresAt = _ts(doc.data()?['expiresAt']) ?? DateTime.now();

  final String id, orderId, merchantName, zoneName;
  final LatLngPoint? merchantLocation;
  final int itemsPrice, deliveryFee;
  final double distanceToMerchantKm;
  final DateTime expiresAt;
}

class Zone {
  Zone.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc)
      : id = doc.id,
        name = doc.data()?['name'] ?? '',
        center = LatLngPoint.fromMap(doc.data()?['center']),
        active = doc.data()?['active'] != false;

  final String id, name;
  final LatLngPoint? center;
  final bool active;
}

String walletTypeLabel(String type) => switch (type) {
      'topup' => 'شحن',
      'commission' => 'عمولة طلب',
      'fine' => 'غرامة',
      'adjustment' => 'تعديل من الإدارة',
      _ => type,
    };

class WalletTx {
  WalletTx.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc)
      : id = doc.id,
        courierId = doc.data()?['courierId'] ?? '',
        type = doc.data()?['type'] ?? '',
        amount = (doc.data()?['amount'] as num?)?.toInt() ?? 0,
        balanceAfter = (doc.data()?['balanceAfter'] as num?)?.toInt() ?? 0,
        note = doc.data()?['note'] ?? '',
        orderId = doc.data()?['orderId'],
        createdAt = _ts(doc.data()?['createdAt']);

  final String id, courierId, type, note;
  final int amount, balanceAfter;
  final String? orderId;
  final DateTime? createdAt;
}

/// Business settings set by the admin (config/settings).
class AppSettings {
  AppSettings.fromMap(Map<String, dynamic>? m)
      : commissionPerOrder = (m?['commissionPerOrder'] as num?)?.toInt() ?? 250,
        minTopUp = (m?['minTopUp'] as num?)?.toInt() ?? 10000,
        offerTimeoutSec = (m?['offerTimeoutSec'] as num?)?.toInt() ?? 10,
        minDailyOnlineHours = (m?['minDailyOnlineHours'] as num?)?.toInt() ?? 6,
        warningsBeforeFine = (m?['warningsBeforeFine'] as num?)?.toInt() ?? 4,
        fineAmount = (m?['fineAmount'] as num?)?.toInt() ?? 1000,
        feeBands = ((m?['feeBands'] as List?) ??
                const [
                  {'maxKm': 3, 'fee': 2000},
                  {'maxKm': 6, 'fee': 3000},
                  {'maxKm': 10, 'fee': 4000},
                  {'maxKm': 15, 'fee': 5000},
                ])
            .map((b) => (maxKm: (b['maxKm'] as num).toDouble(), fee: (b['fee'] as num).toInt()))
            .toList();

  final int commissionPerOrder, minTopUp, offerTimeoutSec, minDailyOnlineHours, warningsBeforeFine, fineAmount;
  final List<({double maxKm, int fee})> feeBands;

  /// Same rule as the server: first band that covers the distance.
  int? feeFor(double km) {
    final sorted = [...feeBands]..sort((a, b) => a.maxKm.compareTo(b.maxKm));
    for (final b in sorted) {
      if (km <= b.maxKm) return b.fee;
    }
    return null;
  }
}
