import { describe, expect, it } from "vitest";

import type { ClaimedPlayer, PeopleStore, TeamDoc } from "../src/activity.js";
import {
  claimStart,
  type MatchDoc,
  matchLine,
  type NoticeLog,
  peopleOfMatch,
  peopleOfSchedule,
  playingNotice,
  resultAudience,
  scheduleChange,
  type ScheduleDoc,
  scheduleNotice,
  scheduleNoticeKey,
  startAudiences,
  startDue,
  startsPerDay,
  startWindowMs,
  teamPlayingNotice,
} from "../src/playing.js";

const now = new Date("2026-12-02T10:00:00.000Z");

const match: MatchDoc = {
  setup: {
    teamA: { id: "strikers", name: "Royal Strikers", players: [{ id: "p1", name: "Arun" }, { id: "p2", name: "Bala" }] },
    teamB: { id: "kings", name: "Marina Kings", players: [{ id: "p3", name: "Chitra" }, { id: "p4", name: "Dev" }] },
    rules: { oversPerInnings: 10 },
    venue: "Main Ground",
  },
  createdAt: "2026-12-02T09:58:00.000Z",
  ownerUid: "scorer",
  ownerName: "Vignesh",
};

/** Profiles and published teams in memory. */
class FakePeople implements PeopleStore {
  constructor(private players: ClaimedPlayer[], private teams: TeamDoc[]) {}
  async ownersOfPlayers(ids: string[]): Promise<string[]> {
    return (await this.claimedPlayers(ids)).map((p) => p.ownerUid);
  }
  async ownersOfTeams(ids: string[]): Promise<string[]> {
    return (await this.teamsById(ids)).flatMap((t) => (t.ownerUid ? [t.ownerUid] : []));
  }
  async claimedPlayers(ids: string[]): Promise<ClaimedPlayer[]> {
    return this.players.filter((p) => ids.includes(p.id));
  }
  async teamsById(ids: string[]): Promise<TeamDoc[]> {
    return this.teams.filter((t) => ids.includes(t.id ?? ""));
  }
}

class FakeLog implements NoticeLog {
  marked = new Map<string, { ownerUid: string; at: string }>();
  async startsSince(ownerUid: string, sinceIso: string): Promise<number> {
    return [...this.marked.values()].filter((m) => m.ownerUid === ownerUid && m.at >= sinceIso).length;
  }
  async markStart(matchId: string, ownerUid: string, atIso: string): Promise<boolean> {
    if (this.marked.has(matchId)) return false;
    this.marked.set(matchId, { ownerUid, at: atIso });
    return true;
  }
  async started(matchId: string): Promise<boolean> {
    return this.marked.has(matchId);
  }
}

describe("a match starting", () => {
  it("is a new match published for the first time", () => {
    expect(startDue(undefined, match, now)).toBe(true);
  });

  it("is not a later save, an old match published late, or one already over", () => {
    expect(startDue(match, match, now), "a ball, or a handover").toBe(false);
    expect(startDue(undefined, undefined, now), "deleted").toBe(false);
    const old = new Date(Date.parse(match.createdAt!) + startWindowMs);
    expect(startDue(undefined, match, old), "a backup restored").toBe(false);
    expect(startDue(undefined, { ...match, highlight: { kind: "result" } }, now)).toBe(false);
    expect(startDue(undefined, { ...match, createdAt: undefined }, now)).toBe(false);
    expect(startDue(undefined, { ...match, setup: { teamA: match.setup!.teamA } }, now), "unreadable").toBe(false);
  });

  it("is announced once", async () => {
    const log = new FakeLog();
    expect(await claimStart(log, "m1", "scorer", now)).toBe(true);
    expect(await claimStart(log, "m1", "scorer", now), "the same event again").toBe(false);
    expect(await log.started("m1")).toBe(true);
    expect(await log.started("m2")).toBe(false);
  });

  it("stops at a scorer's limit for the day, and starts again a day later", async () => {
    const log = new FakeLog();
    for (let i = 0; i < startsPerDay; i++) expect(await claimStart(log, `m${i}`, "scorer", now)).toBe(true);
    expect(await claimStart(log, "one-more", "scorer", now)).toBe(false);
    expect(await log.started("one-more")).toBe(false);
    expect(await claimStart(log, "other", "another-scorer", now), "someone else's matches").toBe(true);
    const tomorrow = new Date(now.getTime() + 24 * 60 * 60 * 1000 + 1);
    expect(await claimStart(log, "next-day", "scorer", tomorrow)).toBe(true);
  });
});

describe("who hears about a match", () => {
  const people = new FakePeople(
    [
      { id: "p1", ownerUid: "arun" },
      { id: "p3", ownerUid: "chitra" },
      { id: "p4", ownerUid: "dev", hiddenMatchIds: ["m1"] },
      { id: "p5", ownerUid: "esha" },
      { id: "p6", ownerUid: "arun" },
      { id: "p9", ownerUid: "stranger" },
    ],
    [{ id: "strikers", name: "Royal Strikers", ownerUid: "captain", playerIds: ["p1", "p2", "p5", "p6", "p7"] }],
  );

  it("the players picked who have an account, and the rest of each published squad with its captain", async () => {
    const found = await peopleOfMatch(people, "m1", match);
    expect(found.eleven.sort()).toEqual(["arun", "chitra"]);
    expect(found.squads.map((s) => [s.team.name, s.opponent.name, s.uids.sort()])).toEqual([
      ["Royal Strikers", "Marina Kings", ["captain", "esha"]],
      ["Marina Kings", "Royal Strikers", []],
    ]);
  });

  it("a player who took the match off their profile hears nothing; other matches still reach them", async () => {
    expect((await peopleOfMatch(people, "m1", match)).eleven).not.toContain("dev");
    expect((await peopleOfMatch(people, "m2", match)).eleven).toContain("dev");
  });

  it("nobody, for a match that cannot be read", async () => {
    expect(await peopleOfMatch(people, "m1", {})).toEqual({ eleven: [], squads: [] });
  });
});

describe("what they hear", () => {
  it("the match in a few words", () => {
    expect(matchLine(match)).toBe("10 overs · Main Ground");
    expect(matchLine({ setup: { rules: { oversPerInnings: 1 } } })).toBe("1 over");
    expect(matchLine({})).toBe("");
  });

  it("a picked player: who is playing, who scores, and a tap opens the match", () => {
    expect(playingNotice("m1", match)).toEqual({
      title: "You're playing: Royal Strikers v Marina Kings",
      body: "Vignesh is scoring · 10 overs · Main Ground. Tap to watch live.",
      data: { open: "match:m1" },
    });
    expect(playingNotice("m1", { setup: { teamA: { name: "A" }, teamB: { name: "B" } } }).body).toBe(
      "A scorer is scoring. Tap to watch live.",
    );
  });

  it("the rest of a squad: their team is playing, and against whom", () => {
    const squad = { team: match.setup!.teamA!, opponent: match.setup!.teamB!, uids: ["esha"] };
    expect(teamPlayingNotice("m1", match, squad)).toEqual({
      title: "Royal Strikers are playing now",
      body: "v Marina Kings · 10 overs · Main Ground. Tap to watch live.",
      data: { open: "match:m1" },
    });
  });

  it("the start goes to the eleven first, then each squad, under My teams", () => {
    const found = {
      eleven: ["arun"],
      squads: [
        { team: match.setup!.teamA!, opponent: match.setup!.teamB!, uids: ["esha"] },
        { team: match.setup!.teamB!, opponent: match.setup!.teamA!, uids: [] },
      ],
    };
    const audiences = startAudiences("m1", match, found);
    expect(audiences.map((a) => [a.name, a.kind, a.uids, a.notice.title])).toEqual([
      ["eleven", "team", ["arun"], "You're playing: Royal Strikers v Marina Kings"],
      ["squad1", "team", ["esha"], "Royal Strikers are playing now"],
      ["squad2", "team", [], "Marina Kings are playing now"],
    ]);
  });

  it("the result goes to all of them in the followers' words", () => {
    const result = { seq: 240, kind: "result", title: "Royal Strikers won by 12 runs", body: "Royal Strikers 142/6 (10 ov)" };
    const found = { eleven: ["arun"], squads: [{ team: {}, opponent: {}, uids: ["esha"] }] };
    expect(resultAudience("m1", found, result)).toEqual({
      name: "players",
      uids: ["arun", "esha"],
      kind: "team",
      notice: { title: result.title, body: result.body, data: { open: "match:m1", kind: "result" } },
    });
  });
});

describe("a match set for later", () => {
  const schedule: ScheduleDoc = {
    teamA: match.setup!.teamA,
    teamB: match.setup!.teamB,
    oversPerInnings: 10,
    startsAt: "2026-12-05T12:30:00.000Z",
    venue: "Main Ground",
    ownerUid: "scorer",
    ownerName: "Vignesh",
  };

  it("is told when it is new, or moved to another time", () => {
    expect(scheduleChange(undefined, schedule, now)).toBe("set");
    expect(scheduleChange(schedule, { ...schedule, startsAt: "2026-12-06T12:30:00.000Z" }, now)).toBe("moved");
  });

  it("is not told for a new ground alone, a time gone by, one removed or one unreadable", () => {
    expect(scheduleChange(schedule, { ...schedule, venue: "Other Ground" }, now)).toBeNull();
    expect(scheduleChange(undefined, { ...schedule, startsAt: "2026-12-01T12:30:00.000Z" }, now), "in the past").toBeNull();
    expect(scheduleChange(schedule, undefined, now), "started, or called off").toBeNull();
    expect(scheduleChange(undefined, { ...schedule, startsAt: "soon" }, now)).toBeNull();
    expect(scheduleChange(undefined, { ...schedule, teamB: undefined }, now)).toBeNull();
  });

  it("each time it is set for is announced once, within the scorer's day", async () => {
    const log = new FakeLog();
    const moved = { ...schedule, startsAt: "2026-12-06T12:30:00.000Z" };
    expect(scheduleNoticeKey("s1", schedule)).toBe("s:s1:2026-12-05T12:30:00.000Z");
    expect(await claimStart(log, scheduleNoticeKey("s1", schedule), "scorer", now)).toBe(true);
    expect(await claimStart(log, scheduleNoticeKey("s1", schedule), "scorer", now), "the same event again").toBe(false);
    expect(await claimStart(log, scheduleNoticeKey("s1", moved), "scorer", now), "moved: told again").toBe(true);
    expect(await log.started("s1"), "never mistaken for a match's start").toBe(false);
    expect(await log.startsSince("scorer", "2026-12-01T00:00:00.000Z"), "both count towards the day").toBe(2);
  });

  it("goes to both squads' players with an account and the captains of published teams", async () => {
    const people = new FakePeople(
      [{ id: "p1", ownerUid: "arun" }, { id: "p3", ownerUid: "chitra" }, { id: "p9", ownerUid: "stranger" }],
      [{ id: "strikers", ownerUid: "captain" }],
    );
    expect((await peopleOfSchedule(people, schedule)).sort()).toEqual(["arun", "captain", "chitra"]);
    expect(await peopleOfSchedule(people, {})).toEqual([]);
  });

  it("says who plays, when in India's time, where, and who set it", () => {
    expect(scheduleNotice("s1", schedule, "set")).toEqual({
      title: "Royal Strikers v Marina Kings: Sat 5 Dec, 6:00 pm",
      body: "Vignesh set this match · Main Ground · 10 overs. Tap to see it.",
      data: { open: "schedule:s1" },
    });
    expect(scheduleNotice("s1", { ...schedule, venue: null, oversPerInnings: 1 }, "moved").body).toBe(
      "Moved by Vignesh · 1 over. Tap to see it.",
    );
    expect(scheduleNotice("s1", { startsAt: schedule.startsAt }, "set").body).toBe("A scorer set this match. Tap to see it.");
  });
});
