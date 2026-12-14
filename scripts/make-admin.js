// Gives an existing user (signed in once with their phone) the admin role.
// Usage: GOOGLE_APPLICATION_CREDENTIALS=service-account.json node scripts/make-admin.js +9647XXXXXXXXX
const path = require("path");
const { initializeApp, applicationDefault } = require(path.join(__dirname, "../functions/node_modules/firebase-admin/app"));
const { getAuth } = require(path.join(__dirname, "../functions/node_modules/firebase-admin/auth"));

const phone = process.argv[2];
if (!phone) {
  console.error("Usage: node scripts/make-admin.js +9647XXXXXXXXX");
  process.exit(1);
}
initializeApp({ credential: applicationDefault() });
getAuth()
  .getUserByPhoneNumber(phone)
  .then((u) => getAuth().setCustomUserClaims(u.uid, { role: "admin" }).then(() => u))
  .then((u) => console.log(`Admin role set for ${u.uid}. Sign out and in again in the admin panel.`))
  .catch((e) => { console.error(e.message); process.exit(1); });
