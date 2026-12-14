import { getAuth } from "firebase-admin/auth";
import { onCall, HttpsError } from "firebase-functions/https";
import {
  db,
  FieldValue,
  requireAuth,
  requireLatLng,
  requireOwnStoragePath,
  requireString,
} from "./common";

/** The pledge every courier signs. Stored with the signature for the record. */
export const COURIER_PLEDGE =
  "أنا المندوب الموقّع أدناه أتعهد بأن صاحب تطبيق علباب غير مسؤول قانونياً وعشائرياً " +
  "عن أي حادث أتعرض له أثناء العمل، وأتحمل مسؤولية ذلك بالكامل.";

const MERCHANT_CATEGORIES = ["restaurant", "boutique", "stationery", "pharmacy", "market", "other"];

async function assertNoOtherRole(uid: string, role: string): Promise<void> {
  const user = await getAuth().getUser(uid);
  const existing = user.customClaims?.role;
  if (existing && existing !== role) {
    throw new HttpsError("already-exists", "هذا الرقم مسجل بنوع حساب آخر");
  }
}

/** Merchant (restaurant, boutique, stationery...) signs up. Starts as pending. */
export const registerMerchant = onCall(async (req) => {
  const uid = requireAuth(req);
  const phone = req.auth?.token.phone_number;
  if (!phone) throw new HttpsError("failed-precondition", "سجّل الدخول برقم الهاتف أولاً");
  await assertNoOtherRole(uid, "merchant");

  const d = req.data ?? {};
  const category = requireString(d.category, "نوع النشاط", 40);
  if (!MERCHANT_CATEGORIES.includes(category)) {
    throw new HttpsError("invalid-argument", "نوع النشاط غير صحيح");
  }
  const merchant = {
    name: requireString(d.name, "اسم النشاط", 80),
    category,
    phone,
    location: requireLatLng(d.location, "الموقع"),
    address: typeof d.address === "string" ? d.address.slice(0, 200) : "",
    photoPath: d.photoPath ? requireOwnStoragePath(d.photoPath, uid, "الصورة") : null,
    status: "pending",
    createdAt: FieldValue.serverTimestamp(),
  };

  const ref = db.collection("merchants").doc(uid);
  const existing = await ref.get();
  if (existing.exists && existing.get("status") !== "pending") {
    throw new HttpsError("already-exists", "الحساب مسجل مسبقاً");
  }
  await ref.set(merchant);
  await getAuth().setCustomUserClaims(uid, { role: "merchant" });
  return { status: "pending" };
});

/** Courier signs up with ID photos, selfie and signed pledge. Starts as pending. */
export const registerCourier = onCall(async (req) => {
  const uid = requireAuth(req);
  const phone = req.auth?.token.phone_number;
  if (!phone) throw new HttpsError("failed-precondition", "سجّل الدخول برقم الهاتف أولاً");
  await assertNoOtherRole(uid, "courier");

  const d = req.data ?? {};
  if (d.pledgeAccepted !== true) {
    throw new HttpsError("invalid-argument", "يجب الموافقة على التعهد");
  }
  const courier = {
    name: requireString(d.name, "الاسم", 80),
    phone,
    nationalIdFrontPath: requireOwnStoragePath(d.nationalIdFrontPath, uid, "البطاقة الوطنية (الوجه)"),
    nationalIdBackPath: requireOwnStoragePath(d.nationalIdBackPath, uid, "البطاقة الوطنية (الظهر)"),
    residenceCardPath: requireOwnStoragePath(d.residenceCardPath, uid, "بطاقة السكن"),
    selfiePath: requireOwnStoragePath(d.selfiePath, uid, "الصورة الشخصية"),
    signaturePath: requireOwnStoragePath(d.signaturePath, uid, "التوقيع"),
    pledgeText: COURIER_PLEDGE,
    pledgeSignedAt: FieldValue.serverTimestamp(),
    status: "pending",
    balance: 0,
    online: false,
    location: null,
    lastSeenAt: null,
    activeOrderId: null,
    warnings: { weekKey: "", count: 0 },
    createdAt: FieldValue.serverTimestamp(),
  };

  const ref = db.collection("couriers").doc(uid);
  const existing = await ref.get();
  if (existing.exists && existing.get("status") !== "pending") {
    throw new HttpsError("already-exists", "الحساب مسجل مسبقاً");
  }
  await ref.set(courier);
  await getAuth().setCustomUserClaims(uid, { role: "courier" });
  return { status: "pending" };
});

/** Saves the device's push token so the user gets notifications. */
export const saveFcmToken = onCall(async (req) => {
  const uid = requireAuth(req);
  const role = req.auth?.token.role;
  if (role !== "merchant" && role !== "courier") {
    throw new HttpsError("permission-denied", "نوع الحساب غير معروف");
  }
  const token = requireString(req.data?.token, "token", 500);
  // Kept apart from the profile so other users who can read a profile never see tokens.
  await db.collection("devices").doc(uid).set({ tokens: FieldValue.arrayUnion(token) }, { merge: true });
  return { ok: true };
});
