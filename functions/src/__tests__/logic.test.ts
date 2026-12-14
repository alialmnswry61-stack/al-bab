import { test } from "node:test";
import assert from "node:assert/strict";
import {
  baghdadDayKey, baghdadWeekKey, canReceiveOrders, canTransition, creditedOnlineSeconds,
  DEFAULT_SETTINGS as S, distanceKm, feeForDistance, reviewDay, validateTopUp,
} from "../logic";

test("distance between two Baghdad points is about right", () => {
  // Tahrir Square -> Al-Mansour, roughly 6.5 km
  const km = distanceKm({ lat: 33.3406, lng: 44.4009 }, { lat: 33.3152, lng: 44.3366 });
  assert.ok(km > 5.5 && km < 7.5, `got ${km}`);
});

test("fee bands pick the first band that covers the distance", () => {
  assert.equal(feeForDistance(0, S.feeBands), 2000);
  assert.equal(feeForDistance(3, S.feeBands), 2000);
  assert.equal(feeForDistance(3.1, S.feeBands), 3000);
  assert.equal(feeForDistance(15, S.feeBands), 5000);
  assert.equal(feeForDistance(15.1, S.feeBands), null);
});

test("wallet: 10,000 IQD covers exactly 40 orders, then locks", () => {
  let balance = 10000;
  let orders = 0;
  while (canReceiveOrders(balance, S)) {
    balance -= S.commissionPerOrder;
    orders++;
  }
  assert.equal(orders, 40);
  assert.equal(balance, 0);
  assert.equal(canReceiveOrders(249, S), false);
});

test("top-up must be at least 10,000 IQD", () => {
  assert.equal(validateTopUp(10000, S), null);
  assert.equal(validateTopUp(25000, S), null);
  assert.notEqual(validateTopUp(9999, S), null);
  assert.notEqual(validateTopUp(10000.5, S), null);
});

test("Baghdad day key rolls over at 21:00 UTC", () => {
  assert.equal(baghdadDayKey(new Date("2026-12-13T20:59:00Z")), "2026-12-13");
  assert.equal(baghdadDayKey(new Date("2026-12-13T21:00:00Z")), "2026-12-14");
});

test("week starts on Saturday", () => {
  // 2026-12-12 is a Saturday
  assert.equal(baghdadWeekKey(new Date("2026-12-12T10:00:00Z")), "2026-12-12");
  assert.equal(baghdadWeekKey(new Date("2026-12-18T10:00:00Z")), "2026-12-12"); // Friday
  assert.equal(baghdadWeekKey(new Date("2026-12-18T21:30:00Z")), "2026-12-19"); // Sat 00:30 Baghdad
});

test("heartbeat gaps are capped", () => {
  assert.equal(creditedOnlineSeconds(null, 1000), 0);
  assert.equal(creditedOnlineSeconds(0, 60_000), 60);
  assert.equal(creditedOnlineSeconds(0, 3_600_000), 120);
});

test("4th warning in a week brings a fine", () => {
  const short = 5 * 3600;
  let count = 0;
  const fines: boolean[] = [];
  for (let i = 0; i < 5; i++) {
    const r = reviewDay(short, count, S);
    count = r.weeklyWarnings;
    fines.push(r.fine);
  }
  assert.deepEqual(fines, [false, false, false, true, true]);
  assert.deepEqual(reviewDay(6 * 3600, 3, S), { warn: false, weeklyWarnings: 3, fine: false });
});

test("order state machine", () => {
  assert.ok(canTransition("searching", "accepted"));
  assert.ok(canTransition("picked_up", "refused"));
  assert.ok(canTransition("refused", "returned"));
  assert.ok(!canTransition("picked_up", "cancelled"));
  assert.ok(!canTransition("delivered", "refused"));
});
