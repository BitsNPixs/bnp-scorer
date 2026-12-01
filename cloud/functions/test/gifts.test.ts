import { describe, expect, it } from "vitest";

import {
  announcementOf,
  ClaimError,
  type GiftAward,
  hallEntryOf,
  parseClaim,
  planClaim,
  shouldAnnounce,
  standing,
} from "../src/gifts.js";

const approved: GiftAward = {
  status: "approved",
  withdrawn: false,
  matchGone: false,
  kind: "sixes",
  playerId: "p1",
  playerName: "Siddiq Noor Mohamed",
  teamName: "Team B",
  opponentName: "Team C",
  matchId: "m1",
  over: 8,
  gift: "an SS bat",
  reviewedAt: "2026-12-01T11:28:00.000Z",
  giftSent: false,
};

function refused(fn: () => unknown, code: ClaimError["code"]) {
  try {
    fn();
  } catch (e) {
    expect(e).toBeInstanceOf(ClaimError);
    expect((e as ClaimError).code).toBe(code);
    return (e as ClaimError).message;
  }
  throw new Error("expected a refusal");
}

describe("the Hall of fame", () => {
  it("holds an approved award, names and gift only", () => {
    expect(hallEntryOf("a1", approved)).toEqual({
      awardId: "a1",
      kind: "sixes",
      playerId: "p1",
      playerName: "Siddiq Noor Mohamed",
      teamName: "Team B",
      opponentName: "Team C",
      matchId: "m1",
      over: 8,
      gift: "an SS bat",
      approvedAt: "2026-12-01T11:28:00.000Z",
      claimed: false,
      giftSent: false,
    });
    expect(hallEntryOf("a1", { ...approved, claimedAt: "x", giftSent: true })).toMatchObject({ claimed: true, giftSent: true });
  });

  it("drops one pending, rejected, withdrawn or whose match is gone", () => {
    for (const award of [
      { ...approved, status: "pending" },
      { ...approved, status: "rejected" },
      { ...approved, withdrawn: true },
      { ...approved, matchGone: true },
      null,
      undefined,
    ]) {
      expect(hallEntryOf("a1", award)).toBeNull();
      expect(standing(award)).toBe(false);
    }
  });
});

describe("the announcement", () => {
  it("is made once, for an approved award not announced yet", () => {
    expect(shouldAnnounce(approved)).toBe(true);
    expect(shouldAnnounce({ ...approved, announcedAt: "2026-12-01T11:28:05Z" })).toBe(false);
    expect(shouldAnnounce({ ...approved, status: "pending" })).toBe(false);
    expect(shouldAnnounce({ ...approved, withdrawn: true })).toBe(false);
  });

  it("names the player, the feat, the match and the gift as the admin typed it", () => {
    expect(announcementOf(approved)).toEqual({
      title: "🏆 Hat-trick hero!",
      body: "Siddiq Noor Mohamed hit 6, 6, 6 for Team B v Team C and wins an SS bat from BNP Scorer.",
    });
    expect(announcementOf({ ...approved, kind: "wickets", playerName: "Arjun Patel", teamName: "Team C", opponentName: "Team B", gift: "a ₹2,000 voucher" }).body).toBe(
      "Arjun Patel took three wickets in three balls for Team C v Team B and wins a ₹2,000 voucher from BNP Scorer.",
    );
  });

  it("still reads without a gift, and stays short", () => {
    expect(announcementOf({ ...approved, gift: "" }).body).toContain("wins a gift from BNP Scorer.");
    expect(announcementOf({ ...approved, playerName: "x".repeat(400) }).body.length).toBeLessThanOrEqual(220);
  });
});

describe("a claim", () => {
  const good = {
    awardId: "a1",
    name: "  Siddiq   Noor Mohamed ",
    reach: "whatsapp",
    address: { line1: "12, Church Street", line2: "", town: "Marthandam", pin: "629165", state: "Tamil Nadu" },
  };

  it("is tidied: spaces squeezed, empty optional parts left out", () => {
    expect(parseClaim(good)).toEqual({
      awardId: "a1",
      name: "Siddiq Noor Mohamed",
      reach: "whatsapp",
      address: { line1: "12, Church Street", line2: null, town: "Marthandam", pin: "629165", state: "Tamil Nadu" },
    });
  });

  it("needs a name, a way to reach, a street, a town and a six-digit PIN", () => {
    refused(() => parseClaim({ ...good, name: " " }), "invalid-argument");
    refused(() => parseClaim({ ...good, reach: "email" }), "invalid-argument");
    refused(() => parseClaim({ ...good, address: { ...good.address, line1: "" } }), "invalid-argument");
    refused(() => parseClaim({ ...good, address: { ...good.address, town: undefined } }), "invalid-argument");
    for (const pin of ["62916", "6291650", "029165", "62916a"]) {
      expect(refused(() => parseClaim({ ...good, address: { ...good.address, pin } }), "invalid-argument")).toContain("PIN");
    }
    refused(() => parseClaim({ ...good, address: { ...good.address, line1: "x".repeat(121) } }), "invalid-argument");
    refused(() => parseClaim({ ...good, awardId: "../x" }), "invalid-argument");
  });

  const request = parseClaim(good);
  const winner = { uid: "u1", phone: "+919876543210" };
  const now = "2026-12-01T12:50:00.000Z";

  it("stores the winner's details with the number from their account", () => {
    expect(planClaim(approved, request, { profileOwner: "u1", caller: winner, now, claimedBefore: false })).toEqual({
      claim: {
        awardId: "a1",
        uid: "u1",
        playerId: "p1",
        name: "Siddiq Noor Mohamed",
        phone: "+919876543210",
        reach: "whatsapp",
        address: request.address,
        claimedAt: now,
      },
      awardUpdate: { claimedAt: now },
      history: { action: "claimed", at: now },
    });
    expect(planClaim(approved, request, { profileOwner: "u1", caller: winner, now, claimedBefore: true }).history.action).toBe(
      "claimUpdated",
    );
  });

  it("is only for the winner, with a confirmed number, while the gift stands and is not sent", () => {
    expect(refused(() => planClaim(approved, request, { profileOwner: "u2", caller: winner, now, claimedBefore: false }), "permission-denied")).toContain(
      "Only the player",
    );
    refused(() => planClaim(approved, request, { profileOwner: null, caller: winner, now, claimedBefore: false }), "permission-denied");
    expect(refused(() => planClaim(approved, request, { profileOwner: "u1", caller: { uid: "u1", phone: null }, now, claimedBefore: false }), "failed-precondition")).toContain(
      "Confirm your mobile number",
    );
    refused(() => planClaim({ ...approved, giftSent: true }, request, { profileOwner: "u1", caller: winner, now, claimedBefore: true }), "failed-precondition");
    refused(() => planClaim({ ...approved, withdrawn: true }, request, { profileOwner: "u1", caller: winner, now, claimedBefore: false }), "failed-precondition");
    refused(() => planClaim({ ...approved, status: "pending" }, request, { profileOwner: "u1", caller: winner, now, claimedBefore: false }), "failed-precondition");
    refused(() => planClaim(null, request, { profileOwner: "u1", caller: winner, now, claimedBefore: false }), "not-found");
  });
});
