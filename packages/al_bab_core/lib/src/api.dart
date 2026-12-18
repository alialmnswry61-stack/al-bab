import 'dart:async';
import 'dart:math' as math;

import 'package:supabase_flutter/supabase_flutter.dart';

import 'models/models.dart';

/// Calls to the database functions in supabase/schema.sql, plus live reads.
class AlBabApi {
  AlBabApi._();
  static final instance = AlBabApi._();

  SupabaseClient get db => Supabase.instance.client;
  String? get uid => db.auth.currentUser?.id;

  /// Calls a database function and turns its Arabic error into [AlBabException].
  Future<T?> rpc<T>(String fn, [Map<String, dynamic>? params]) async {
    try {
      return await db.rpc(fn, params: params) as T?;
    } on PostgrestException catch (e) {
      throw AlBabException(e.message);
    }
  }

  /// admin, merchant, courier, or null if the account has no profile yet.
  Future<String?> myRole() async {
    final row = await db
        .from('profiles')
        .select('role')
        .eq('id', uid!)
        .maybeSingle();
    return row?['role'] as String?;
  }

  /// Friends the signed-in courier invited.
  Future<List<Invite>> myInvites() async {
    final rows = await rpc<List<dynamic>>('my_invites') ?? const [];
    return [for (final r in rows) Invite.fromRow(Map<String, dynamic>.from(r))];
  }

  // ---- Live reads (they update by themselves) ----

  Stream<AppSettings> settings() => db
      .from('settings')
      .stream(primaryKey: ['id'])
      .map((rows) => AppSettings.fromRow(rows.firstOrNull));

  Stream<List<Zone>> zones({bool activeOnly = true}) => db
      .from('zones')
      .stream(primaryKey: ['id'])
      .order('name', ascending: true)
      .map(
        (rows) => rows
            .map(Zone.fromRow)
            .where((z) => !activeOnly || z.active)
            .toList(),
      );

  /// Settings with the commission and smallest top-up of [vehicleCode]
  /// (a stuta or Kia courier's own rules).
  Stream<AppSettings> settingsForVehicle(String vehicleCode) {
    late final StreamController<AppSettings> out;
    AppSettings? s;
    List<VehicleType>? types;
    final subs = <StreamSubscription<Object?>>[];
    void emit() {
      if (s == null) return;
      final v = types?.where((t) => t.code == vehicleCode).firstOrNull;
      out.add(s!.withVehicle(v));
    }

    out = StreamController<AppSettings>(
      onListen: () {
        subs.add(
          settings().listen((v) {
            s = v;
            emit();
          }, onError: out.addError),
        );
        subs.add(
          vehicleTypes(activeOnly: false).listen((v) {
            types = v;
            emit();
          }, onError: out.addError),
        );
      },
      onCancel: () async {
        for (final x in subs) {
          await x.cancel();
        }
      },
    );
    return out.stream;
  }

  /// Vehicle types in display order (admin sees hidden ones too).
  Stream<List<VehicleType>> vehicleTypes({bool activeOnly = true}) => db
      .from('vehicle_types')
      .stream(primaryKey: ['code'])
      .map(
        (rows) =>
            rows
                .map(VehicleType.fromRow)
                .where((v) => !activeOnly || v.active)
                .toList()
              ..sort((a, b) => a.sort.compareTo(b.sort)),
      );

  Stream<Merchant?> merchant(String id) => db
      .from('merchants')
      .stream(primaryKey: ['id'])
      .eq('id', id)
      .map((rows) => rows.isEmpty ? null : Merchant.fromRow(rows.first));

  Stream<List<Merchant>> merchants() => db
      .from('merchants')
      .stream(primaryKey: ['id'])
      .map((rows) => rows.map(Merchant.fromRow).toList());

  Stream<Courier?> courier(String id) => db
      .from('couriers')
      .stream(primaryKey: ['id'])
      .eq('id', id)
      .map((rows) => rows.isEmpty ? null : Courier.fromRow(rows.first));

  Stream<List<Courier>> couriers() => db
      .from('couriers')
      .stream(primaryKey: ['id'])
      .map((rows) => rows.map(Courier.fromRow).toList());

  Stream<DeliveryOrder?> order(String id) => db
      .from('orders')
      .stream(primaryKey: ['id'])
      .eq('id', id)
      .map((rows) => rows.isEmpty ? null : DeliveryOrder.fromRow(rows.first));

  Stream<List<DeliveryOrder>> merchantOrders(
    String merchantId, {
    int limit = 100,
  }) => db
      .from('orders')
      .stream(primaryKey: ['id'])
      .eq('merchant_id', merchantId)
      .order('created_at')
      .limit(limit)
      .map((rows) => rows.map(DeliveryOrder.fromRow).toList());

  Stream<List<DeliveryOrder>> courierOrders(
    String courierId, {
    int limit = 100,
  }) => db
      .from('orders')
      .stream(primaryKey: ['id'])
      .eq('courier_id', courierId)
      .order('created_at')
      .limit(limit)
      .map((rows) => rows.map(DeliveryOrder.fromRow).toList());

  Stream<List<DeliveryOrder>> allOrders({int limit = 300}) => db
      .from('orders')
      .stream(primaryKey: ['id'])
      .order('created_at')
      .limit(limit)
      .map((rows) => rows.map(DeliveryOrder.fromRow).toList());

  /// Offers waiting for this courier. An offer leaves this stream the moment
  /// another courier accepts it, it is cancelled, or its time runs out.
  Stream<List<Offer>> pendingOffers(String courierId) => db
      .from('offers')
      .stream(primaryKey: ['id'])
      .eq('courier_id', courierId)
      .map(
        (rows) => rows
            .map(Offer.fromRow)
            .where((o) => o.status == 'pending')
            .toList(),
      );

  /// Conversation of one account with the administration, oldest first.
  Stream<List<ChatMessage>> messages(String userId) => db
      .from('messages')
      .stream(primaryKey: ['id'])
      .eq('user_id', userId)
      .order('created_at', ascending: true)
      .limit(300)
      .map((rows) => rows.map(ChatMessage.fromRow).toList());

  /// Latest messages of all accounts (admin), newest first.
  Stream<List<ChatMessage>> allMessages({int limit = 500}) => db
      .from('messages')
      .stream(primaryKey: ['id'])
      .order('created_at')
      .limit(limit)
      .map((rows) => rows.map(ChatMessage.fromRow).toList());

  /// Top-up requests: one courier's, or (admin, null) everyone's.
  Stream<List<TopUpRequest>> topUpRequests([String? courierId]) {
    final q = db.from('topup_requests').stream(primaryKey: ['id']);
    return (courierId == null ? q : q.eq('courier_id', courierId))
        .order('created_at')
        .limit(300)
        .map((rows) => rows.map(TopUpRequest.fromRow).toList());
  }

  Future<void> sendMessage(String body) =>
      rpc('send_message', {'p_body': body});

  Future<void> adminSendMessage(String userId, String body) =>
      rpc('admin_send_message', {'p_user': userId, 'p_body': body});

  /// Marks the conversation read: the signed-in user's own, or (admin) the
  /// given account's.
  Future<void> markMessagesRead([String? userId]) =>
      rpc('mark_messages_read', {'p_user': userId});

  Future<void> sendLocation(LatLngPoint p) =>
      rpc('courier_location', {'p_lat': p.lat, 'p_lng': p.lng});

  /// A courier's route since [since] (admin only), oldest first.
  Future<List<TrailPoint>> courierTrail(
    String courierId, {
    required DateTime since,
  }) async {
    final rows = await db
        .from('courier_locations')
        .select('lat, lng, order_id, at')
        .eq('courier_id', courierId)
        .gte('at', since.toUtc().toIso8601String())
        .order('at', ascending: true)
        .limit(5000);
    return [for (final r in rows) TrailPoint.fromRow(r)];
  }

  Stream<List<WalletTx>> walletTransactions(
    String courierId, {
    int limit = 100,
  }) => db
      .from('wallet_transactions')
      .stream(primaryKey: ['id'])
      .eq('courier_id', courierId)
      .order('created_at')
      .limit(limit)
      .map((rows) => rows.map(WalletTx.fromRow).toList());
}

class AlBabException implements Exception {
  AlBabException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Great-circle distance in km (same formula as the database).
double distanceKm(LatLngPoint a, LatLngPoint b) {
  const r = 6371.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(b.lat - a.lat);
  final dLng = rad(b.lng - a.lng);
  final h =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(a.lat)) *
          math.cos(rad(b.lat)) *
          math.pow(math.sin(dLng / 2), 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(h)));
}
