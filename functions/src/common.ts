import { initializeApp, getApps } from "firebase-admin/app";
import { getFirestore, FieldValue, Timestamp, Transaction } from "firebase-admin/firestore";
import { HttpsError, CallableRequest } from "firebase-functions/https";
import { mergeSettings, Settings } from "./logic";

if (getApps().length === 0) initializeApp();

export const db = getFirestore();
export { FieldValue, Timestamp };

export type Role = "admin" | "merchant" | "courier";

export async function loadSettings(tx?: Transaction): Promise<Settings> {
  const ref = db.doc("config/settings");
  const snap = tx ? await tx.get(ref) : await ref.get();
  return mergeSettings(snap.data() as Partial<Settings> | undefined);
}

/** Throws unless the caller is signed in. Returns the uid. */
export function requireAuth(req: CallableRequest): string {
  if (!req.auth) throw new HttpsError("unauthenticated", "يجب تسجيل الدخول");
  return req.auth.uid;
}

/** Throws unless the caller's custom claim role matches. */
export function requireRole(req: CallableRequest, role: Role): string {
  const uid = requireAuth(req);
  if (req.auth?.token.role !== role) {
    throw new HttpsError("permission-denied", "ليست لديك صلاحية لهذا الإجراء");
  }
  return uid;
}

/** Throws unless the account was approved by the admin and is not suspended. */
export async function requireActive(
  collection: "merchants" | "couriers",
  uid: string,
  tx?: Transaction,
): Promise<FirebaseFirestore.DocumentData> {
  const ref = db.collection(collection).doc(uid);
  const snap = tx ? await tx.get(ref) : await ref.get();
  if (!snap.exists) throw new HttpsError("not-found", "الحساب غير موجود");
  const data = snap.data()!;
  if (data.status !== "active") {
    throw new HttpsError("failed-precondition", "الحساب غير مفعّل من الإدارة");
  }
  return data;
}

export function requireString(value: unknown, field: string, max = 200): string {
  if (typeof value !== "string" || value.trim() === "" || value.length > max) {
    throw new HttpsError("invalid-argument", `الحقل ${field} غير صحيح`);
  }
  return value.trim();
}

export function requireNumber(value: unknown, field: string): number {
  if (typeof value !== "number" || !Number.isFinite(value)) {
    throw new HttpsError("invalid-argument", `الحقل ${field} غير صحيح`);
  }
  return value;
}

export function requireLatLng(value: unknown, field: string): { lat: number; lng: number } {
  const v = value as { lat?: unknown; lng?: unknown } | null;
  const lat = requireNumber(v?.lat, field);
  const lng = requireNumber(v?.lng, field);
  if (lat < -90 || lat > 90 || lng < -180 || lng > 180) {
    throw new HttpsError("invalid-argument", `الحقل ${field} غير صحيح`);
  }
  return { lat, lng };
}

/** Accepts only Storage paths inside the caller's own folder. */
export function requireOwnStoragePath(value: unknown, uid: string, field: string): string {
  const path = requireString(value, field, 300);
  if (!path.startsWith(`uploads/${uid}/`) || path.includes("..")) {
    throw new HttpsError("invalid-argument", `الحقل ${field} غير صحيح`);
  }
  return path;
}
