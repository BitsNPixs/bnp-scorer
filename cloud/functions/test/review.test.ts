import { describe, expect, it } from "vitest";

import { type AwardDoc, maxGift, maxNote, parseReview, planReview, ReviewError } from "../src/review.js";

const by = { uid: "admin1", email: "admin@example.com" };
const now = "2026-12-01T12:00:00.000Z";
const pending: AwardDoc = { status: "pending", withdrawn: false, matchGone: false, matchId: "m1" };
const approved: AwardDoc = { ...pending, status: "approved", giftSent: false };

function refused(fn: () => unknown, code: ReviewError["code"]) {
  try {
    fn();
  } catch (e) {
    expect(e).toBeInstanceOf(ReviewError);
    expect((e as ReviewError).code).toBe(code);
    return (e as ReviewError).message;
  }
  throw new Error("expected a refusal");
}

describe("what the admin site may send", () => {
  it("takes an approval with a gift, trimmed", () => {
    expect(parseReview({ awardId: "m1-sixes-a1-i1-o0b2", action: "approve", gift: "  SS bat " })).toEqual({
      awardId: "m1-sixes-a1-i1-o0b2",
      action: "approve",
      gift: "SS bat",
    });
  });

  it("needs a gift to approve, and a short one", () => {
    expect(refused(() => parseReview({ awardId: "a", action: "approve", gift: "  " }), "invalid-argument")).toContain("gift");
    refused(() => parseReview({ awardId: "a", action: "approve" }), "invalid-argument");
    refused(() => parseReview({ awardId: "a", action: "approve", gift: "x".repeat(maxGift + 1) }), "invalid-argument");
  });

  it("takes a rejection with a listed reason and an optional note", () => {
    expect(parseReview({ awardId: "a", action: "reject", reason: "rulesNotMet" })).toEqual({
      awardId: "a",
      action: "reject",
      reason: "rulesNotMet",
      note: null,
    });
    expect(parseReview({ awardId: "a", action: "reject", reason: "looksFake", note: " odd " })).toMatchObject({ note: "odd" });
  });

  it("refuses an unlisted reason, a long note, and Other without a note", () => {
    refused(() => parseReview({ awardId: "a", action: "reject", reason: "bored" }), "invalid-argument");
    refused(() => parseReview({ awardId: "a", action: "reject", reason: "duplicate", note: "x".repeat(maxNote + 1) }), "invalid-argument");
    expect(refused(() => parseReview({ awardId: "a", action: "reject", reason: "other" }), "invalid-argument")).toContain("note");
  });

  it("takes gift sent as a yes or no only", () => {
    expect(parseReview({ awardId: "a", action: "giftSent", sent: true })).toMatchObject({ sent: true });
    refused(() => parseReview({ awardId: "a", action: "giftSent", sent: "yes" }), "invalid-argument");
  });

  it("refuses a missing or odd award id and an unknown action", () => {
    refused(() => parseReview({ action: "approve", gift: "Bat" }), "invalid-argument");
    refused(() => parseReview({ awardId: "../x", action: "approve", gift: "Bat" }), "invalid-argument");
    refused(() => parseReview({ awardId: "a", action: "delete" }), "invalid-argument");
    refused(() => parseReview(null), "invalid-argument");
  });
});

describe("what a review may do", () => {
  const approve = parseReview({ awardId: "a", action: "approve", gift: "SS bat" });
  const reject = parseReview({ awardId: "a", action: "reject", reason: "looksFake", note: "Seen twice" });
  const sent = parseReview({ awardId: "a", action: "giftSent", sent: true });

  it("approves a pending hat-trick of a finished match, with who and when, in the history too", () => {
    expect(planReview(pending, approve, { matchFinished: true, by, now })).toEqual({
      update: { status: "approved", gift: "SS bat", reviewedBy: by, reviewedAt: now, giftSent: false, giftSentAt: null },
      history: { action: "approved", by, at: now, gift: "SS bat" },
    });
  });

  it("will not approve while the match is live, nor once withdrawn or reviewed", () => {
    expect(refused(() => planReview(pending, approve, { matchFinished: false, by, now }), "failed-precondition")).toContain(
      "finish",
    );
    refused(() => planReview({ ...pending, withdrawn: true }, approve, { matchFinished: true, by, now }), "failed-precondition");
    refused(() => planReview({ ...pending, matchGone: true }, approve, { matchFinished: true, by, now }), "failed-precondition");
    refused(() => planReview(approved, approve, { matchFinished: true, by, now }), "failed-precondition");
    refused(() => planReview({ ...pending, status: "rejected" }, approve, { matchFinished: true, by, now }), "failed-precondition");
  });

  it("rejects a pending one, live or not, keeping the reason and note", () => {
    expect(planReview(pending, reject, { matchFinished: false, by, now })).toEqual({
      update: { status: "rejected", reason: "looksFake", note: "Seen twice", reviewedBy: by, reviewedAt: now },
      history: { action: "rejected", by, at: now, reason: "looksFake", note: "Seen twice" },
    });
    refused(() => planReview(approved, reject, { matchFinished: true, by, now }), "failed-precondition");
  });

  it("marks an approved gift sent and back, never twice the same way", () => {
    expect(planReview(approved, sent, { matchFinished: true, by, now })).toEqual({
      update: { giftSent: true, giftSentAt: now },
      history: { action: "giftSent", by, at: now },
    });
    const unsent = parseReview({ awardId: "a", action: "giftSent", sent: false });
    expect(planReview({ ...approved, giftSent: true }, unsent, { matchFinished: true, by, now })).toEqual({
      update: { giftSent: false, giftSentAt: null },
      history: { action: "giftNotSent", by, at: now },
    });
    refused(() => planReview(approved, unsent, { matchFinished: true, by, now }), "failed-precondition");
    refused(() => planReview(pending, sent, { matchFinished: true, by, now }), "failed-precondition");
  });

  it("says so when the award is gone", () => {
    refused(() => planReview(null, approve, { matchFinished: true, by, now }), "not-found");
  });
});
