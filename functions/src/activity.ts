import { onCall, HttpsError } from "firebase-functions/https";
import { onSchedule } from "firebase-functions/scheduler";
import { logger } from "firebase-functions";
import {
  db, FieldValue, Timestamp, loadSettings, requireActive, requireLatLng, requireRole,
} from "./common";
import {
  baghdadDayKey, baghdadWeekKey, canReceiveOrders, creditedOnlineSeconds, reviewDay,
} from "./logic";
import { pushToUser } from "./notify";

/**
 * The courier app calls this when going online/offline and every 60 seconds
 * while online. It stores the location and adds online time for the day.
 */
export const courierHeartbeat = onCall(async (req) => {
  const uid = requireRole(req, "courier");
  const wantOnline = req.data?.online === true;
  const location = req.data?.location ? requireLatLng(req.data.location, "الموقع") : null;
  const courierRef = db.collection("couriers").doc(uid);
  const now = new Date();

  return db.runTransaction(async (tx) => {
    const settings = await loadSettings(tx);
    const courier = await requireActive("couriers", uid, tx);
    const dayRef = db.collection("activityDays").doc(`${uid}_${baghdadDayKey(now)}`);
    const day = await tx.get(dayRef);

    if (wantOnline && !canReceiveOrders(courier.balance ?? 0, settings)) {
      tx.update(courierRef, { online: false });
      throw new HttpsError("failed-precondition", "رصيدك نفد، اشحن محفظتك لتعمل");
    }

    const last = courier.lastSeenAt as Timestamp | null;
    const credit = courier.online ? creditedOnlineSeconds(last?.toMillis() ?? null, now.getTime()) : 0;
    if (credit > 0) {
      if (day.exists) {
        tx.update(dayRef, { onlineSeconds: FieldValue.increment(credit) });
      } else {
        tx.set(dayRef, { courierId: uid, day: baghdadDayKey(now), onlineSeconds: credit });
      }
    }
    tx.update(courierRef, {
      online: wantOnline,
      lastSeenAt: Timestamp.fromDate(now),
      ...(location ? { location } : {}),
    });
    const todaySeconds = (day.get("onlineSeconds") ?? 0) + credit;
    return { online: wantOnline, todaySeconds, requiredSeconds: settings.minDailyOnlineHours * 3600 };
  });
});

/**
 * Runs every night at 00:10 Baghdad time. A courier who was online less than
 * the minimum yesterday gets a warning; warnings reset each week (Saturday).
 * At the configured number of warnings a fine is deducted from the wallet.
 */
export const dailyActivityReview = onSchedule(
  { schedule: "10 0 * * *", timeZone: "Asia/Baghdad" },
  async () => {
    const settings = await loadSettings();
    const yesterday = new Date(Date.now() - 24 * 3600 * 1000);
    const dayKey = baghdadDayKey(yesterday);
    const weekKey = baghdadWeekKey(yesterday);
    // Day start in UTC: Baghdad midnight is 21:00 UTC the previous day.
    const dayStartMs = Date.parse(`${dayKey}T00:00:00+03:00`);

    const couriers = await db.collection("couriers").where("status", "==", "active").get();
    for (const c of couriers.docs) {
      const approvedAt = c.get("approvedAt") as Timestamp | undefined;
      if (approvedAt && approvedAt.toMillis() > dayStartMs) continue; // not a full day yet

      const reviewRef = db.collection("activityDays").doc(`${c.id}_${dayKey}`);
      await db.runTransaction(async (tx) => {
        const [courierSnap, daySnap] = await Promise.all([tx.get(c.ref), tx.get(reviewRef)]);
        if (daySnap.get("reviewed") === true) return; // already processed (retry)
        const warnings = courierSnap.get("warnings") ?? { weekKey: "", count: 0 };
        const before = warnings.weekKey === weekKey ? warnings.count : 0;
        const result = reviewDay(daySnap.get("onlineSeconds") ?? 0, before, settings);

        const dayUpdate = { courierId: c.id, day: dayKey, reviewed: true, warned: result.warn, fined: result.fine };
        if (daySnap.exists) tx.update(reviewRef, dayUpdate);
        else tx.set(reviewRef, { ...dayUpdate, onlineSeconds: 0 });

        if (!result.warn) return;
        const courierUpdate: Record<string, unknown> = {
          warnings: { weekKey, count: result.weeklyWarnings },
        };
        if (result.fine) {
          const balanceAfter = (courierSnap.get("balance") ?? 0) - settings.fineAmount;
          courierUpdate.balance = balanceAfter;
          if (!canReceiveOrders(balanceAfter, settings)) courierUpdate.online = false;
          tx.set(db.collection("walletTransactions").doc(), {
            courierId: c.id, type: "fine", amount: -settings.fineAmount, balanceAfter,
            orderId: null, note: `غرامة قلة ساعات العمل (${dayKey})`,
            createdBy: "system", createdAt: FieldValue.serverTimestamp(),
          });
        }
        tx.update(c.ref, courierUpdate);
      }).then(async () => {
        const after = (await reviewRef.get()).data();
        if (!after?.warned) return;
        const count = (await c.ref.get()).get("warnings.count");
        const left = settings.warningsBeforeFine - count;
        const body = after.fined
          ? `اشتغلت أقل من ${settings.minDailyOnlineHours} ساعات أمس. خُصمت غرامة ${settings.fineAmount} دينار من محفظتك.`
          : `إنذار ${count}: اشتغلت أقل من ${settings.minDailyOnlineHours} ساعات أمس. بعد ${left} إنذار ستُخصم غرامة ${settings.fineAmount} دينار.`;
        await pushToUser("couriers", c.id, "إنذار ساعات العمل", body);
      }).catch((err) => logger.error("review failed", { courier: c.id, err }));
    }
  },
);
