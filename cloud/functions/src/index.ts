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
  leftNotice,
  movedFixtures,
  peopleOfFixture,
  type TeamDoc,
  withoutLeavers,
} from "./activity.js";
import { deleteAccount } from "./account.js";
import { type AwardDoc, parseReview, planReview, ReviewError } from "./review.js";
import { parseReportReview, planReportReview, removedMatchesCollection, ReportReviewError, reportKinds } from "./reports.js";
import { announcementOf, ClaimError, type GiftAward, hallEntryOf, newsTopic, parseClaim, planClaim, shouldAnnounce } from "./gifts.js";
import { cloudMessaging, cupsWithMatch, firestoreAccounts, firestoreDevices, firestoreNotices, firestorePeople } from "./adapters.js";
import {
  claimStart,
  type MatchDoc,
  peopleOfMatch,
  peopleOfSchedule,
  resultAudience,
  scheduleChange,
  type ScheduleDoc,
  scheduleNotice,
  scheduleNoticeKey,
  startAudiences,
  startDue,
} from "./playing.js";
import { asksForTest, type Audience, type DeviceDoc, newHighlight, sendHighlight, sendToAudiences, sendToDevices, sendToUsers, testNotice } from "./push.js";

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
 * A match published for the first time: the players picked for it hear
 * "You're playing", and the rest of both squads that their team is playing
 * (playing.ts). Once per match, never for an old match published late, and
 * within the scorer's limit for the day.
 */
export const matchStarted = onDocumentCreated("matches/{matchId}", async (event) => {
  const match = event.data?.data() as MatchDoc | undefined;
  const matchId = event.params.matchId;
  const now = new Date();
  if (!match?.ownerUid || !startDue(undefined, match, now)) return;
  const db = getFirestore();
  if (!(await claimStart(firestoreNotices(db), matchId, match.ownerUid, now))) {
    logger.info("match start not announced", { matchId });
    return;
  }
  const people = await peopleOfMatch(firestorePeople(db), matchId, match);
  const outcomes = await sendToAudiences(
    firestoreDevices(db),
    cloudMessaging(getMessaging()),
    startAudiences(matchId, match, people),
    match.ownerUid,
  );
  logger.info("match started", { matchId, ...outcomes });
});

/**
 * A friendly set for later, or moved to another time: both squads hear when
 * and where (playing.ts). Once per time it is set for, and within the
 * scorer's limit for the day, which it shares with match starts.
 */
export const scheduleWritten = onDocumentWritten("schedules/{scheduleId}", async (event) => {
  const after = event.data?.after.data() as ScheduleDoc | undefined;
  const scheduleId = event.params.scheduleId;
  const now = new Date();
  const change = scheduleChange(event.data?.before.data() as ScheduleDoc | undefined, after, now);
  if (!change || !after?.ownerUid) return;
  const db = getFirestore();
  if (!(await claimStart(firestoreNotices(db), scheduleNoticeKey(scheduleId, after), after.ownerUid, now))) {
    logger.info("scheduled match not announced", { scheduleId });
    return;
  }
  const outcome = await sendToUsers(
    firestoreDevices(db),
    cloudMessaging(getMessaging()),
    await peopleOfSchedule(firestorePeople(db), after),
    "team",
    scheduleNotice(scheduleId, after, change),
    after.ownerUid,
  );
  logger.info("scheduled match", { scheduleId, change, ...outcome });
});

/**
 * A ball that made a moment (a wicket, a milestone, the result): its scorer's
 * app published a `highlight` with it, sent here once to the match's
 * followers. Every other write ends at the first check. The result also goes
 * to the match's players and squads, and a cup match's to both teams; a phone
 * hears it once, whichever of these it is in.
 */
export const matchHighlight = onDocumentWritten("matches/{matchId}", async (event) => {
  const after = event.data?.after.data();
  const highlight = newHighlight(event.data?.before.data(), after);
  if (!highlight) return;
  const matchId = event.params.matchId;
  const db = getFirestore();
  const devices = firestoreDevices(db);
  const sender = cloudMessaging(getMessaging());
  const ownerUid = after?.ownerUid as string | undefined;
  const { reached, ...outcome } = await sendHighlight(devices, sender, matchId, ownerUid, highlight);
  logger.info("match highlight", { matchId, kind: highlight.kind, ...outcome });
  if (highlight.kind !== "result") return;
  const people = firestorePeople(db);
  const audiences: Audience[] = [];
  // Only a match whose start was announced: one made before this existed, or
  // past its scorer's limit for the day, stays quiet at the end too.
  if (await firestoreNotices(db).started(matchId)) {
    audiences.push(resultAudience(matchId, await peopleOfMatch(people, matchId, after as MatchDoc), highlight));
  }
  for (const cup of await cupsWithMatch(db, matchId)) {
    const fixture = fixtureOfMatch(cup.data, matchId);
    if (!fixture) continue;
    audiences.push({
      name: `cup:${cup.id}`,
      uids: await peopleOfFixture(people, cup.data, fixture),
      kind: "cup",
      notice: cupResultNotice(cup.id, cup.data, fixture, highlight.body),
    });
  }
  const outcomes = await sendToAudiences(devices, sender, audiences, ownerUid, reached);
  logger.info("match result", { matchId, ...outcomes });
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

/** The players with a leave record on [teamId] (`teams/{id}/leaves/{playerId}`). */
async function leaversOf(teamId: string): Promise<string[]> {
  return (await getFirestore().collection("teams").doc(teamId).collection("leaves").get()).docs.map((doc) => doc.id);
}

/**
 * Takes the players who left off the published team [teamId], reading it
 * fresh so a save that arrives meanwhile is not lost.
 */
async function stripLeavers(teamId: string, leaverIds: string[]): Promise<boolean> {
  const db = getFirestore();
  const ref = db.collection("teams").doc(teamId);
  return db.runTransaction(async (tx) => {
    const team = (await tx.get(ref)).data() as TeamDoc | undefined;
    const change = team ? withoutLeavers(team, leaverIds) : null;
    if (change) tx.update(ref, change);
    return change !== null;
  });
}

/**
 * A player left a team (activity.ts): they come off its published squad at
 * once, and its captain hears. The record stays until the captain's phone
 * has dropped them too.
 */
export const teamLeft = onDocumentCreated("teams/{teamId}/leaves/{playerId}", async (event) => {
  const { teamId, playerId } = event.params;
  const db = getFirestore();
  const team = (await db.collection("teams").doc(teamId).get()).data() as TeamDoc | undefined;
  const name = event.data?.get("name");
  if (!team?.ownerUid) return;
  const removed = await stripLeavers(teamId, [playerId]);
  const outcome = await sendToUsers(
    firestoreDevices(db),
    cloudMessaging(getMessaging()),
    [team.ownerUid],
    "team",
    leftNotice(teamId, team.name ?? "your team", typeof name === "string" && name ? name : "A player"),
  );
  logger.info("player left", { teamId, offSquad: removed, ...outcome });
});

/**
 * Players added to a published team (a request accepted, or added by number)
 * hear they are in. A save from a phone that has not heard of a leaver yet
 * puts them back: they are taken off again, and not told they are in.
 */
export const teamPlayersAdded = onDocumentWritten("teams/{teamId}", async (event) => {
  const before = event.data?.before.data() as TeamDoc | undefined;
  const after = event.data?.after.data() as TeamDoc | undefined;
  if (!after) return;
  const teamId = event.params.teamId;
  const leavers = await leaversOf(teamId);
  if (withoutLeavers(after, leavers)) {
    logger.info("leavers taken off again", { teamId, offSquad: await stripLeavers(teamId, leavers) });
  }
  const added = addedPlayerIds(before, after).filter((id) => !leavers.includes(id));
  if (added.length === 0) return;
  const db = getFirestore();
  const people = await firestorePeople(db).ownersOfPlayers(added);
  const outcome = await sendToUsers(
    firestoreDevices(db),
    cloudMessaging(getMessaging()),
    people,
    "team",
    addedNotice(teamId, after.name ?? "a team", after.ownerName ?? "Your captain"),
    after.ownerUid,
  );
  logger.info("players added", { teamId, added: added.length, ...outcome });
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
      // Once the gift is on its way, the winner's address and number go.
      if (plan.history.action === "giftSent") tx.delete(db.collection("awardClaims").doc(review.awardId));
      return plan.history.action;
    });
    logger.info("award reviewed", { awardId: review.awardId, action: done, by: auth.uid });
    return { ok: true, action: done };
  } catch (e) {
    if (e instanceof ReviewError) throw new HttpsError(e.code, e.message);
    throw e;
  }
});

/**
 * An admin closes the reports on one Pavilion listing or published match
 * (reports.ts): dismisses them, or takes it down. A match taken down is also
 * kept from being published again. Admins only; the reports are kept, marked
 * with who decided, so the console can show what was done.
 */
export const reviewReport = onCall(async (request) => {
  const auth = request.auth;
  if (!auth) throw new HttpsError("unauthenticated", "Sign in again.");
  if (auth.token.admin !== true) throw new HttpsError("permission-denied", "Only BNP admins can review reports.");
  try {
    const review = parseReportReview(request.data);
    const db = getFirestore();
    const listingRef = db.collection(reportKinds[review.kind]).doc(review.targetId);
    const reportsQuery = db.collection("reports").where("kind", "==", review.kind).where("targetId", "==", review.targetId);
    const done = await db.runTransaction(async (tx) => {
      const [reports, listing] = await Promise.all([tx.get(reportsQuery), tx.get(listingRef)]);
      const plan = planReportReview(
        reports.docs.map((d) => ({ id: d.id, status: d.get("status") })),
        review,
        {
          listingExists: listing.exists,
          by: { uid: auth.uid, email: typeof auth.token.email === "string" ? auth.token.email : null },
          now: new Date().toISOString(),
        },
      );
      for (const u of plan.updates) tx.update(db.collection("reports").doc(u.id), u.update);
      if (plan.deleteListing) tx.delete(listingRef);
      if (plan.blockMatch) {
        tx.set(db.collection(removedMatchesCollection).doc(review.targetId), { removedAt: new Date().toISOString(), by: auth.uid });
      }
      return { closed: plan.updates.length, deleted: plan.deleteListing };
    });
    logger.info("reports reviewed", { kind: review.kind, targetId: review.targetId, action: review.action, ...done, by: auth.uid });
    return { ok: true, ...done };
  } catch (e) {
    if (e instanceof ReportReviewError) throw new HttpsError(e.code, e.message);
    throw e;
  }
});

/**
 * Every write to an award (gifts.ts): keeps its public Hall of fame entry in
 * step (there while approved and not taken back), and announces it once to
 * every phone with BNP Scorer news on. `announcedAt` is set in a transaction
 * before sending, so a repeated event never announces twice.
 */
export const awardWritten = onDocumentWritten("awards/{awardId}", async (event) => {
  const id = event.params.awardId;
  const db = getFirestore();
  const after = event.data?.after.exists ? (event.data.after.data() as GiftAward) : null;
  const hallRef = db.collection("hallOfFame").doc(id);
  const entry = hallEntryOf(id, after);
  if (entry) await hallRef.set(entry);
  else await hallRef.delete();

  if (!shouldAnnounce(after)) return;
  const awardRef = db.collection("awards").doc(id);
  const announce = await db.runTransaction(async (tx) => {
    const now = await tx.get(awardRef);
    const award = now.exists ? (now.data() as GiftAward) : null;
    if (!shouldAnnounce(award)) return null;
    tx.update(awardRef, { announcedAt: new Date().toISOString() });
    return award;
  });
  if (!announce) return;
  const words = announcementOf(announce);
  const messageId = await getMessaging().send({
    topic: newsTopic,
    notification: words,
    data: { open: `hall:${id}` },
    android: { priority: "high" },
  });
  logger.info("award announced", { awardId: id, messageId });
});

/**
 * Claim your gift (gifts.ts): the winner, signed in with their confirmed
 * number, sends where to send it. Stored in `awardClaims/{id}`, which only
 * admins read, and deleted once the gift is marked sent.
 */
export const claimGift = onCall(async (request) => {
  const auth = request.auth;
  if (!auth) throw new HttpsError("unauthenticated", "Sign in again.");
  try {
    const claim = parseClaim(request.data);
    const db = getFirestore();
    const awardRef = db.collection("awards").doc(claim.awardId);
    const claimRef = db.collection("awardClaims").doc(claim.awardId);
    await db.runTransaction(async (tx) => {
      const award = await tx.get(awardRef);
      const data = award.exists ? (award.data() as GiftAward) : null;
      const playerId = typeof data?.playerId === "string" ? data.playerId : null;
      const player = playerId ? await tx.get(db.collection("players").doc(playerId)) : null;
      const before = await tx.get(claimRef);
      const plan = planClaim(data, claim, {
        profileOwner: typeof player?.get("ownerUid") === "string" ? player.get("ownerUid") : null,
        caller: { uid: auth.uid, phone: typeof auth.token.phone_number === "string" ? auth.token.phone_number : null },
        now: new Date().toISOString(),
        claimedBefore: before.exists,
      });
      tx.set(claimRef, plan.claim);
      tx.update(awardRef, plan.awardUpdate);
      tx.create(awardRef.collection("history").doc(), plan.history);
    });
    logger.info("gift claimed", { awardId: claim.awardId, by: auth.uid });
    return { ok: true };
  } catch (e) {
    if (e instanceof ClaimError) throw new HttpsError(e.code, e.message);
    throw e;
  }
});
