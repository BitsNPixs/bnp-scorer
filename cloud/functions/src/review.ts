// Reviewing a hat-trick award on the admin site (docs/ROADMAP.md "Hat-trick
// rewards", step 3): what an admin may do to `awards/{id}` and what is kept
// in its history. The server (cloud/api) writes what happened; only this
// writes the review, so every rule is checked here, not in the browser.

/** Why an admin rejects, as stored; the admin site words them. */
export const rejectReasons = ["looksFake", "rulesNotMet", "duplicate", "other"] as const;
export type RejectReason = (typeof rejectReasons)[number];

export const maxGift = 120;
export const maxNote = 300;

export type ReviewRequest =
  | { awardId: string; action: "approve"; gift: string }
  | { awardId: string; action: "reject"; reason: RejectReason; note: string | null }
  | { awardId: string; action: "giftSent"; sent: boolean };

/** The fields of an award a review reads. */
export interface AwardDoc {
  status?: unknown;
  withdrawn?: unknown;
  matchGone?: unknown;
  matchId?: unknown;
  giftSent?: unknown;
}

export interface Reviewer {
  uid: string;
  email: string | null;
}

/** A refusal, with the code the callable answers with and words for the admin. */
export class ReviewError extends Error {
  constructor(
    readonly code: "invalid-argument" | "not-found" | "failed-precondition",
    message: string,
  ) {
    super(message);
  }
}

const idPattern = /^[A-Za-z0-9_-]{1,300}$/;

function text(value: unknown, max: number, what: string): string {
  if (typeof value !== "string") throw new ReviewError("invalid-argument", `${what} is missing.`);
  const trimmed = value.trim();
  if (trimmed.length > max) throw new ReviewError("invalid-argument", `${what} is longer than ${max} characters.`);
  return trimmed;
}

/** What the admin site sent, checked and tidied. Throws [ReviewError]. */
export function parseReview(data: unknown): ReviewRequest {
  const d = (data ?? {}) as Record<string, unknown>;
  if (typeof d.awardId !== "string" || !idPattern.test(d.awardId)) {
    throw new ReviewError("invalid-argument", "That is not an award.");
  }
  const awardId = d.awardId;
  switch (d.action) {
    case "approve": {
      const gift = text(d.gift, maxGift, "The gift");
      if (!gift) throw new ReviewError("invalid-argument", "Say what the gift is before approving.");
      return { awardId, action: "approve", gift };
    }
    case "reject": {
      if (!rejectReasons.includes(d.reason as RejectReason)) {
        throw new ReviewError("invalid-argument", "Pick a reason.");
      }
      const note = d.note == null ? "" : text(d.note, maxNote, "The note");
      if (d.reason === "other" && !note) throw new ReviewError("invalid-argument", "Say why in the note.");
      return { awardId, action: "reject", reason: d.reason as RejectReason, note: note || null };
    }
    case "giftSent":
      if (typeof d.sent !== "boolean") throw new ReviewError("invalid-argument", "Say whether the gift was sent.");
      return { awardId, action: "giftSent", sent: d.sent };
    default:
      throw new ReviewError("invalid-argument", "Unknown action.");
  }
}

/** The changes to the award and the history entry one review makes. */
export interface ReviewPlan {
  update: Record<string, unknown>;
  history: Record<string, unknown>;
}

/**
 * Decides whether [request] may change [award] (null: gone) and how.
 * [matchFinished] is read from the server's copy of the match at the same
 * moment. Throws [ReviewError] for anything not allowed.
 */
export function planReview(
  award: AwardDoc | null,
  request: ReviewRequest,
  context: { matchFinished: boolean; by: Reviewer; now: string },
): ReviewPlan {
  if (!award) throw new ReviewError("not-found", "This hat-trick is no longer there.");
  const by = { uid: context.by.uid, email: context.by.email };
  const at = context.now;
  switch (request.action) {
    case "approve":
      if (award.status !== "pending") throw new ReviewError("failed-precondition", "Only a hat-trick to review can be approved.");
      if (award.withdrawn === true || award.matchGone === true) {
        throw new ReviewError("failed-precondition", "The scorer took this hat-trick back.");
      }
      if (!context.matchFinished) {
        throw new ReviewError("failed-precondition", "Wait for the match to finish: an undo can still take it back.");
      }
      return {
        update: { status: "approved", gift: request.gift, reviewedBy: by, reviewedAt: at, giftSent: false, giftSentAt: null },
        history: { action: "approved", by, at, gift: request.gift },
      };
    case "reject":
      if (award.status !== "pending") throw new ReviewError("failed-precondition", "Only a hat-trick to review can be rejected.");
      return {
        update: { status: "rejected", reason: request.reason, note: request.note, reviewedBy: by, reviewedAt: at },
        history: { action: "rejected", by, at, reason: request.reason, note: request.note },
      };
    case "giftSent":
      if (award.status !== "approved") throw new ReviewError("failed-precondition", "Only an approved hat-trick has a gift.");
      if ((award.giftSent === true) === request.sent) {
        throw new ReviewError("failed-precondition", request.sent ? "Already marked sent." : "Already marked not sent.");
      }
      return {
        update: { giftSent: request.sent, giftSentAt: request.sent ? at : null },
        history: { action: request.sent ? "giftSent" : "giftNotSent", by, at },
      };
  }
}
