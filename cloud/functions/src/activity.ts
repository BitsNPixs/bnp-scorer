// Team activity and cup updates (stages 4 and 5 of docs/ROADMAP.md
// "Notifications"): who to tell and what to say, from the documents the app
// already publishes. Firestore lookups come in through PeopleStore
// (adapters.ts), so every rule here is tested with fakes.
import type { Notice } from "./push.js";

/** Field names of `teams/{id}` and `tournaments/{id}` are the app's storage format. */
export interface TeamDoc {
  id?: string;
  name?: string;
  ownerUid?: string;
  ownerName?: string;
  playerIds?: string[];
  players?: { id: string; name: string }[];
}

export interface FixtureDoc {
  id: string;
  label: string;
  teamAId: string;
  teamBId: string;
  matchId?: string | null;
  scheduledAt?: string | null;
  venue?: string | null;
}

export interface CupDoc {
  id?: string;
  name?: string;
  ownerUid?: string;
  teams?: TeamDoc[];
  fixtures?: FixtureDoc[];
}

/** A player profile someone claimed with their number (`players/{id}`). */
export interface ClaimedPlayer {
  id: string;
  ownerUid: string;
  /** Matches the player took off their profile ("Not me"). */
  hiddenMatchIds?: string[];
}

export interface PeopleStore {
  /** The accounts that claimed any of [playerIds] (`players/{id}.ownerUid`). */
  ownersOfPlayers(playerIds: string[]): Promise<string[]>;
  /** The owners of the published teams among [teamIds] (`teams/{id}.ownerUid`). */
  ownersOfTeams(teamIds: string[]): Promise<string[]>;
  /** The claimed profiles among [playerIds]. */
  claimedPlayers(playerIds: string[]): Promise<ClaimedPlayer[]>;
  /** The published teams among [teamIds], each with its `id`. */
  teamsById(teamIds: string[]): Promise<TeamDoc[]>;
}

/** A join request, to the team's captain; a tap opens the team. */
export function joinRequestNotice(teamId: string, teamName: string, playerName: string): Notice {
  return {
    title: `${playerName} wants to join ${teamName}`,
    body: "Open the team to add them, or ignore it.",
    data: { open: `team:${teamId}` },
  };
}

/**
 * The players a write to a team added, by id. Only for a change to a team
 * that was already published: publishing a team the first time adds nobody,
 * so a scorer signing in does not tell a whole squad they were "added".
 */
export function addedPlayerIds(before: TeamDoc | undefined, after: TeamDoc | undefined): string[] {
  if (!before || !after) return [];
  const had = new Set(before.playerIds ?? []);
  return [...new Set(after.playerIds ?? [])].filter((id) => !had.has(id));
}

/** "You're in", to a player added to a team; a tap opens the team. */
export function addedNotice(teamId: string, teamName: string, byName: string): Notice {
  return {
    title: `You're in ${teamName}`,
    body: `${byName} added you to the team.`,
    data: { open: `team:${teamId}` },
  };
}

/** Fixtures whose day or time was set or moved, and not yet started. */
export function movedFixtures(before: CupDoc | undefined, after: CupDoc | undefined): FixtureDoc[] {
  if (!before || !after) return [];
  const was = new Map((before.fixtures ?? []).map((f) => [f.id, f]));
  return (after.fixtures ?? []).filter((f) => {
    const old = was.get(f.id);
    return !f.matchId && !!f.scheduledAt && (old === undefined || old.scheduledAt !== f.scheduledAt);
  });
}

/** A time as players in India read it: "Sat 7 Dec, 6:00 pm". */
export function indiaTime(iso: string): string {
  const parts = new Intl.DateTimeFormat("en-IN", {
    timeZone: "Asia/Kolkata",
    weekday: "short",
    day: "numeric",
    month: "short",
    hour: "numeric",
    minute: "2-digit",
  }).formatToParts(new Date(iso));
  const part = (type: string) => parts.find((p) => p.type === type)?.value ?? "";
  return `${part("weekday")} ${part("day")} ${part("month")}, ${part("hour")}:${part("minute")} ${part("dayPeriod").toLowerCase()}`;
}

/** The name of team [id] in the cup, or a fallback. */
export function teamName(cup: CupDoc, id: string): string {
  return cup.teams?.find((t) => t.id === id)?.name ?? "A team";
}

/** A fixture set or moved, to both teams; a tap opens the cup. */
export function fixtureNotice(cupId: string, cup: CupDoc, fixture: FixtureDoc): Notice {
  const where = [indiaTime(fixture.scheduledAt!), fixture.venue].filter(Boolean).join(" · ");
  return {
    title: `${teamName(cup, fixture.teamAId)} v ${teamName(cup, fixture.teamBId)}`,
    body: `${cup.name ?? "Tournament"} ${fixture.label}: ${where}`,
    data: { open: `cup:${cupId}` },
  };
}

/** The fixture in [cup] played as match [matchId], if any. */
export function fixtureOfMatch(cup: CupDoc, matchId: string): FixtureDoc | undefined {
  return cup.fixtures?.find((f) => f.matchId === matchId);
}

/** A cup match's result, to both teams; the final names the champion's cup. */
export function cupResultNotice(cupId: string, cup: CupDoc, fixture: FixtureDoc, result: string): Notice {
  const name = cup.name ?? "Tournament";
  return {
    title: fixture.label.toLowerCase() === "final" ? `🏆 ${name} final` : `${name} · ${fixture.label}`,
    body: result,
    data: { open: `cup:${cupId}` },
  };
}

/**
 * Everyone with an account in the two teams of [fixture]: players who
 * claimed their profile, and the teams' captains (owners).
 */
export async function peopleOfFixture(store: PeopleStore, cup: CupDoc, fixture: FixtureDoc): Promise<string[]> {
  const teamIds = [fixture.teamAId, fixture.teamBId];
  const playerIds = (cup.teams ?? [])
    .filter((t) => t.id && teamIds.includes(t.id))
    .flatMap((t) => (t.players ?? []).map((p) => p.id));
  const [players, owners] = await Promise.all([store.ownersOfPlayers(playerIds), store.ownersOfTeams(teamIds)]);
  return [...new Set([...players, ...owners])];
}
