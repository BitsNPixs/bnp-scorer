// Reviewing what players report on the admin site (docs/ROADMAP.md "Next,
// in order"): Pavilion listings, and published matches. The app's
// "Something wrong? Report it" writes `reports/{id}` (kind, targetId,
// reason, reporterUid, createdAt); an admin dismisses the reports on a
// listing or takes the listing down. Every rule is checked here, not in the
// browser.

/** A report's kind, as the app sends it, and the collection of its listing. */
export const reportKinds = {
  ground: "grounds",
  scorer: "scorers",
  umpire: "umpires",
  academies: "academies",
  boxes: "boxes",
  match: "matches",
} as const;

/**
 * Matches an admin took down, by id (`removedMatches/{matchId}`, written
 * here alone). The scorer's phone publishes a match again on every save, so
 * deleting the published copy is not enough: the rules refuse to create a
 * match listed here.
 */
export const removedMatchesCollection = "removedMatches";
export type ReportKind = keyof typeof reportKinds;

export const maxReviewNote = 300;

export interface ReportReviewRequest {
  kind: ReportKind;
  targetId: string;
  action: "dismiss" | "takeDown";
  note: string | null;
}

/** The fields of a report a review reads. */
export interface ReportDoc {
  id: string;
  status?: unknown;
}

export interface Reviewer {
  uid: string;
  email: string | null;
}

/** A refusal, with the code the callable answers with and words for the admin. */
export class ReportReviewError extends Error {
  constructor(
    readonly code: "invalid-argument" | "failed-precondition",
    message: string,
  ) {
    super(message);
  }
}

// The same limit the rules put on a report's targetId.
const idPattern = /^[A-Za-z0-9_.:-]{1,64}$/;

/** A report nobody has acted on yet: new reports carry no status. */
export const isOpen = (report: { status?: unknown }) => report.status == null || report.status === "open";

/** What the admin site sent, checked and tidied. Throws [ReportReviewError]. */
export function parseReportReview(data: unknown): ReportReviewRequest {
  const d = (data ?? {}) as Record<string, unknown>;
  if (typeof d.kind !== "string" || !Object.hasOwn(reportKinds, d.kind)) {
    throw new ReportReviewError("invalid-argument", "That is not a kind of listing.");
  }
  if (typeof d.targetId !== "string" || !idPattern.test(d.targetId)) {
    throw new ReportReviewError("invalid-argument", "That is not a listing.");
  }
  if (d.action !== "dismiss" && d.action !== "takeDown") {
    throw new ReportReviewError("invalid-argument", "Unknown action.");
  }
  let note: string | null = null;
  if (d.note != null) {
    if (typeof d.note !== "string") throw new ReportReviewError("invalid-argument", "The note is not text.");
    const trimmed = d.note.trim();
    if (trimmed.length > maxReviewNote) {
      throw new ReportReviewError("invalid-argument", `The note is longer than ${maxReviewNote} characters.`);
    }
    note = trimmed || null;
  }
  return { kind: d.kind as ReportKind, targetId: d.targetId, action: d.action, note };
}

/** What one review changes: each open report, and whether the listing goes. */
export interface ReportReviewPlan {
  updates: { id: string; update: Record<string, unknown> }[];
  deleteListing: boolean;
  /**
   * A match taken down, which must also stay down: set even when its
   * published copy is gone already, so it cannot come back.
   */
  blockMatch: boolean;
}

/**
 * Decides how [request] closes the [reports] on one listing. Only open
 * reports change; a listing already gone is not deleted again. Throws
 * [ReportReviewError] when there is nothing open to act on.
 */
export function planReportReview(
  reports: ReportDoc[],
  request: ReportReviewRequest,
  context: { listingExists: boolean; by: Reviewer; now: string },
): ReportReviewPlan {
  const open = reports.filter(isOpen);
  if (open.length === 0) {
    throw new ReportReviewError("failed-precondition", "These reports were already dealt with.");
  }
  const update = {
    status: request.action === "dismiss" ? "dismissed" : "removed",
    reviewedBy: { uid: context.by.uid, email: context.by.email },
    reviewedAt: context.now,
    reviewNote: request.note,
  };
  return {
    updates: open.map((r) => ({ id: r.id, update })),
    deleteListing: request.action === "takeDown" && context.listingExists,
    blockMatch: request.action === "takeDown" && request.kind === "match",
  };
}
