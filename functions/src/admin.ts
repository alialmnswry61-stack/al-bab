import { onCall, HttpsError } from "firebase-functions/https";
import { db, FieldValue, loadSettings, requireNumber, requireRole, requireString } from "./common";
import { canReceiveOrders, mergeSettings, Settings, validateTopUp } from "./logic";
import { pushToUser } from "./notify";

type AccountCollection = "merchants" | "couriers";

function accountCollection(value: unknown): AccountCollection {
  if (value === "merchants" || value === "couriers") return value;
  throw new HttpsError("invalid-argument", "نوع الحساب غير صحيح");
}

/** Approve, suspend or re-activate a merchant or courier. */
export const setAccountStatus = onCall(async (req) => {
  const adminUid = requireRole(req, "admin");
  const collection = accountCollection(req.data?.collection);
  const uid = requireString(req.data?.uid, "uid");
  const status = requireString(req.data?.status, "status");
  if (!["active", "suspended", "rejected"].includes(status)) {
    throw new HttpsError("invalid-argument", "الحالة غير صحيحة");
  }
  const ref = db.collection(collection).doc(uid);
  const snap = await ref.get();
  if (!snap.exists) throw new HttpsError("not-found", "الحساب غير موجود");
  const update: Record<string, unknown> = {
    status,
    statusNote: typeof req.data?.note === "string" ? req.data.note.slice(0, 300) : "",
    statusChangedBy: adminUid,
    statusChangedAt: FieldValue.serverTimestamp(),
  };
  if (status === "active" && !snap.get("approvedAt")) update.approvedAt = FieldValue.serverTimestamp();
  if (status !== "active" && collection === "couriers") update.online = false;
  await ref.update(update);

  const text =
    status === "active" ? "تم تفعيل حسابك، يمكنك البدء بالعمل" :
    status === "suspended" ? "تم إيقاف حسابك، راجع الإدارة" : "تم رفض طلب التسجيل، راجع الإدارة";
  await pushToUser(collection, uid, "علباب", text);
  return { ok: true };
});

/**
 * Admin records a top-up after receiving the money (cash, Zain Cash, Qi Card).
 * Minimum is the configured minimum top-up (10,000 IQD by default).
 */
export const topUpWallet = onCall(async (req) => {
  const adminUid = requireRole(req, "admin");
  const courierId = requireString(req.data?.courierId, "courierId");
  const amount = requireNumber(req.data?.amount, "المبلغ");
  const method = requireString(req.data?.method, "طريقة الدفع", 30);
  if (!["cash", "zain_cash", "qi_card"].includes(method)) {
    throw new HttpsError("invalid-argument", "طريقة الدفع غير صحيحة");
  }
  const reference = typeof req.data?.reference === "string" ? req.data.reference.slice(0, 100) : "";
  const courierRef = db.collection("couriers").doc(courierId);

  const balanceAfter = await db.runTransaction(async (tx) => {
    const settings = await loadSettings(tx);
    const error = validateTopUp(amount, settings);
    if (error) throw new HttpsError("invalid-argument", error);
    const courier = await tx.get(courierRef);
    if (!courier.exists) throw new HttpsError("not-found", "المندوب غير موجود");
    const balanceAfter = (courier.get("balance") ?? 0) + amount;
    tx.update(courierRef, { balance: balanceAfter });
    tx.set(db.collection("walletTransactions").doc(), {
      courierId,
      type: "topup",
      amount,
      balanceAfter,
      method,
      reference,
      orderId: null,
      note: "",
      createdBy: adminUid,
      createdAt: FieldValue.serverTimestamp(),
    });
    return balanceAfter;
  });
  await pushToUser("couriers", courierId, "تم شحن محفظتك", `أضيف ${amount} دينار. رصيدك الآن ${balanceAfter} دينار`);
  return { balance: balanceAfter };
});

/** Manual correction, positive or negative, with a mandatory reason. */
export const adjustWallet = onCall(async (req) => {
  const adminUid = requireRole(req, "admin");
  const courierId = requireString(req.data?.courierId, "courierId");
  const amount = Math.round(requireNumber(req.data?.amount, "المبلغ"));
  const note = requireString(req.data?.note, "السبب", 300);
  if (amount === 0) throw new HttpsError("invalid-argument", "المبلغ لا يمكن أن يكون صفراً");
  const courierRef = db.collection("couriers").doc(courierId);
  const balance = await db.runTransaction(async (tx) => {
    const courier = await tx.get(courierRef);
    if (!courier.exists) throw new HttpsError("not-found", "المندوب غير موجود");
    const balanceAfter = (courier.get("balance") ?? 0) + amount;
    const settings = await loadSettings(tx);
    tx.update(courierRef, {
      balance: balanceAfter,
      ...(canReceiveOrders(balanceAfter, settings) ? {} : { online: false }),
    });
    tx.set(db.collection("walletTransactions").doc(), {
      courierId, type: "adjustment", amount, balanceAfter, orderId: null, note,
      createdBy: adminUid, createdAt: FieldValue.serverTimestamp(),
    });
    return balanceAfter;
  });
  return { balance };
});

/** Updates the business settings (commission, fees, fines...). */
export const updateSettings = onCall(async (req) => {
  requireRole(req, "admin");
  const input = (req.data ?? {}) as Partial<Settings>;
  const merged = mergeSettings({ ...(await loadSettings()), ...input });
  const ints: (keyof Settings)[] = [
    "commissionPerOrder", "minTopUp", "offerTimeoutSec", "minDailyOnlineHours", "warningsBeforeFine", "fineAmount",
  ];
  for (const k of ints) {
    const v = merged[k];
    if (typeof v !== "number" || !Number.isFinite(v) || v < 0) {
      throw new HttpsError("invalid-argument", `القيمة ${k} غير صحيحة`);
    }
  }
  if (!merged.feeBands.every((b) => b.maxKm > 0 && b.fee >= 0)) {
    throw new HttpsError("invalid-argument", "أسعار المناطق غير صحيحة");
  }
  if (!merged.dispatchRadiiKm.every((r) => r > 0)) {
    throw new HttpsError("invalid-argument", "مسافات البحث غير صحيحة");
  }
  await db.doc("config/settings").set(merged);
  return merged;
});
