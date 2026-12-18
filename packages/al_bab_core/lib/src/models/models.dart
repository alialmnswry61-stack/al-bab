// Order status names match the strings stored in the database.
// ignore_for_file: constant_identifier_names

typedef DbRow = Map<String, dynamic>;

class LatLngPoint {
  const LatLngPoint(this.lat, this.lng);
  final double lat;
  final double lng;

  static LatLngPoint? of(DbRow r, [String prefix = '']) {
    final lat = r['${prefix}lat'], lng = r['${prefix}lng'];
    if (lat == null || lng == null) return null;
    return LatLngPoint((lat as num).toDouble(), (lng as num).toDouble());
  }
}

DateTime? _ts(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toLocal() : null;
int _int(Object? v) => (v as num?)?.toInt() ?? 0;

/// needs_changes = the admin asked the account to correct its information.
enum AccountStatus { pending, active, suspended, rejected, needs_changes }

AccountStatus _status(Object? v) => AccountStatus.values.firstWhere(
  (s) => s.name == v,
  orElse: () => AccountStatus.pending,
);

/// A friend this courier invited.
class Invite {
  Invite.fromRow(DbRow r)
    : name = r['name'] ?? '',
      status = _status(r['status']),
      createdAt = _ts(r['created_at']);
  final String name;
  final AccountStatus status;
  final DateTime? createdAt;
}

String accountStatusLabel(AccountStatus s) => switch (s) {
  AccountStatus.pending => 'قيد المراجعة',
  AccountStatus.active => 'مفعّل',
  AccountStatus.suspended => 'موقوف',
  AccountStatus.rejected => 'مرفوض',
  AccountStatus.needs_changes => 'مطلوب تعديل',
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
  Merchant.fromRow(DbRow r)
    : id = r['id'],
      name = r['name'] ?? '',
      category = r['category'] ?? 'other',
      phone = r['phone'] ?? '',
      address = r['address'] ?? '',
      location = LatLngPoint.of(r),
      photoPath = r['photo_path'],
      status = _status(r['status']),
      statusNote = r['status_note'] ?? '',
      reviewed = r['reviewed'] != false,
      email = r['email'],
      deletionRequestedAt = _ts(r['deletion_requested_at']),
      featured = r['featured'] == true,
      accountType = r['account_type'] ?? 'business',
      createdAt = _ts(r['created_at']);

  /// business = a shop; personal = a person who asks for a courier.
  final String accountType;
  bool get isPersonal => accountType == 'personal';

  /// "Featured" badge: one of the most active shops of the last 30 days.
  final bool featured;

  /// The owner asked to delete the account.
  final DateTime? deletionRequestedAt;

  /// Verified email, if the owner added one.
  final String? email;

  /// The admin's note, for example what to correct.
  final String statusNote;

  /// False until the admin has looked at a new (or re-sent) signup.
  final bool reviewed;

  final String id, name, category, phone, address;
  final LatLngPoint? location;
  final String? photoPath;
  final AccountStatus status;
  final DateTime? createdAt;

  String get categoryLabel =>
      isPersonal ? 'حساب شخصي' : (merchantCategories[category] ?? category);
}

class Courier {
  Courier.fromRow(DbRow r)
    : id = r['id'],
      name = r['name'] ?? '',
      phone = r['phone'] ?? '',
      status = _status(r['status']),
      balance = _int(r['balance']),
      online = r['online'] == true,
      location = LatLngPoint.of(r),
      lastSeenAt = _ts(r['last_seen_at']),
      activeOrderId = r['active_order_id'],
      weeklyWarnings = _int(r['warnings_count']),
      nationalIdFrontPath = r['national_id_front_path'],
      nationalIdBackPath = r['national_id_back_path'],
      residenceCardPath = r['residence_card_path'],
      residenceCardBackPath = r['residence_card_back_path'],
      selfiePath = r['selfie_path'],
      signaturePath = r['signature_path'],
      pledgeText = r['pledge_text'] ?? '',
      pledgeSignedAt = _ts(r['pledge_signed_at']),
      createdAt = _ts(r['created_at']),
      referredBy = r['referred_by'],
      referrerName = r['referrer_name'],
      referrerPhone = r['referrer_phone'],
      referralPoints = _int(r['referral_points']),
      locationAt = _ts(r['location_at']),
      statusNote = r['status_note'] ?? '',
      reviewed = r['reviewed'] != false,
      nationalIdNumber = r['national_id_number'],
      residenceCardNumber = r['residence_card_number'],
      email = r['email'],
      deletionRequestedAt = _ts(r['deletion_requested_at']),
      docCheck = (r['doc_check'] as Map?)?.cast<String, dynamic>() ?? const {},
      photoPath = r['photo_path'],
      pendingPhotoPath = r['pending_photo_path'],
      pendingPhotoAt = _ts(r['pending_photo_at']),
      featured = r['featured'] == true,
      vehicleType = r['vehicle_type'] ?? 'bike',
      vehiclePlate = r['vehicle_plate'],
      vehicleCapacity = r['vehicle_capacity'],
      drivingLicencePath = r['driving_licence_path'],
      vehicleRegistrationPath = r['vehicle_registration_path'],
      vehiclePhotoPath = r['vehicle_photo_path'];

  /// bike, car, stuta or kia.
  final String vehicleType;

  /// Load of a Kia, e.g. "5 طن".
  final String? vehicleCapacity;
  bool get isCar => vehicleType == 'car';
  String get vehicleLabel => vehicleLabelOf(vehicleType);

  /// A car's papers (null for a bike).
  final String? vehiclePlate,
      drivingLicencePath,
      vehicleRegistrationPath,
      vehiclePhotoPath;

  /// A new live photo waiting for the admin's approval.
  final String? pendingPhotoPath;
  final DateTime? pendingPhotoAt;

  /// "Featured" badge: one of the most active couriers of the last 30 days.
  final bool featured;

  /// The owner asked to delete the account.
  final DateTime? deletionRequestedAt;

  /// Results of the smart document check made on the courier's phone.
  final Map<String, dynamic> docCheck;

  /// Verified email, if the courier added one.
  final String? email;

  /// The admin's note, for example what to correct.
  final String statusNote;

  /// False until the admin has looked at a new (or re-sent) signup.
  final bool reviewed;
  final String? nationalIdNumber, residenceCardNumber;

  /// Approved new photo (null = the signup selfie).
  final String? photoPath;
  String? get avatarPath => photoPath ?? selfiePath;

  /// When the live position was last sent.
  final DateTime? locationAt;

  /// Points from approved invited friends, not yet turned into balance.
  final int referralPoints;

  final String id, name, phone, pledgeText;

  /// The courier who invited this one ("invite a friend"), if any.
  final String? referredBy, referrerName, referrerPhone;
  final AccountStatus status;
  final int balance, weeklyWarnings;
  final bool online;
  final LatLngPoint? location;
  final DateTime? lastSeenAt, pledgeSignedAt, createdAt;
  final String? activeOrderId;
  final String? nationalIdFrontPath,
      nationalIdBackPath,
      residenceCardPath,
      residenceCardBackPath,
      selfiePath,
      signaturePath;
}

/// Arabic name of a vehicle type.
String vehicleLabelOf(String? v) => switch (v) {
  'car' => 'سيارة',
  'stuta' => 'ستوتة',
  'kia' => 'كيا حمل',
  _ => 'دراجة',
};

/// One customer of a trip with several orders.
class TripStop {
  TripStop.fromRow(DbRow r)
    : n = _int(r['n']),
      status = r['status'] ?? '',
      location = LatLngPoint.of(r),
      zoneName = r['zone_name'] ?? '',
      km = (r['km'] as num?)?.toDouble(),
      fee = _int(r['fee']),
      phone = r['phone'],
      reason = r['reason'],
      at = _ts(r['at']);

  final int n, fee;

  /// delivered, refused (on the way back to the shop) or returned.
  final String status;
  final LatLngPoint? location;
  final String zoneName;
  final double? km;
  final String? phone, reason;
  final DateTime? at;

  bool get delivered => status == 'delivered';
  String get statusLabel => switch (status) {
    'delivered' => 'تم التسليم',
    'refused' => 'رفضه الزبون',
    'returned' => 'أُرجع للمحل',
    _ => status,
  };
}

enum OrderStatus {
  searching,
  no_courier,
  accepted,
  picked_up,
  delivered,
  refused,
  returned,
  cancelled,
}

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
  DeliveryOrder.fromRow(DbRow r)
    : id = r['id'],
      merchantId = r['merchant_id'] ?? '',
      merchantName = r['merchant_name'] ?? '',
      merchantPhone = r['merchant_phone'] ?? '',
      merchantLocation = LatLngPoint.of(r, 'merchant_'),
      customerPhone = r['customer_phone'] ?? '',
      customerAddress = r['customer_address'] ?? '',
      zoneName = r['zone_name'] ?? '',
      zoneCenter = LatLngPoint.of(r, 'zone_'),
      distanceKm = (r['distance_km'] as num?)?.toDouble() ?? 0,
      itemsPrice = _int(r['items_price']),
      deliveryFee = _int(r['delivery_fee']),
      receiptPhotoPath = r['receipt_photo_path'],
      notes = r['notes'] ?? '',
      status = OrderStatus.values.firstWhere(
        (s) => s.name == r['status'],
        orElse: () => OrderStatus.searching,
      ),
      courierId = r['courier_id'],
      courierName = r['courier_name'],
      courierPhone = r['courier_phone'],
      refusalReason = r['refusal_reason'],
      commission = (r['commission'] as num?)?.toInt(),
      vehicleType = r['vehicle_type'] ?? 'bike',
      orderKind = r['order_kind'] ?? 'shop',
      service = r['service'] ?? 'goods',
      passengers = (r['passengers'] as num?)?.toInt(),
      pickupName = r['pickup_name'] ?? '',
      pickupAddress = r['pickup_address'] ?? '',
      orderCount = _int(r['order_count'] ?? 1),
      stops = [
        for (final s in (r['stops'] as List?) ?? const [])
          TripStop.fromRow(Map<String, dynamic>.from(s as Map)),
      ],
      createdAt = _ts(r['created_at']);

  /// Commission taken from the courier (sum of the trip's delivered orders).
  final int? commission;

  /// bike, car, stuta or kia, chosen by the shop or the person.
  final String vehicleType;

  /// shop = a shop's delivery; personal = "اطلب مندوب" from a person:
  /// merchant* is the person and the pickup point, zone* the drop-off, and
  /// [deliveryFee] the trip price paid in cash at loading.
  final String orderKind, service, pickupName, pickupAddress;
  final int? passengers;
  bool get isPersonal => orderKind == 'personal';
  String get vehicleLabel => vehicleLabelOf(vehicleType);

  /// How many orders the courier takes in this trip (1 = a normal order).
  final int orderCount;
  bool get isTrip => orderCount > 1;

  /// Customers of the trip handled so far, in order.
  final List<TripStop> stops;
  int get stopsLeft => orderCount - stops.length;
  int get deliveredCount => stops.where((s) => s.delivered).length;

  /// Short line for order lists: area and phone, or the trip's size.
  String get customerLabel => isTrip
      ? '$orderCount طلبات • $vehicleLabel'
      : '$zoneName • $customerPhone${vehicleType == 'car' ? ' • سيارة' : ''}';

  final String id,
      merchantId,
      merchantName,
      merchantPhone,
      customerPhone,
      customerAddress,
      zoneName,
      notes;
  final LatLngPoint? merchantLocation, zoneCenter;
  final double distanceKm;
  final int itemsPrice, deliveryFee;
  final String? receiptPhotoPath,
      courierId,
      courierName,
      courierPhone,
      refusalReason;
  final OrderStatus status;
  final DateTime? createdAt;

  /// What the courier collects from the customer.
  int get totalForCustomer => itemsPrice + deliveryFee;

  bool get isOpen => const [
    OrderStatus.searching,
    OrderStatus.no_courier,
    OrderStatus.accepted,
    OrderStatus.picked_up,
    OrderStatus.refused,
  ].contains(status);
}

class Offer {
  Offer.fromRow(DbRow r)
    : id = r['id'],
      orderId = r['order_id'],
      status = r['status'] ?? '',
      merchantName = r['merchant_name'] ?? '',
      merchantLocation = LatLngPoint.of(r, 'merchant_'),
      zoneName = r['zone_name'] ?? '',
      itemsPrice = _int(r['items_price']),
      deliveryFee = _int(r['delivery_fee']),
      distanceToMerchantKm =
          (r['distance_to_merchant_km'] as num?)?.toDouble() ?? 0,
      vehicleType = r['vehicle_type'] ?? 'bike',
      orderCount = _int(r['order_count'] ?? 1),
      orderKind = r['order_kind'] ?? 'shop',
      service = r['service'] ?? 'goods',
      pickupName = r['pickup_name'] ?? '',
      expiresAt = _ts(r['expires_at']) ?? DateTime.now();

  final String vehicleType;
  final int orderCount;
  final String orderKind, service, pickupName;
  bool get isPersonal => orderKind == 'personal';

  final String id, orderId, status, merchantName, zoneName;
  final LatLngPoint? merchantLocation;
  final int itemsPrice, deliveryFee;
  final double distanceToMerchantKm;
  final DateTime expiresAt;
}

class Zone {
  Zone.fromRow(DbRow r)
    : id = r['id'],
      name = r['name'] ?? '',
      center = LatLngPoint.of(r),
      active = r['active'] != false;

  final String id, name;
  final LatLngPoint? center;
  final bool active;

  @override
  bool operator ==(Object other) => other is Zone && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

String walletTypeLabel(String type) => switch (type) {
  'topup' => 'شحن',
  'commission' => 'عمولة طلب',
  'fine' => 'غرامة',
  'adjustment' => 'تعديل من الإدارة',
  'referral_bonus' => 'مكافأة دعوة الأصدقاء',
  _ => type,
};

class WalletTx {
  WalletTx.fromRow(DbRow r)
    : id = r['id'],
      courierId = r['courier_id'] ?? '',
      type = r['type'] ?? '',
      amount = _int(r['amount']),
      balanceAfter = _int(r['balance_after']),
      note = r['note'] ?? '',
      orderId = r['order_id'],
      createdAt = _ts(r['created_at']);

  final String id, courierId, type, note;
  final int amount, balanceAfter;
  final String? orderId;
  final DateTime? createdAt;
}

/// Business settings set by the admin (table `settings`).
class AppSettings {
  AppSettings.fromRow(DbRow? r)
    : raw = r ?? const {},
      commissionPerOrder = (r?['commission_per_order'] as num?)?.toInt() ?? 250,
      minTopUp = (r?['min_top_up'] as num?)?.toInt() ?? 10000,
      offerTimeoutSec = (r?['offer_timeout_sec'] as num?)?.toInt() ?? 10,
      minDailyOnlineHours =
          (r?['min_daily_online_hours'] as num?)?.toInt() ?? 6,
      warningsBeforeFine = (r?['warnings_before_fine'] as num?)?.toInt() ?? 4,
      fineAmount = (r?['fine_amount'] as num?)?.toInt() ?? 1000,
      referralPointsPerInvite =
          (r?['referral_points_per_invite'] as num?)?.toInt() ?? 5,
      referralPointsThreshold =
          (r?['referral_points_threshold'] as num?)?.toInt() ?? 50,
      referralRewardAmount =
          (r?['referral_reward_amount'] as num?)?.toInt() ?? 5000,
      badgeCourierOrders = (r?['badge_courier_orders'] as num?)?.toInt() ?? 40,
      badgeMerchantOrders =
          (r?['badge_merchant_orders'] as num?)?.toInt() ?? 40,
      dispatchHexKm = (r?['dispatch_hex_km'] as num?)?.toDouble() ?? 4,
      dispatchSearchSec = (r?['dispatch_search_sec'] as num?)?.toInt() ?? 90,
      zainCashNumber = r?['zain_cash_number'] ?? '07808799567',
      qiCardNumber = r?['qi_card_number'] ?? '07808799567',
      autoApprove = r?['auto_approve'] != false,
      requireEmail = r?['require_email'] == true,
      carExtraFee = (r?['car_extra_fee'] as num?)?.toInt() ?? 1000,
      personalEnabled = r?['personal_enabled'] == true,
      passengersEnabled = r?['passengers_enabled'] == true,
      feeBands =
          ((r?['fee_bands'] as List?) ??
                  const [
                    {'max_km': 3, 'fee': 2000},
                    {'max_km': 6, 'fee': 3000},
                    {'max_km': 10, 'fee': 4000},
                    {'max_km': 15, 'fee': 5000},
                  ])
              .map(
                (b) => (
                  maxKm: (b['max_km'] as num).toDouble(),
                  fee: (b['fee'] as num).toInt(),
                ),
              )
              .toList();

  final int commissionPerOrder,
      minTopUp,
      offerTimeoutSec,
      minDailyOnlineHours,
      warningsBeforeFine,
      fineAmount,
      referralPointsPerInvite,
      referralPointsThreshold,
      referralRewardAmount,
      badgeCourierOrders,
      badgeMerchantOrders,
      dispatchSearchSec;

  /// Size of the honeycomb search hexagon around the shop (km).
  final double dispatchHexKm;

  /// New couriers and shops are activated right after the automatic checks.
  final bool autoApprove;

  /// Every account must add a verified email before using the app.
  final bool requireEmail;

  /// A car order costs this much more than the same bike order.
  final int carExtraFee;

  /// Personal accounts and passenger trips (hidden until the admin
  /// switches them on).
  final bool personalEnabled, passengersEnabled;

  /// The settings row as read from the database.
  final DbRow raw;

  /// The same settings with the commission and smallest top-up of a stuta
  /// or Kia courier (bike and car follow the settings).
  AppSettings withVehicle(VehicleType? v) =>
      v == null || (v.code != 'stuta' && v.code != 'kia')
      ? this
      : AppSettings.fromRow({
          ...raw,
          'commission_per_order': v.commission,
          'min_top_up': v.minTopUp,
        });

  /// Numbers couriers send top-up money to.
  final String zainCashNumber, qiCardNumber;
  final List<({double maxKm, int fee})> feeBands;

  /// Same rule as the server: first band that covers the distance.
  int? feeFor(double km) {
    final sorted = [...feeBands]..sort((a, b) => a.maxKm.compareTo(b.maxKm));
    for (final b in sorted) {
      if (km <= b.maxKm) return b.fee;
    }
    return null;
  }

  /// Fee of one delivery with a bike or a car (same rule as order_fee).
  int? feeForVehicle(double km, String vehicle) {
    final f = feeFor(km);
    return f == null ? null : f + (vehicle == 'car' ? carExtraFee : 0);
  }
}

/// A message in an account's conversation with the administration.
class ChatMessage {
  ChatMessage.fromRow(DbRow r)
    : id = r['id'],
      userId = r['user_id'],
      sender = r['sender'] ?? 'system',
      body = r['body'] ?? '',
      readByUser = r['read_by_user'] == true,
      readByAdmin = r['read_by_admin'] == true,
      createdAt = _ts(r['created_at']);

  final String id, userId, sender, body;
  final bool readByUser, readByAdmin;
  final DateTime? createdAt;

  bool get fromUser => sender == 'user';
  bool get fromSystem => sender == 'system';
}

/// One point of a courier's route.
class TrailPoint {
  TrailPoint.fromRow(DbRow r)
    : point = LatLngPoint.of(r)!,
      orderId = r['order_id'],
      at = _ts(r['at']);
  final LatLngPoint point;
  final String? orderId;
  final DateTime? at;
}

/// A courier's request to top up the wallet, with the transfer receipt.
class TopUpRequest {
  TopUpRequest.fromRow(DbRow r)
    : id = r['id'],
      courierId = r['courier_id'],
      method = r['method'] ?? '',
      amount = _int(r['amount']),
      receiptPath = r['receipt_path'] ?? '',
      status = r['status'] ?? 'pending',
      note = r['note'] ?? '',
      createdAt = _ts(r['created_at']);

  final String id, courierId, method, receiptPath, status, note;
  final int amount;
  final DateTime? createdAt;

  bool get pending => status == 'pending';
  String get methodLabel => method == 'qi_card' ? 'كي كارد' : 'زين كاش';
  String get statusLabel => switch (status) {
    'approved' => 'تم الشحن',
    'rejected' => 'مرفوض',
    _ => 'قيد المراجعة',
  };
}

/// A vehicle couriers can work with (table `vehicle_types`). Stuta and Kia
/// stay hidden ([active] false) until the admin switches them on.
class VehicleType {
  VehicleType.fromRow(DbRow r)
    : code = r['code'],
      name = r['name'] ?? r['code'],
      commission = _int(r['commission']),
      minTopUp = _int(r['min_top_up']),
      carriesGoods = r['carries_goods'] != false,
      carriesPassengers = r['carries_passengers'] == true,
      takesShopOrders = r['takes_shop_orders'] == true,
      active = r['active'] != false,
      sort = _int(r['sort']),
      dispatchKm = (r['dispatch_km'] as num?)?.toDouble(),
      feeBands = [
        for (final b in (r['fee_bands'] as List? ?? const []))
          (
            maxKm: (b['max_km'] as num).toDouble(),
            fee: (b['fee'] as num).toInt(),
          ),
      ];

  final String code, name;
  final int commission, minTopUp, sort;

  /// Search distance for personal requests (null = the general setting).
  final double? dispatchKm;
  final bool carriesGoods, carriesPassengers, takesShopOrders, active;
  final List<({double maxKm, int fee})> feeBands;

  /// Personal trip price for [km], same rule as the server; null = too far.
  int? feeFor(double km) {
    final sorted = [...feeBands]..sort((a, b) => a.maxKm.compareTo(b.maxKm));
    for (final b in sorted) {
      if (km <= b.maxKm) return b.fee;
    }
    return null;
  }

  /// What the vehicle is for, in a few words.
  String get description => switch (code) {
    'bike' => 'طلبات المحلات والأغراض الصغيرة',
    'car' => 'طلبات المحلات وأغراض متوسطة',
    'stuta' => 'نقل أغراض صغيرة ومتوسطة',
    'kia' => 'حمل ثقيل حتى 5 طن',
    _ => '',
  };

  /// Only shops' vehicles (bike, car) vs personal-only (stuta, kia).
  bool get personalOnly => !takesShopOrders;

  /// Papers beyond the ID: a bike needs none.
  bool get needsPapers => code != 'bike';
}

const vehicleEmoji = {'bike': '🏍️', 'car': '🚗', 'stuta': '🛺', 'kia': '🚚'};
