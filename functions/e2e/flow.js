// End-to-end check of the order flow against the Firebase emulators.
// Run from functions/:  npm run e2e
// Note: the Cloud Tasks emulator runs tasks immediately (it ignores the
// 10-second delay), so this checks the logic of the rounds, not their timing.


const { initializeApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { getFirestore, Timestamp } = require("firebase-admin/firestore");
const assert = require("assert/strict");

const PROJECT = "demo-albab";
initializeApp({ projectId: PROJECT });
const auth = getAuth();
const db = getFirestore();
const FN = `http://127.0.0.1:5001/${PROJECT}/europe-west1`;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function token(uid) {
  const custom = await auth.createCustomToken(uid);
  const r = await fetch("http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=fake",
    { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ token: custom, returnSecureToken: true }) });
  return (await r.json()).idToken;
}
async function call(name, uid, data) {
  const r = await fetch(`${FN}/${name}`, {
    method: "POST",
    headers: { "content-type": "application/json", authorization: `Bearer ${await token(uid)}` },
    body: JSON.stringify({ data }),
  });
  const j = await r.json();
  if (j.error) { const e = new Error(`${name}: ${j.error.message}`); e.status = j.error.status; throw e; }
  return j.result;
}
async function user(uid, phone, role) {
  await auth.createUser({ uid, phoneNumber: phone });
  if (role) await auth.setCustomUserClaims(uid, { role });
}
const near = { lat: 33.3150, lng: 44.3660 };

(async () => {
  await user("admin1", "+9647700000001", "admin");
  await user("m1", "+9647700000002");
  await user("c1", "+9647700000003");
  await user("c2", "+9647700000004");
  await user("c3", "+9647700000005"); // far away

  await db.collection("zones").doc("z1").set({ name: "المنصور", center: { lat: 33.3152, lng: 44.3366 }, active: true });

  await call("registerMerchant", "m1", { name: "مطعم الباب", category: "restaurant", location: near, address: "الكرادة" });
  const p = (uid, n) => `uploads/${uid}/${n}`;
  for (const c of ["c1", "c2", "c3"]) {
    await call("registerCourier", c, {
      name: `مندوب ${c} التجربة`, pledgeAccepted: true,
      nationalIdFrontPath: p(c, "a"), nationalIdBackPath: p(c, "b"), residenceCardPath: p(c, "r"),
      selfiePath: p(c, "s"), signaturePath: p(c, "sig"),
    });
  }
  // Pending merchant cannot create orders.
  await assert.rejects(call("createOrder", "m1", { zoneId: "z1", customerPhone: "+9647711111111", itemsPrice: 15000 }), /غير مفعّل/);

  for (const [col, uid] of [["merchants", "m1"], ["couriers", "c1"], ["couriers", "c2"], ["couriers", "c3"]]) {
    await call("setAccountStatus", "admin1", { collection: col, uid, status: "active" });
  }
  // Non-admin cannot top up; below-minimum rejected.
  await assert.rejects(call("topUpWallet", "c1", { courierId: "c1", amount: 10000, method: "cash" }), /صلاحية/);
  await assert.rejects(call("topUpWallet", "admin1", { courierId: "c1", amount: 5000, method: "cash" }), /10000/);
  await call("topUpWallet", "admin1", { courierId: "c1", amount: 10000, method: "zain_cash" });
  await call("topUpWallet", "admin1", { courierId: "c2", amount: 10000, method: "cash" });
  await call("topUpWallet", "admin1", { courierId: "c3", amount: 10000, method: "cash" });

  // Courier with no balance cannot go online.
  await user("c4", "+9647700000006");
  await call("registerCourier", "c4", { name: "مندوب بلا رصيد", pledgeAccepted: true,
    nationalIdFrontPath: p("c4", "a"), nationalIdBackPath: p("c4", "b"), residenceCardPath: p("c4", "r"), selfiePath: p("c4", "s"), signaturePath: p("c4", "sig") });
  await call("setAccountStatus", "admin1", { collection: "couriers", uid: "c4", status: "active" });
  await assert.rejects(call("courierHeartbeat", "c4", { online: true, location: near }), /رصيدك نفد/);

  await call("courierHeartbeat", "c1", { online: true, location: { lat: 33.316, lng: 44.367 } });
  await call("courierHeartbeat", "c2", { online: true, location: { lat: 33.320, lng: 44.370 } });
  await call("courierHeartbeat", "c3", { online: true, location: { lat: 33.6, lng: 44.9 } }); // ~60 km

  // ---- Order 1: delivered ----
  const o1 = await call("createOrder", "m1", { zoneId: "z1", customerPhone: "+9647711111111", itemsPrice: 15000, notes: "2 برگر" });
  console.log("order1", o1);
  assert.equal(o1.deliveryFee, 2000); // ~2.7 km -> first band
  let offers = await db.collection("offers").where("orderId", "==", o1.orderId).get();
  const offered = offers.docs.map((d) => d.get("courierId")).sort();
  assert.deepEqual(offered, ["c1", "c2"], "far courier c3 must not get the offer");

  await call("acceptOffer", "c1", { orderId: o1.orderId });
  await assert.rejects(call("acceptOffer", "c2", { orderId: o1.orderId }), /مندوب آخر|انتهى/);
  offers = await db.collection("offers").where("orderId", "==", o1.orderId).get();
  const st = Object.fromEntries(offers.docs.map((d) => [d.get("courierId"), d.get("status")]));
  assert.deepEqual(st, { c1: "accepted", c2: "taken" });

  await assert.rejects(call("markDelivered", "c1", { orderId: o1.orderId }), /لا يمكن/);
  await call("markPickedUp", "c1", { orderId: o1.orderId });
  const d1 = await call("markDelivered", "c1", { orderId: o1.orderId });
  assert.equal(d1.balance, 9750);
  assert.equal((await db.doc("couriers/c1").get()).get("activeOrderId"), null);

  // ---- Order 2: refused by customer, no commission ----
  const o2 = await call("createOrder", "m1", { zoneId: "z1", customerPhone: "07722222222", itemsPrice: 8000 });
  await call("acceptOffer", "c2", { orderId: o2.orderId });
  await call("markPickedUp", "c2", { orderId: o2.orderId });
  await call("markRefused", "c2", { orderId: o2.orderId, reason: "الزبون لا يرد" });
  // Busy courier (returning order) cannot accept other work: not offered.
  await call("confirmReturn", "m1", { orderId: o2.orderId });
  const c2 = (await db.doc("couriers/c2").get()).data();
  assert.equal(c2.balance, 10000);
  assert.equal(c2.activeOrderId, null);
  assert.equal((await db.doc(`orders/${o2.orderId}`).get()).get("status"), "returned");

  // ---- Order 3: offer times out for everyone -> next rounds -> no_courier ----
  const o3 = await call("createOrder", "m1", { zoneId: "z1", customerPhone: "07733333333", itemsPrice: 5000 });
  const t0 = Date.now();
  let status;
  for (let i = 0; i < 90; i++) {
    await sleep(1000);
    status = (await db.doc(`orders/${o3.orderId}`).get()).get("status");
    if (status !== "searching") break;
  }
  console.log("order3 ended as", status, "after", Math.round((Date.now() - t0) / 1000), "s");
  assert.equal(status, "no_courier");
  offers = await db.collection("offers").where("orderId", "==", o3.orderId).get();
  assert.ok(offers.docs.every((d) => d.get("status") === "expired"), "all offers expired");
  // Late accept is refused.
  await assert.rejects(call("acceptOffer", "c1", { orderId: o3.orderId }));
  // Retry then cancel.
  await call("retryDispatch", "m1", { orderId: o3.orderId });
  await call("cancelOrder", "m1", { orderId: o3.orderId });
  offers = await db.collection("offers").where("orderId", "==", o3.orderId).where("status", "==", "pending").get();
  assert.equal(offers.size, 0);

  // ---- Wallet ledger ----
  const tx = await db.collection("walletTransactions").where("courierId", "==", "c1").get();
  const types = tx.docs.map((d) => `${d.get("type")}:${d.get("amount")}`).sort();
  assert.deepEqual(types, ["commission:-250", "topup:10000"]);

  console.log("ALL E2E CHECKS PASSED");
  process.exit(0);
})().catch((e) => { console.error("E2E FAILED:", e); process.exit(1); });
