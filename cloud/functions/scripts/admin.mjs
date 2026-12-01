// Grants or removes the `admin` flag (a Firebase custom claim) that lets an
// account read hat-trick awards and review them (docs/ROADMAP.md "Hat-trick
// rewards"). The admin site's door (Cloudflare Access, README "Admin site")
// is a separate list: add a new admin there too.
//
// From cloud/functions, signed in with `gcloud auth application-default login`
// as an owner of the Firebase project:
//   node scripts/admin.mjs grant someone@example.com
//   node scripts/admin.mjs revoke someone@example.com
//   node scripts/admin.mjs list
// The person signs out and in on the admin site (or waits an hour) for a
// change to reach them.
import { applicationDefault, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";

initializeApp({ credential: applicationDefault(), projectId: "bnp-scorer" });
const auth = getAuth();
const [command, email] = process.argv.slice(2);

async function setAdmin(address, admin) {
  const user = await auth.getUserByEmail(address);
  const claims = { ...(user.customClaims ?? {}) };
  if (admin) claims.admin = true;
  else delete claims.admin;
  await auth.setCustomUserClaims(user.uid, claims);
  console.log(`${address}: admin ${admin ? "granted" : "removed"}.`);
}

if ((command === "grant" || command === "revoke") && email) {
  await setAdmin(email.trim().toLowerCase(), command === "grant");
} else if (command === "list") {
  let page;
  do {
    page = await auth.listUsers(1000, page?.pageToken);
    for (const user of page.users) if (user.customClaims?.admin === true) console.log(user.email ?? user.uid);
  } while (page.pageToken);
} else {
  console.error("Usage: node scripts/admin.mjs grant|revoke <email>, or list");
  process.exit(64);
}
