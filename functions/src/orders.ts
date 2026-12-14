import { getFunctions } from "firebase-admin/functions";
import { onCall, HttpsError } from "firebase-functions/https";
import { onTaskDispatched } from "firebase-functions/tasks";
import { logger } from "firebase-functions";
import {
  db,
  FieldValue,
  Timestamp,
  loadSettings,
  requireActive,
  requireNumber,
  requireOwnStoragePath,
  requireRole,
  requireString,
} from "./common";
import {
  canReceiveOrders,
  canTransition,
  distanceKm,
  feeForDistance,
  LatLng,
  OrderStatus,
} from "./logic";
import { pushToUser } from "./notify";
import { REGION } from "./region";

/** A courier is "fresh" if the app sent a heartbeat within this window. */
const FRESH_MS = 3 * 60 * 1000;

function offerId(orderId: string, courierId: string): string {
  return `${orderId}_${courierId}`;
}

async function enqueueRound(orderId: string, attempt: number, round: number, delaySeconds: number) {
  const queue = getFunctions().taskQueue(`locations/${REGION}/functions/dispatchRound`);
  try {
    // Task ids stay reserved for a while after they run, so each retry by the
    // merchant ("attempt") gets its own ids.
    await queue.enqueue(
      { orderId, attempt, round },
      { scheduleDelaySeconds: delaySeconds, id: `${orderId}-a${attempt}-r${round}` },
    );
  } catch (err) {
    if (String((err as { code?: string }).code).endsWith("task-already-exists")) return;
    throw err;
  }
}

/** Marks every still-pending offer of an order with the given status. */
async function closePendingOffers(orderId: string, status: "expired" | "taken" | "cancelled") {
  const pending = await db
    .collection("offers")
    .where("orderId", "==", orderId)
    .where("status", "==", "pending")
    .get();
  if (pending.empty) return;
  const batch = db.batch();
  pending.docs.forEach((d) => batch.update(d.ref, { status }));
  await batch.commit();
}

/**
 * One dispatch round: offer the order to fresh, free couriers inside the
 * round's radius who have not been offered it yet. Then schedule the next
 * round for when the offers expire.
 */
export async function runRound(orderId: string, attempt: number, round: number): Promise<void> {
  const settings = await loadSettings();
  const orderRef = db.collection("orders").doc(orderId);
  const order = (await orderRef.get()).data();
  if (!order || order.status !== "searching") return;
  if ((order.dispatchAttempt ?? 0) !== attempt) return; // task from an older attempt
  if ((order.dispatchRound ?? -1) >= round) return; // already ran (task retried)

  await closePendingOffers(orderId, "expired");

  if (round >= settings.dispatchRadiiKm.length) {
    await orderRef.update({
      status: "no_courier",
      updatedAt: FieldValue.serverTimestamp(),
    });
    await pushToUser("merchants", order.merchantId, "لا يوجد مندوب متاح", "يمكنك إعادة طلب مندوب من صفحة الطلب");
    return;
  }

  const radius = settings.dispatchRadiiKm[round];
  const already: string[] = order.offeredTo ?? [];
  const now = Date.now();
  const couriers = await db
    .collection("couriers")
    .where("status", "==", "active")
    .where("online", "==", true)
    .where("activeOrderId", "==", null)
    .get();

  const merchantLoc = order.merchantLocation as LatLng;
  const chosen = couriers.docs
    .filter((c) => !already.includes(c.id))
    .filter((c) => canReceiveOrders(c.get("balance") ?? 0, settings))
    .filter((c) => {
      const seen = c.get("lastSeenAt") as Timestamp | null;
      return seen !== null && now - seen.toMillis() < FRESH_MS;
    })
    .map((c) => ({ id: c.id, km: c.get("location") ? distanceKm(c.get("location"), merchantLoc) : Infinity }))
    .filter((c) => c.km <= radius);

  const expiresAt = Timestamp.fromMillis(now + settings.offerTimeoutSec * 1000);
  const batch = db.batch();
  for (const c of chosen) {
    batch.set(db.collection("offers").doc(offerId(orderId, c.id)), {
      orderId,
      courierId: c.id,
      status: "pending",
      expiresAt,
      createdAt: FieldValue.serverTimestamp(),
      distanceToMerchantKm: Math.round(c.km * 10) / 10,
      // Copied so the courier sees the offer without reading the order.
      merchantName: order.merchantName,
      merchantLocation: merchantLoc,
      zoneName: order.zoneName,
      itemsPrice: order.itemsPrice,
      deliveryFee: order.deliveryFee,
    });
  }
  batch.update(orderRef, {
    dispatchRound: round,
    // arrayUnion() with no elements is rejected by Firestore.
    ...(chosen.length > 0 ? { offeredTo: FieldValue.arrayUnion(...chosen.map((c) => c.id)) } : {}),
    updatedAt: FieldValue.serverTimestamp(),
  });
  await batch.commit();

  await Promise.all(
    chosen.map((c) =>
      pushToUser("couriers", c.id, "طلب جديد", `${order.merchantName} ← ${order.zoneName}`, {
        type: "offer",
        orderId,
      }),
    ),
  );
  logger.info("dispatch round", { orderId, attempt, round, radius, offered: chosen.length });
  // Wait for the offers to expire (+1s so a courier pressing "accept" at the
  // last moment is not cut off). With no one offered we still wait, since a
  // courier may come online meanwhile.
  await enqueueRound(orderId, attempt, round + 1, settings.offerTimeoutSec + 1);
}

export const dispatchRound = onTaskDispatched(
  { retryConfig: { maxAttempts: 3, minBackoffSeconds: 2 }, rateLimits: { maxConcurrentDispatches: 50 } },
  async (req) => {
    const { orderId, attempt, round } = req.data as { orderId: string; attempt?: number; round: number };
    await runRound(orderId, attempt ?? 0, round);
  },
);

/** Merchant requests a courier for a customer order. */
export const createOrder = onCall(async (req) => {
  const uid = requireRole(req, "merchant");
  const merchant = await requireActive("merchants", uid);
  const settings = await loadSettings();
  const d = req.data ?? {};

  const zoneId = requireString(d.zoneId, "المنطقة", 100);
  const zone = await db.collection("zones").doc(zoneId).get();
  if (!zone.exists || zone.get("active") === false) {
    throw new HttpsError("invalid-argument", "المنطقة غير موجودة");
  }
  const km = distanceKm(merchant.location, zone.get("center"));
  const deliveryFee = feeForDistance(km, settings.feeBands);
  if (deliveryFee === null) {
    throw new HttpsError("failed-precondition", "المنطقة خارج نطاق التوصيل");
  }

  const receiptPhotoPath = d.receiptPhotoPath
    ? requireOwnStoragePath(d.receiptPhotoPath, uid, "صورة الوصل")
    : null;
  const itemsPrice = Math.round(requireNumber(d.itemsPrice, "سعر الطلب"));
  if (itemsPrice < 0) throw new HttpsError("invalid-argument", "سعر الطلب غير صحيح");
  const customerPhone = requireString(d.customerPhone, "رقم الزبون", 20);
  if (!/^\+?[0-9]{10,14}$/.test(customerPhone.replace(/\s/g, ""))) {
    throw new HttpsError("invalid-argument", "رقم الزبون غير صحيح");
  }

  const ref = db.collection("orders").doc();
  await ref.set({
    merchantId: uid,
    merchantName: merchant.name,
    merchantPhone: merchant.phone,
    merchantLocation: merchant.location,
    customerPhone,
    customerAddress: typeof d.customerAddress === "string" ? d.customerAddress.slice(0, 300) : "",
    zoneId,
    zoneName: zone.get("name"),
    zoneCenter: zone.get("center"),
    distanceKm: Math.round(km * 10) / 10,
    itemsPrice,
    deliveryFee,
    receiptPhotoPath,
    notes: typeof d.notes === "string" ? d.notes.slice(0, 500) : "",
    status: "searching" as OrderStatus,
    courierId: null,
    courierName: null,
    courierPhone: null,
    dispatchAttempt: 0,
    dispatchRound: -1,
    offeredTo: [],
    refusalReason: null,
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  });
  await runRound(ref.id, 0, 0);
  return { orderId: ref.id, deliveryFee };
});

/** Merchant asks again after nobody accepted. */
export const retryDispatch = onCall(async (req) => {
  const uid = requireRole(req, "merchant");
  const orderId = requireString(req.data?.orderId, "orderId");
  const ref = db.collection("orders").doc(orderId);
  const attempt = await db.runTransaction(async (tx) => {
    const order = (await tx.get(ref)).data();
    if (!order || order.merchantId !== uid) throw new HttpsError("not-found", "الطلب غير موجود");
    if (order.status !== "no_courier") throw new HttpsError("failed-precondition", "لا يمكن إعادة الطلب الآن");
    const attempt = (order.dispatchAttempt ?? 0) + 1;
    tx.update(ref, {
      status: "searching",
      dispatchAttempt: attempt,
      dispatchRound: -1,
      offeredTo: [],
      updatedAt: FieldValue.serverTimestamp(),
    });
    return attempt;
  });
  await runRound(orderId, attempt, 0);
  return { ok: true };
});

/** First courier to accept gets the order; the offer vanishes for everyone else. */
export const acceptOffer = onCall(async (req) => {
  const uid = requireRole(req, "courier");
  const orderId = requireString(req.data?.orderId, "orderId");
  const orderRef = db.collection("orders").doc(orderId);
  const offerRef = db.collection("offers").doc(offerId(orderId, uid));
  const courierRef = db.collection("couriers").doc(uid);

  const order = await db.runTransaction(async (tx) => {
    const settings = await loadSettings(tx);
    const [offerSnap, orderSnap] = await Promise.all([tx.get(offerRef), tx.get(orderRef)]);
    const courier = await requireActive("couriers", uid, tx);
    const offer = offerSnap.data();
    const order = orderSnap.data();
    if (!offer || !order) throw new HttpsError("not-found", "الطلب غير موجود");
    if (offer.status !== "pending" || offer.expiresAt.toMillis() + 1000 < Date.now()) {
      throw new HttpsError("deadline-exceeded", "انتهى وقت العرض");
    }
    if (order.status !== "searching") throw new HttpsError("already-exists", "أخذ مندوب آخر هذا الطلب");
    if (courier.activeOrderId) throw new HttpsError("failed-precondition", "لديك طلب قيد التوصيل");
    if (!canReceiveOrders(courier.balance ?? 0, settings)) {
      throw new HttpsError("failed-precondition", "رصيدك غير كافٍ، اشحن محفظتك");
    }
    tx.update(orderRef, {
      status: "accepted",
      courierId: uid,
      courierName: courier.name,
      courierPhone: courier.phone,
      acceptedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    tx.update(offerRef, { status: "accepted" });
    tx.update(courierRef, { activeOrderId: orderId });
    return order;
  });

  await closePendingOffers(orderId, "taken");
  await pushToUser("merchants", order.merchantId, "تم قبول الطلب", "المندوب في الطريق إليك", { orderId });
  return { ok: true };
});

export const rejectOffer = onCall(async (req) => {
  const uid = requireRole(req, "courier");
  const orderId = requireString(req.data?.orderId, "orderId");
  const offerRef = db.collection("offers").doc(offerId(orderId, uid));
  await db.runTransaction(async (tx) => {
    const offer = (await tx.get(offerRef)).data();
    if (offer?.status === "pending") tx.update(offerRef, { status: "rejected" });
  });
  return { ok: true };
});

/** Shared guard for the courier's steps on their active order. */
async function courierStep(
  uid: string,
  orderId: string,
  to: OrderStatus,
  extra: Record<string, unknown> = {},
) {
  const orderRef = db.collection("orders").doc(orderId);
  return db.runTransaction(async (tx) => {
    const order = (await tx.get(orderRef)).data();
    if (!order || order.courierId !== uid) throw new HttpsError("not-found", "الطلب غير موجود");
    if (!canTransition(order.status, to)) {
      throw new HttpsError("failed-precondition", "لا يمكن تنفيذ هذه الخطوة الآن");
    }
    tx.update(orderRef, { status: to, ...extra, updatedAt: FieldValue.serverTimestamp() });
    return { order };
  });
}

/** Courier collected the order and paid the merchant in cash. */
export const markPickedUp = onCall(async (req) => {
  const uid = requireRole(req, "courier");
  const orderId = requireString(req.data?.orderId, "orderId");
  const { order } = await courierStep(uid, orderId, "picked_up", { pickedUpAt: FieldValue.serverTimestamp() });
  await pushToUser("merchants", order.merchantId, "تم استلام الطلب", "المندوب استلم الطلب ودفع المبلغ", { orderId });
  return { ok: true };
});

/** Delivered: the commission is deducted from the courier's wallet now. */
export const markDelivered = onCall(async (req) => {
  const uid = requireRole(req, "courier");
  const orderId = requireString(req.data?.orderId, "orderId");
  const orderRef = db.collection("orders").doc(orderId);
  const courierRef = db.collection("couriers").doc(uid);

  const result = await db.runTransaction(async (tx) => {
    const settings = await loadSettings(tx);
    const [orderSnap, courierSnap] = await Promise.all([tx.get(orderRef), tx.get(courierRef)]);
    const order = orderSnap.data();
    if (!order || order.courierId !== uid) throw new HttpsError("not-found", "الطلب غير موجود");
    if (!canTransition(order.status, "delivered")) {
      throw new HttpsError("failed-precondition", "لا يمكن تنفيذ هذه الخطوة الآن");
    }
    const balanceAfter = (courierSnap.get("balance") ?? 0) - settings.commissionPerOrder;
    tx.update(orderRef, {
      status: "delivered",
      commission: settings.commissionPerOrder,
      deliveredAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    tx.update(courierRef, { balance: balanceAfter, activeOrderId: null });
    tx.set(db.collection("walletTransactions").doc(), {
      courierId: uid,
      type: "commission",
      amount: -settings.commissionPerOrder,
      balanceAfter,
      orderId,
      note: "",
      createdBy: "system",
      createdAt: FieldValue.serverTimestamp(),
    });
    return { order, balanceAfter, locked: !canReceiveOrders(balanceAfter, settings) };
  });

  await pushToUser("merchants", result.order.merchantId, "تم التوصيل", `تم توصيل الطلب إلى ${result.order.zoneName}`, { orderId });
  if (result.locked) {
    await courierRef.update({ online: false });
    await pushToUser("couriers", uid, "رصيدك نفد", "اشحن محفظتك لتستقبل طلبات جديدة");
  }
  return { balance: result.balanceAfter, locked: result.locked };
});

/** Customer refused: the courier takes it back. No commission is charged. */
export const markRefused = onCall(async (req) => {
  const uid = requireRole(req, "courier");
  const orderId = requireString(req.data?.orderId, "orderId");
  const reason = requireString(req.data?.reason, "سبب الرفض", 300);
  const { order } = await courierStep(uid, orderId, "refused", {
    refusalReason: reason,
    refusedAt: FieldValue.serverTimestamp(),
  });
  await pushToUser("merchants", order.merchantId, "الزبون رفض الطلب", `المندوب يعيد الطلب إليك. السبب: ${reason}`, { orderId });
  return { ok: true };
});

/**
 * Merchant (or admin) confirms the refused order is back and the courier
 * got their cash back. This frees the courier for new orders.
 */
export const confirmReturn = onCall(async (req) => {
  const role = req.auth?.token.role;
  const uid = requireRole(req, role === "admin" ? "admin" : "merchant");
  const orderId = requireString(req.data?.orderId, "orderId");
  const orderRef = db.collection("orders").doc(orderId);
  await db.runTransaction(async (tx) => {
    const order = (await tx.get(orderRef)).data();
    if (!order || (role !== "admin" && order.merchantId !== uid)) {
      throw new HttpsError("not-found", "الطلب غير موجود");
    }
    if (!canTransition(order.status, "returned")) {
      throw new HttpsError("failed-precondition", "لا يمكن تنفيذ هذه الخطوة الآن");
    }
    tx.update(orderRef, { status: "returned", returnedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp() });
    tx.update(db.collection("couriers").doc(order.courierId), { activeOrderId: null });
  });
  return { ok: true };
});

/** Merchant or admin cancels before pickup. */
export const cancelOrder = onCall(async (req) => {
  const role = req.auth?.token.role;
  const uid = requireRole(req, role === "admin" ? "admin" : "merchant");
  const orderId = requireString(req.data?.orderId, "orderId");
  const orderRef = db.collection("orders").doc(orderId);
  const order = await db.runTransaction(async (tx) => {
    const order = (await tx.get(orderRef)).data();
    if (!order || (role !== "admin" && order.merchantId !== uid)) {
      throw new HttpsError("not-found", "الطلب غير موجود");
    }
    if (!canTransition(order.status, "cancelled")) {
      throw new HttpsError("failed-precondition", "لا يمكن إلغاء الطلب بعد استلامه");
    }
    tx.update(orderRef, { status: "cancelled", cancelledBy: role, updatedAt: FieldValue.serverTimestamp() });
    if (order.courierId) tx.update(db.collection("couriers").doc(order.courierId), { activeOrderId: null });
    return order;
  });
  await closePendingOffers(orderId, "cancelled");
  if (order.courierId) {
    await pushToUser("couriers", order.courierId, "تم إلغاء الطلب", `ألغى ${order.merchantName} الطلب`, { orderId });
  }
  logger.info("order cancelled", { orderId, by: role });
  return { ok: true };
});
