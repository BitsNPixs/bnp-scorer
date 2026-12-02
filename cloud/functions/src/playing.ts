// "You're playing" (docs/ROADMAP.md "Notifications"): the players picked for
// a published match, and the rest of both squads, hear when it starts and how
// it ended. Who to tell and what to say, from the documents the app already
// publishes; Firestore comes in through PeopleStore and NoticeLog
// (adapters.ts), so every rule here is tested with fakes.
import { indiaTime, type PeopleStore, type TeamDoc } from "./activity.js";
import { type Audience, type Highlight, highlightNotice, type Notice } from "./push.js";

/** The fields of `matches/{id}` used here; the names are the app's storage format. */
export interface MatchDoc {
  setup?: {
    teamA?: TeamDoc;
    teamB?: TeamDoc;
    rules?: { oversPerInnings?: number };
    venue?: string | null;
  };
  createdAt?: string;
  ownerUid?: string;
  ownerName?: string;
  playerIds?: string[];
  highlight?: { kind?: string };
}

/**
 * A match tells its players it started only while it is this new. A match
 * published long after it was made (a backup restored, a scorer signing in
 * again) is old news, not a start.
 */
export const startWindowMs = 6 * 60 * 60 * 1000;

/** The most matches one scorer's account may announce in a day. */
export const startsPerDay = 20;

const dayMs = 24 * 60 * 60 * 1000;

/** The match's two sides, when both are there. */
function sidesOf(match: MatchDoc | undefined): [TeamDoc, TeamDoc] | null {
  const a = match?.setup?.teamA;
  const b = match?.setup?.teamB;
  return a && b ? [a, b] : null;
}

/**
 * Whether a write to `matches/{id}` is a match starting: published for the
 * first time, made within [startWindowMs], and not over already.
 */
export function startDue(before: MatchDoc | undefined, after: MatchDoc | undefined, now: Date): boolean {
  if (before || !after || !sidesOf(after) || after.highlight?.kind === "result") return false;
  const made = Date.parse(after.createdAt ?? "");
  return Number.isFinite(made) && now.getTime() - made < startWindowMs;
}

/** What was announced, kept by the server alone (`matchNotices/{matchId}`). */
export interface NoticeLog {
  /** How many matches [ownerUid] announced since [sinceIso]. */
  startsSince(ownerUid: string, sinceIso: string): Promise<number>;
  /** Records that [matchId] was announced; false when it already was. */
  markStart(matchId: string, ownerUid: string, atIso: string): Promise<boolean>;
  /** Whether [matchId] was announced to its players. */
  started(matchId: string): Promise<boolean>;
}

/**
 * Takes the one chance to announce [matchId]: false when it was announced
 * before (the same event delivered twice), or its scorer has announced
 * [startsPerDay] matches in the last day, so nobody can use matches to send
 * a stream of pushes to a player they name.
 */
export async function claimStart(log: NoticeLog, matchId: string, ownerUid: string, now: Date): Promise<boolean> {
  const since = new Date(now.getTime() - dayMs).toISOString();
  if ((await log.startsSince(ownerUid, since)) >= startsPerDay) return false;
  return log.markStart(matchId, ownerUid, now.toISOString());
}

/** A side of the match and the accounts of its squad who were not picked. */
export interface Squad {
  team: TeamDoc;
  opponent: TeamDoc;
  uids: string[];
}

export interface MatchPeople {
  /** The accounts of the players picked, either side. */
  eleven: string[];
  /** Per side: the rest of its published squad, and its captain. */
  squads: Squad[];
}

/**
 * Who has an account among the players of [match] and the rest of both
 * squads. A player who took the match off their profile ("Not me") is left
 * out. A side that is not a published team (typed in for the day) has no
 * squad beyond its eleven.
 */
export async function peopleOfMatch(store: PeopleStore, matchId: string, match: MatchDoc): Promise<MatchPeople> {
  const sides = sidesOf(match);
  if (!sides) return { eleven: [], squads: [] };
  const picked = new Set(sides.flatMap((t) => (t.players ?? []).map((p) => p.id)));
  const published = new Map((await store.teamsById(sides.map((t) => t.id ?? ""))).map((t) => [t.id, t]));
  const benchOf = (team: TeamDoc) => (published.get(team.id)?.playerIds ?? []).filter((id) => !picked.has(id));
  const claimed = await store.claimedPlayers([...picked, ...sides.flatMap(benchOf)]);
  const ownerOf = new Map(
    claimed.filter((p) => !(p.hiddenMatchIds ?? []).includes(matchId)).map((p) => [p.id, p.ownerUid]),
  );
  const owners = (ids: Iterable<string>) => [...new Set([...ids].flatMap((id) => ownerOf.get(id) ?? []))];
  const eleven = owners(picked);
  return {
    eleven,
    squads: sides.map((team, i) => {
      const captain = published.get(team.id)?.ownerUid;
      const uids = [...new Set([...owners(benchOf(team)), ...(captain ? [captain] : [])])];
      return { team, opponent: sides[1 - i], uids: uids.filter((uid) => !eleven.includes(uid)) };
    }),
  };
}

/** "10 overs · Main Ground": the match in a few words. */
export function matchLine(match: MatchDoc): string {
  const overs = match.setup?.rules?.oversPerInnings;
  return [overs ? `${overs} ${overs === 1 ? "over" : "overs"}` : null, match.setup?.venue]
    .filter(Boolean)
    .join(" · ");
}

const watch = "Tap to watch live.";

/** To a player picked for the match; a tap opens it live. */
export function playingNotice(matchId: string, match: MatchDoc): Notice {
  const [a, b] = sidesOf(match)!;
  const about = [`${match.ownerName ?? "A scorer"} is scoring`, matchLine(match)].filter(Boolean).join(" · ");
  return {
    title: `You're playing: ${a.name ?? "A team"} v ${b.name ?? "A team"}`,
    body: `${about}. ${watch}`,
    data: { open: `match:${matchId}` },
  };
}

/** To the rest of a squad: their team is playing; a tap opens the match live. */
export function teamPlayingNotice(matchId: string, match: MatchDoc, squad: Squad): Notice {
  const about = [`v ${squad.opponent.name ?? "A team"}`, matchLine(match)].filter(Boolean).join(" · ");
  return {
    title: `${squad.team.name ?? "Your team"} are playing now`,
    body: `${about}. ${watch}`,
    data: { open: `match:${matchId}` },
  };
}

/**
 * The start of [match], to the players picked and then to the rest of each
 * squad, under "My teams". In this order, so someone picked who is also in
 * the other side's squad hears "You're playing".
 */
export function startAudiences(matchId: string, match: MatchDoc, people: MatchPeople): Audience[] {
  return [
    { name: "eleven", uids: people.eleven, kind: "team", notice: playingNotice(matchId, match) },
    ...people.squads.map((squad, i): Audience => ({
      name: `squad${i + 1}`,
      uids: squad.uids,
      kind: "team",
      notice: teamPlayingNotice(matchId, match, squad),
    })),
  ];
}

/** The result, to everyone the start went to, in the words followers get. */
export function resultAudience(matchId: string, people: MatchPeople, result: Highlight): Audience {
  return {
    name: "players",
    uids: [...people.eleven, ...people.squads.flatMap((s) => s.uids)],
    kind: "team",
    notice: highlightNotice(matchId, result),
  };
}

/** The fields of `schedules/{id}` (a friendly set for later) used here. */
export interface ScheduleDoc {
  teamA?: TeamDoc;
  teamB?: TeamDoc;
  oversPerInnings?: number;
  startsAt?: string;
  venue?: string | null;
  ownerUid?: string;
  ownerName?: string;
}

/**
 * What a write to `schedules/{id}` tells the two teams: a match "set" (new,
 * and still to come), or "moved" to another time. Nothing for a change of
 * ground alone, a match in the past, or one removed (started or called off:
 * the two cannot be told apart here).
 */
export function scheduleChange(
  before: ScheduleDoc | undefined,
  after: ScheduleDoc | undefined,
  now: Date,
): "set" | "moved" | null {
  if (!after?.teamA || !after.teamB) return null;
  const at = Date.parse(after.startsAt ?? "");
  if (!Number.isFinite(at) || at <= now.getTime()) return null;
  if (!before) return "set";
  return before.startsAt === after.startsAt ? null : "moved";
}

/**
 * The key a scheduled match's notice is recorded under ([NoticeLog]), so each
 * time it is set for is announced once and counts towards its scorer's day.
 */
export function scheduleNoticeKey(scheduleId: string, schedule: ScheduleDoc): string {
  return `s:${scheduleId}:${schedule.startsAt ?? ""}`;
}

/**
 * Everyone with an account in the two squads of [schedule], and the captains
 * of those that are published teams. A scheduled match holds whole squads
 * (the eleven is picked when it starts), so all of them hear.
 */
export async function peopleOfSchedule(store: PeopleStore, schedule: ScheduleDoc): Promise<string[]> {
  const teams = [schedule.teamA, schedule.teamB].filter((t): t is TeamDoc => !!t);
  const [players, captains] = await Promise.all([
    store.claimedPlayers(teams.flatMap((t) => (t.players ?? []).map((p) => p.id))),
    store.ownersOfTeams(teams.map((t) => t.id ?? "")),
  ]);
  return [...new Set([...players.map((p) => p.ownerUid), ...captains])];
}

/** A match set for later, or moved, to both squads; a tap opens it. */
export function scheduleNotice(scheduleId: string, schedule: ScheduleDoc, change: "set" | "moved"): Notice {
  const by = schedule.ownerName ?? "A scorer";
  const overs = schedule.oversPerInnings;
  const about = [schedule.venue, overs ? `${overs} ${overs === 1 ? "over" : "overs"}` : null].filter(Boolean).join(" · ");
  const what = change === "set" ? `${by} set this match` : `Moved by ${by}`;
  return {
    title: `${schedule.teamA?.name ?? "A team"} v ${schedule.teamB?.name ?? "A team"}: ${indiaTime(schedule.startsAt!)}`,
    body: `${[what, about].filter(Boolean).join(" · ")}. Tap to see it.`,
    data: { open: `schedule:${scheduleId}` },
  };
}
