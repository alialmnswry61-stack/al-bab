import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'models/models.dart';

/// Must match REGION in functions/src/region.ts.
const functionsRegion = 'europe-west1';

/// Thin wrapper over the Cloud Functions callables and Firestore reads.
class AlBabApi {
  AlBabApi._();
  static final instance = AlBabApi._();

  FirebaseFirestore get db => FirebaseFirestore.instance;
  FirebaseFunctions get _fn => FirebaseFunctions.instanceFor(region: functionsRegion);
  String? get uid => FirebaseAuth.instance.currentUser?.uid;

  Future<Map<String, dynamic>> call(String name, [Map<String, dynamic>? data]) async {
    try {
      final res = await _fn.httpsCallable(name).call<Object?>(data ?? const {});
      final v = res.data;
      return v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
    } on FirebaseFunctionsException catch (e) {
      throw AlBabException(e.message ?? 'حدث خطأ، حاول مرة أخرى');
    }
  }

  /// The role stored in the user's token: admin, merchant, courier or null.
  Future<String?> currentRole({bool refresh = false}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    final token = await user.getIdTokenResult(refresh);
    return token.claims?['role'] as String?;
  }

  // ---- Reads ----

  Stream<AppSettings> settings() =>
      db.doc('config/settings').snapshots().map((s) => AppSettings.fromMap(s.data()));

  Stream<List<Zone>> zones() => db
      .collection('zones')
      .orderBy('name')
      .snapshots()
      .map((q) => q.docs.map(Zone.fromDoc).where((z) => z.active).toList());

  Stream<DeliveryOrder> order(String id) =>
      db.collection('orders').doc(id).snapshots().where((s) => s.exists).map(DeliveryOrder.fromDoc);

  Stream<List<DeliveryOrder>> merchantOrders(String merchantId, {int limit = 50}) => db
      .collection('orders')
      .where('merchantId', isEqualTo: merchantId)
      .orderBy('createdAt', descending: true)
      .limit(limit)
      .snapshots()
      .map((q) => q.docs.map(DeliveryOrder.fromDoc).toList());

  Stream<List<DeliveryOrder>> courierOrders(String courierId, {int limit = 50}) => db
      .collection('orders')
      .where('courierId', isEqualTo: courierId)
      .orderBy('createdAt', descending: true)
      .limit(limit)
      .snapshots()
      .map((q) => q.docs.map(DeliveryOrder.fromDoc).toList());

  /// Offers waiting for this courier. An offer leaves this stream the moment
  /// another courier accepts it (the server marks it "taken").
  Stream<List<Offer>> pendingOffers(String courierId) => db
      .collection('offers')
      .where('courierId', isEqualTo: courierId)
      .where('status', isEqualTo: 'pending')
      .snapshots()
      .map((q) => q.docs.map(Offer.fromDoc).toList());

  Stream<List<WalletTx>> walletTransactions(String courierId, {int limit = 100}) => db
      .collection('walletTransactions')
      .where('courierId', isEqualTo: courierId)
      .orderBy('createdAt', descending: true)
      .limit(limit)
      .snapshots()
      .map((q) => q.docs.map(WalletTx.fromDoc).toList());
}

class AlBabException implements Exception {
  AlBabException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Great-circle distance in km (same formula as the server).
double distanceKm(LatLngPoint a, LatLngPoint b) {
  const r = 6371.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(b.lat - a.lat);
  final dLng = rad(b.lng - a.lng);
  final h = math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(a.lat)) * math.cos(rad(b.lat)) * math.pow(math.sin(dLng / 2), 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(h)));
}
