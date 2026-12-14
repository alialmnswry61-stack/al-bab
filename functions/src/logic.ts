/**
 * Pure business rules. No Firebase imports here so they can be unit tested.
 * All money amounts are whole Iraqi dinars (IQD).
 */

export interface LatLng {
  lat: number;
  lng: number;
}

/** One distance band: deliveries up to `maxKm` from the merchant cost `fee`. */
export interface FeeBand {
  maxKm: number;
  fee: number;
}

export interface Settings {
  /** Deducted from the courier wallet when an order is delivered. */
  commissionPerOrder: number;
  /** Smallest top-up an admin may record. */
  minTopUp: number;
  /** Seconds a courier has to accept or reject an offer. */
  offerTimeoutSec: number;
  /** Search radius for each dispatch round, in km. */
  dispatchRadiiKm: number[];
  /** Fixed fee per area, by the area's distance from the merchant. Sorted by maxKm. */
  feeBands: FeeBand[];
  /** Minimum online hours per day before a warning is issued. */
  minDailyOnlineHours: number;
  /** Warnings in one week that trigger a fine. */
  warningsBeforeFine: number;
  /** Fine deducted from the wallet. */
  fineAmount: number;
}

export const DEFAULT_SETTINGS: Settings = {
  commissionPerOrder: 250,
  minTopUp: 10000,
  offerTimeoutSec: 10,
  dispatchRadiiKm: [3, 5, 8, 12],
  feeBands: [
    { maxKm: 3, fee: 2000 },
    { maxKm: 6, fee: 3000 },
    { maxKm: 10, fee: 4000 },
    { maxKm: 15, fee: 5000 },
  ],
  minDailyOnlineHours: 6,
  warningsBeforeFine: 4,
  fineAmount: 1000,
};

/** Great-circle distance in km. */
export function distanceKm(a: LatLng, b: LatLng): number {
  const R = 6371;
  const toRad = (d: number) => (d * Math.PI) / 180;
  const dLat = toRad(b.lat - a.lat);
  const dLng = toRad(b.lng - a.lng);
  const h =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(a.lat)) * Math.cos(toRad(b.lat)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(h)));
}

/**
 * Delivery fee for an area at `km` from the merchant.
 * Returns null when the area is beyond the last band (out of coverage).
 */
export function feeForDistance(km: number, bands: FeeBand[]): number | null {
  const sorted = [...bands].sort((x, y) => x.maxKm - y.maxKm);
  for (const band of sorted) {
    if (km <= band.maxKm) return band.fee;
  }
  return null;
}

/** A courier can receive offers only with enough balance for one commission. */
export function canReceiveOrders(balance: number, settings: Settings): boolean {
  return balance >= settings.commissionPerOrder;
}

export function validateTopUp(amount: number, settings: Settings): string | null {
  if (!Number.isInteger(amount)) return "المبلغ يجب أن يكون رقماً صحيحاً";
  if (amount < settings.minTopUp) {
    return `أقل مبلغ للشحن هو ${settings.minTopUp} دينار`;
  }
  return null;
}

// ---- Time helpers. Iraq is UTC+3 all year (no daylight saving). ----

const BAGHDAD_OFFSET_MS = 3 * 60 * 60 * 1000;

/** YYYY-MM-DD of the Baghdad calendar day that contains `date`. */
export function baghdadDayKey(date: Date): string {
  return new Date(date.getTime() + BAGHDAD_OFFSET_MS).toISOString().slice(0, 10);
}

/**
 * Week key for the weekly warning counter. Weeks start on Saturday,
 * as the working week does in Iraq. Key = the Saturday's date.
 */
export function baghdadWeekKey(date: Date): string {
  const local = new Date(date.getTime() + BAGHDAD_OFFSET_MS);
  const dow = local.getUTCDay(); // 0 = Sunday ... 6 = Saturday
  const daysSinceSaturday = (dow + 1) % 7;
  const saturday = new Date(local.getTime() - daysSinceSaturday * 86400000);
  return saturday.toISOString().slice(0, 10);
}

/**
 * Online seconds to add for a heartbeat. Gaps longer than `maxGapSec`
 * (app killed, no network) are not counted beyond the cap.
 */
export function creditedOnlineSeconds(
  lastBeatMs: number | null,
  nowMs: number,
  maxGapSec = 120,
): number {
  if (lastBeatMs === null || nowMs <= lastBeatMs) return 0;
  return Math.min(Math.round((nowMs - lastBeatMs) / 1000), maxGapSec);
}

export interface DailyReview {
  warn: boolean;
  /** Warnings this week after this review. */
  weeklyWarnings: number;
  fine: boolean;
}

/**
 * Decide the outcome for one courier for one finished day.
 * A fine is charged when the weekly count reaches the threshold, and again
 * for every further warning in the same week.
 */
export function reviewDay(
  onlineSeconds: number,
  weeklyWarningsBefore: number,
  settings: Settings,
): DailyReview {
  const warn = onlineSeconds < settings.minDailyOnlineHours * 3600;
  if (!warn) return { warn, weeklyWarnings: weeklyWarningsBefore, fine: false };
  const weeklyWarnings = weeklyWarningsBefore + 1;
  return { warn, weeklyWarnings, fine: weeklyWarnings >= settings.warningsBeforeFine };
}

// ---- Order state machine ----

export type OrderStatus =
  | "searching" // looking for a courier
  | "no_courier" // nobody accepted after all rounds
  | "accepted" // courier is going to the merchant
  | "picked_up" // courier paid the merchant and has the order
  | "delivered"
  | "refused" // customer refused, courier is bringing it back
  | "returned" // merchant confirmed it got the order back
  | "cancelled";

const TRANSITIONS: Record<OrderStatus, OrderStatus[]> = {
  searching: ["accepted", "no_courier", "cancelled"],
  no_courier: ["searching", "cancelled"],
  accepted: ["picked_up", "cancelled", "searching"],
  picked_up: ["delivered", "refused"],
  refused: ["returned"],
  delivered: [],
  returned: [],
  cancelled: [],
};

export function canTransition(from: OrderStatus, to: OrderStatus): boolean {
  return TRANSITIONS[from].includes(to);
}

export function mergeSettings(partial: Partial<Settings> | undefined): Settings {
  return { ...DEFAULT_SETTINGS, ...(partial ?? {}) };
}
