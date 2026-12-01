// Hat-trick gifts after approval (docs/ROADMAP.md "Hat-trick rewards",
// step 4): the Hall of fame everyone can read, the announcement to every
// phone that wants BNP Scorer news, and the winner's claim with where to
// send the gift. Plain rules here; the Firebase calls are in index.ts.

/** The push topic every phone with BNP Scorer news on is subscribed to. */
export const newsTopic = "announcements";

/** The fields of an award these rules read (cloud/api writes what happened). */
export interface GiftAward {
  status?: unknown;
  withdrawn?: unknown;
  matchGone?: unknown;
  kind?: unknown;
  playerId?: unknown;
  playerName?: unknown;
  teamName?: unknown;
  opponentName?: unknown;
  matchId?: unknown;
  over?: unknown;
  gift?: unknown;
  reviewedAt?: unknown;
  announcedAt?: unknown;
  claimedAt?: unknown;
  giftSent?: unknown;
}

const str = (v: unknown) => (typeof v === "string" ? v : "");

/** Approved and not taken back since: shown, announced and claimable. */
export function standing(award: GiftAward | undefined | null): boolean {
  return !!award && award.status === "approved" && award.withdrawn !== true && award.matchGone !== true;
}

/**
 * The public Hall of fame entry for an award (`hallOfFame/{id}`, readable by
 * everyone), or null when it should not be there. Names and the gift only:
 * nothing about the claim beyond whether it was made.
 */
export function hallEntryOf(id: string, award: GiftAward | undefined | null): Record<string, unknown> | null {
  if (!standing(award)) return null;
  const a = award as GiftAward;
  return {
    awardId: id,
    kind: str(a.kind),
    playerId: str(a.playerId),
    playerName: str(a.playerName),
    teamName: str(a.teamName),
    opponentName: str(a.opponentName),
    matchId: str(a.matchId),
    over: typeof a.over === "number" ? a.over : null,
    gift: str(a.gift),
    approvedAt: str(a.reviewedAt),
    claimed: typeof a.claimedAt === "string",
    giftSent: a.giftSent === true,
  };
}

/** Whether this write is the one that should announce the award. */
export function shouldAnnounce(award: GiftAward | undefined | null): boolean {
  return standing(award) && !(award as GiftAward).announcedAt;
}

/** The announcement's words, as the owner approved them (2026-12-01). */
export function announcementOf(award: GiftAward): { title: string; body: string } {
  const who = str(award.playerName) || "A player";
  const game = `${str(award.teamName)} v ${str(award.opponentName)}`;
  const gift = str(award.gift).trim();
  const wins = gift ? ` and wins ${gift} from BNP Scorer` : " and wins a gift from BNP Scorer";
  const feat = award.kind === "sixes" ? "hit 6, 6, 6" : "took three wickets in three balls";
  return { title: "🏆 Hat-trick hero!", body: clip(`${who} ${feat} for ${game}${wins}.`, 220) };
}

function clip(text: string, max: number): string {
  return text.length <= max ? text : `${text.slice(0, max - 1)}…`;
}

// ---- the winner's claim -------------------------------------------------

export const reachBy = ["whatsapp", "call"] as const;
export type ReachBy = (typeof reachBy)[number];

export interface ClaimRequest {
  awardId: string;
  name: string;
  reach: ReachBy;
  address: { line1: string; line2: string | null; town: string; pin: string; state: string | null };
}

/** A refusal, with the callable's code and words for the player. */
export class ClaimError extends Error {
  constructor(
    readonly code: "invalid-argument" | "not-found" | "failed-precondition" | "permission-denied",
    message: string,
  ) {
    super(message);
  }
}

function field(value: unknown, max: number, what: string, required: boolean): string | null {
  if (value == null || (typeof value === "string" && !value.trim())) {
    if (required) throw new ClaimError("invalid-argument", `${what} is needed.`);
    return null;
  }
  if (typeof value !== "string") throw new ClaimError("invalid-argument", `${what} is not text.`);
  const trimmed = value.trim().replace(/\s+/g, " ");
  if (trimmed.length > max) throw new ClaimError("invalid-argument", `${what} is longer than ${max} characters.`);
  return trimmed;
}

/** What the app sent, checked and tidied. Throws [ClaimError]. */
export function parseClaim(data: unknown): ClaimRequest {
  const d = (data ?? {}) as Record<string, unknown>;
  if (typeof d.awardId !== "string" || !/^[A-Za-z0-9_-]{1,300}$/.test(d.awardId)) {
    throw new ClaimError("invalid-argument", "That is not a gift.");
  }
  if (!reachBy.includes(d.reach as ReachBy)) throw new ClaimError("invalid-argument", "Say how BNP should reach you.");
  const a = (d.address ?? {}) as Record<string, unknown>;
  const pin = field(a.pin, 6, "The PIN code", true)!;
  if (!/^[1-9][0-9]{5}$/.test(pin)) throw new ClaimError("invalid-argument", "The PIN code is six digits.");
  return {
    awardId: d.awardId,
    name: field(d.name, 60, "Your name", true)!,
    reach: d.reach as ReachBy,
    address: {
      line1: field(a.line1, 120, "House and street", true)!,
      line2: field(a.line2, 120, "Area or landmark", false),
      town: field(a.town, 60, "Town or city", true)!,
      pin,
      state: field(a.state, 40, "State", false),
    },
  };
}

export interface ClaimPlan {
  claim: Record<string, unknown>;
  awardUpdate: Record<string, unknown>;
  history: Record<string, unknown>;
}

/**
 * Whether [caller] may claim [award] and what is stored. Only the player who
 * owns the award's profile, signed in with their confirmed number, may
 * claim; the number is the one on their account, never typed. A claim can
 * be corrected until the gift is sent.
 */
export function planClaim(
  award: GiftAward | null,
  request: ClaimRequest,
  context: { profileOwner: string | null; caller: { uid: string; phone: string | null }; now: string; claimedBefore: boolean },
): ClaimPlan {
  if (!award) throw new ClaimError("not-found", "This gift is no longer there.");
  if (!standing(award)) throw new ClaimError("failed-precondition", "This gift cannot be claimed.");
  if (award.giftSent === true) throw new ClaimError("failed-precondition", "This gift has already been sent.");
  if (!context.profileOwner || context.profileOwner !== context.caller.uid) {
    throw new ClaimError("permission-denied", "Only the player who won can claim this gift.");
  }
  if (!context.caller.phone) {
    throw new ClaimError("failed-precondition", "Confirm your mobile number first, so BNP can reach you.");
  }
  return {
    claim: {
      awardId: request.awardId,
      uid: context.caller.uid,
      playerId: str(award.playerId),
      name: request.name,
      phone: context.caller.phone,
      reach: request.reach,
      address: request.address,
      claimedAt: context.now,
    },
    awardUpdate: { claimedAt: context.now },
    history: { action: context.claimedBefore ? "claimUpdated" : "claimed", at: context.now },
  };
}
