// BNP Scorer's Cloud Functions: pushes sent when Firestore changes, so a
// scorer's phone sends nothing extra and nobody can fake a notification.
// Deploy from the repo root: firebase deploy --only functions (README "Push").
import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";
import { setGlobalOptions } from "firebase-functions/v2";
import { logger } from "firebase-functions";
import { onDocumentCreated, onDocumentWritten } from "firebase-functions/v2/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";

import {
  addedNotice,
  addedPlayerIds,
  type CupDoc,
  cupResultNotice,
  fixtureNotice,
  fixtureOfMatch,
  joinRequestNotice,
  movedFixtures,
  peopleOfFixture,
  type TeamDoc,
} from "./activity.js";
import { deleteAccount } from "./account.js";
import { type AwardDoc, parseReview, planReview, ReviewError } from "./review.js";
import { cloudMessaging, cupsWithMatch, firestoreAccounts, firestoreDevices, firestorePeople } from "./adapters.js";
import { asksForTest, type DeviceDoc, newHighlight, sendHighlight, sendToDevices, sendToUsers, testNotice } from "./push.js";

initializeApp();

// Next to Firestore (Mumbai), and capped so a runaway can never cost much.
setGlobalOptions({ region: "asia-south1", maxInstances: 5 });

/** Firestore timestamps as plain numbers, for comparing. */
function withMillis(data: Record<string, unknown> | undefined): Record<string, unknown> | undefined {
  if (!data) return data;
  const at = data.testRequestedAt;
  return { ...data, testRequestedAt: at instanceof Timestamp ? at.toMillis() : at };
}

/** Settings > Send me a test notification: the app marks its device. */
export const pushTest = onDocumentWritten("pushDevices/{deviceId}", async (event) => {
  const before = withMillis(event.data?.before.data());
  const after = withMillis(event.data?.after.data());
  if (!asksForTest(before, after)) return;
  const outcome = await sendToDevices(
    firestoreDevices(getFirestore()),
    cloudMessaging(getMessaging()),
    [{ id: event.params.deviceId, data: after as unknown as DeviceDoc }],
    testNotice,
  );
  logger.info("test push", { deviceId: event.params.deviceId, ...outcome });
});

/**
 * A ball that made a moment (a wicket, a milestone, the result): its scorer's
 * app published a `highlight` with it, sent here once to the match's
 * followers. Every other write ends at the first check.
 */
export const matchHighlight = onDocumentWritten("matches/{matchId}", async (event) => {
  const after = event.data?.after.data();
  const highlight = newHighlight(event.data?.before.data(), after);
  if (!highlight) return;
  const db = getFirestore();
  const devices = firestoreDevices(db);
  const sender = cloudMessaging(getMessaging());
  const ownerUid = after?.ownerUid as string | undefined;
  const { reached, ...outcome } = await sendHighlight(devices, sender, event.params.matchId, ownerUid, highlight);
  logger.info("match highlight", { matchId: event.params.matchId, kind: highlight.kind, ...outcome });
  if (highlight.kind !== "result") return;
  // A cup match's result also goes to both teams, unless a phone heard it
  // already as a follower.
  for (const cup of await cupsWithMatch(db, event.params.matchId)) {
    const fixture = fixtureOfMatch(cup.data, event.params.matchId);
    if (!fixture) continue;
    const people = await peopleOfFixture(firestorePeople(db), cup.data, fixture);
    const sent = await sendToUsers(devices, sender, people, "cup", cupResultNotice(cup.id, cup.data, fixture, highlight.body), ownerUid, reached);
    logger.info("cup result", { tournamentId: cup.id, fixtureId: fixture.id, ...sent });
  }
});

/** A player asks to join a team: its captain hears. */
export const teamJoinRequest = onDocumentCreated("teams/{teamId}/joins/{playerId}", async (event) => {
  const db = getFirestore();
  const team = (await db.collection("teams").doc(event.params.teamId).get()).data() as TeamDoc | undefined;
  const name = event.data?.get("name");
  if (!team?.ownerUid || typeof name !== "string") return;
  const outcome = await sendToUsers(
    firestoreDevices(db),
    cloudMessaging(getMessaging()),
    [team.ownerUid],
    "team",
    joinRequestNotice(event.params.teamId, team.name ?? "your team", name),
  );
  logger.info("join request", { teamId: event.params.teamId, ...outcome });
});

/** Players added to a published team (a request accepted, or added by number) hear they are in. */
export const teamPlayersAdded = onDocumentWritten("teams/{teamId}", async (event) => {
  const before = event.data?.before.data() as TeamDoc | undefined;
  const after = event.data?.after.data() as TeamDoc | undefined;
  const added = addedPlayerIds(before, after);
  if (added.length === 0 || !after) return;
  const db = getFirestore();
  const people = await firestorePeople(db).ownersOfPlayers(added);
  const outcome = await sendToUsers(
    firestoreDevices(db),
    cloudMessaging(getMessaging()),
    people,
    "team",
    addedNotice(event.params.teamId, after.name ?? "a team", after.ownerName ?? "Your captain"),
    after.ownerUid,
  );
  logger.info("players added", { teamId: event.params.teamId, added: added.length, ...outcome });
});

/** A cup fixture's day or time set or moved: both teams hear. */
export const cupFixtures = onDocumentWritten("tournaments/{tournamentId}", async (event) => {
  const after = event.data?.after.data() as CupDoc | undefined;
  const moved = movedFixtures(event.data?.before.data() as CupDoc | undefined, after);
  if (moved.length === 0 || !after) return;
  const db = getFirestore();
  for (const fixture of moved) {
    const people = await peopleOfFixture(firestorePeople(db), after, fixture);
    const outcome = await sendToUsers(
      firestoreDevices(db),
      cloudMessaging(getMessaging()),
      people,
      "cup",
      fixtureNotice(event.params.tournamentId, after, fixture),
      after.ownerUid,
    );
    logger.info("cup fixture", { tournamentId: event.params.tournamentId, fixtureId: fixture.id, ...outcome });
  }
});


/**
 * Settings › My account › Delete my account. Called by the signed-in app
 * (after it removed the account's photos): deletes the account and what it
 * owns, keeping its matches and cups without its name (account.ts).
 */
export const deleteMyAccount = onCall({ timeoutSeconds: 300 }, async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in again, then delete.");
  const done = await deleteAccount(firestoreAccounts(getFirestore(), getAuth()), uid);
  logger.info("account deleted", done);
  return { deleted: true };
});

/**
 * The admin site's Approve, Reject and Gift sent (review.ts). Only an
 * account with the `admin` custom claim (scripts/admin.mjs) may call it.
 * The award and the server's copy of its match are read in one
 * transaction, so a review never acts on a hat-trick an undo just took
 * back; every review adds an entry to the award's history.
 */
export const reviewAward = onCall(async (request) => {
  const auth = request.auth;
  if (!auth) throw new HttpsError("unauthenticated", "Sign in again.");
  if (auth.token.admin !== true) throw new HttpsError("permission-denied", "Only BNP admins can review.");
  try {
    const review = parseReview(request.data);
    const db = getFirestore();
    const awardRef = db.collection("awards").doc(review.awardId);
    const done = await db.runTransaction(async (tx) => {
      const award = await tx.get(awardRef);
      const data = award.exists ? (award.data() as AwardDoc) : null;
      const matchId = typeof data?.matchId === "string" ? data.matchId : null;
      const view = matchId ? await tx.get(db.collection("matchViews").doc(matchId)) : null;
      const plan = planReview(data, review, {
        matchFinished: view?.get("stage") === "finished",
        by: { uid: auth.uid, email: typeof auth.token.email === "string" ? auth.token.email : null },
        now: new Date().toISOString(),
      });
      tx.update(awardRef, plan.update);
      tx.create(awardRef.collection("history").doc(), plan.history);
      return plan.history.action;
    });
    logger.info("award reviewed", { awardId: review.awardId, action: done, by: auth.uid });
    return { ok: true, action: done };
  } catch (e) {
    if (e instanceof ReviewError) throw new HttpsError(e.code, e.message);
    throw e;
  }
});
