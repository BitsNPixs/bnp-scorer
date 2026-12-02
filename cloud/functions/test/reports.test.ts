import { describe, expect, it } from "vitest";

import {
  isOpen,
  maxReviewNote,
  parseReportReview,
  planReportReview,
  ReportReviewError,
  reportKinds,
} from "../src/reports.js";

const by = { uid: "admin1", email: "admin@example.com" };
const now = "2026-12-01T12:00:00.000Z";
const ground = "0123456789abcdef01234567";

function refused(fn: () => unknown, code: ReportReviewError["code"]) {
  try {
    fn();
  } catch (e) {
    expect(e).toBeInstanceOf(ReportReviewError);
    expect((e as ReportReviewError).code).toBe(code);
    return (e as ReportReviewError).message;
  }
  throw new Error("expected a refusal");
}

describe("what the admin site may send", () => {
  it("takes a dismissal or a take-down, the note trimmed", () => {
    expect(parseReportReview({ kind: "ground", targetId: ground, action: "dismiss" })).toEqual({
      kind: "ground",
      targetId: ground,
      action: "dismiss",
      note: null,
    });
    expect(parseReportReview({ kind: "umpire", targetId: "Uid_28charsAbcdefghijklmnopq", action: "takeDown", note: "  fake  " }).note).toBe(
      "fake",
    );
    expect(parseReportReview({ kind: "boxes", targetId: ground, action: "dismiss", note: "   " }).note).toBeNull();
  });

  it("knows every kind the app reports, and its collection", () => {
    expect(reportKinds).toEqual({
      ground: "grounds",
      scorer: "scorers",
      umpire: "umpires",
      academies: "academies",
      boxes: "boxes",
      match: "matches",
    });
    refused(() => parseReportReview({ kind: "matches", targetId: ground, action: "dismiss" }), "invalid-argument");
    refused(() => parseReportReview({ kind: "toString", targetId: ground, action: "dismiss" }), "invalid-argument");
  });

  it("refuses a bad id, action or note", () => {
    refused(() => parseReportReview({ kind: "ground", targetId: "a/b", action: "dismiss" }), "invalid-argument");
    refused(() => parseReportReview({ kind: "ground", targetId: "x".repeat(65), action: "dismiss" }), "invalid-argument");
    refused(() => parseReportReview({ kind: "ground", targetId: ground, action: "delete" }), "invalid-argument");
    refused(() => parseReportReview({ kind: "ground", targetId: ground, action: "dismiss", note: 5 }), "invalid-argument");
    refused(
      () => parseReportReview({ kind: "ground", targetId: ground, action: "dismiss", note: "x".repeat(maxReviewNote + 1) }),
      "invalid-argument",
    );
    refused(() => parseReportReview(null), "invalid-argument");
  });
});

describe("closing the reports on a listing", () => {
  const reports = [{ id: "r1" }, { id: "r2", status: "open" }, { id: "r3", status: "dismissed" }];

  it("dismisses only the open reports and keeps the listing", () => {
    const plan = planReportReview(reports, { kind: "ground", targetId: ground, action: "dismiss", note: null }, { listingExists: true, by, now });
    expect(plan.deleteListing).toBe(false);
    expect(plan.updates.map((u) => u.id)).toEqual(["r1", "r2"]);
    expect(plan.updates[0].update).toEqual({ status: "dismissed", reviewedBy: by, reviewedAt: now, reviewNote: null });
  });

  it("takes the listing down and marks the reports removed", () => {
    const plan = planReportReview(reports, { kind: "ground", targetId: ground, action: "takeDown", note: "rude photo" }, { listingExists: true, by, now });
    expect(plan.deleteListing).toBe(true);
    expect(plan.updates.every((u) => u.update.status === "removed" && u.update.reviewNote === "rude photo")).toBe(true);
  });

  it("does not delete a listing that is already gone, but still closes its reports", () => {
    const plan = planReportReview(reports, { kind: "ground", targetId: ground, action: "takeDown", note: null }, { listingExists: false, by, now });
    expect(plan.deleteListing).toBe(false);
    expect(plan.updates).toHaveLength(2);
  });

  it("a match taken down is also kept down, even when its copy is gone already", () => {
    const takeDown = { kind: "match", targetId: "hoo6qm4rAbc", action: "takeDown", note: null } as const;
    expect(parseReportReview(takeDown).kind).toBe("match");
    const there = planReportReview(reports, takeDown, { listingExists: true, by, now });
    expect([there.deleteListing, there.blockMatch]).toEqual([true, true]);
    const gone = planReportReview(reports, takeDown, { listingExists: false, by, now });
    expect([gone.deleteListing, gone.blockMatch]).toEqual([false, true]);
    const dismissed = planReportReview(reports, { ...takeDown, action: "dismiss" }, { listingExists: true, by, now });
    expect([dismissed.deleteListing, dismissed.blockMatch]).toEqual([false, false]);
    const ground = planReportReview(reports, { kind: "ground", targetId: "g1", action: "takeDown", note: null }, { listingExists: true, by, now });
    expect(ground.blockMatch, "a listing's owner may add it again").toBe(false);
  });

  it("refuses when nothing is open, so a second click does nothing", () => {
    const message = refused(
      () => planReportReview([{ id: "r3", status: "removed" }], { kind: "ground", targetId: ground, action: "takeDown", note: null }, { listingExists: true, by, now }),
      "failed-precondition",
    );
    expect(message).toContain("already");
    refused(() => planReportReview([], { kind: "ground", targetId: ground, action: "dismiss", note: null }, { listingExists: true, by, now }), "failed-precondition");
  });

  it("treats a report without a status as open", () => {
    expect(isOpen({})).toBe(true);
    expect(isOpen({ status: "open" })).toBe(true);
    expect(isOpen({ status: "dismissed" })).toBe(false);
  });
});
