import { describe, expect, it } from "vitest";

import {
  addedNotice,
  addedPlayerIds,
  type ClaimedPlayer,
  type CupDoc,
  cupResultNotice,
  fixtureNotice,
  fixtureOfMatch,
  indiaTime,
  joinRequestNotice,
  leftNotice,
  movedFixtures,
  peopleOfFixture,
  type PeopleStore,
  type TeamDoc,
  withoutLeavers,
} from "../src/activity.js";
import { type Device, type DeviceStore, type OutgoingMessage, type Sender, type SendResult, sendToUsers } from "../src/push.js";

const cup: CupDoc = {
  id: "c1",
  name: "Pongal Trophy",
  ownerUid: "organiser",
  teams: [
    { id: "lions", name: "Lions", players: [{ id: "p1", name: "Asha" }, { id: "p2", name: "Bala" }] },
    { id: "tigers", name: "Tigers", players: [{ id: "p3", name: "Chitra" }] },
    { id: "kings", name: "Kings", players: [{ id: "p9", name: "Dev" }] },
  ],
  fixtures: [
    { id: "f1", label: "Match 1", teamAId: "lions", teamBId: "tigers", scheduledAt: "2026-12-05T12:30:00.000Z", venue: "Anna Stadium" },
    { id: "f2", label: "Final", teamAId: "lions", teamBId: "kings", matchId: "m7" },
  ],
};

class FakePeople implements PeopleStore {
  constructor(private players: Record<string, string>, private teams: Record<string, string>) {}
  async ownersOfPlayers(ids: string[]): Promise<string[]> {
    return ids.flatMap((id) => (this.players[id] ? [this.players[id]] : []));
  }
  async ownersOfTeams(ids: string[]): Promise<string[]> {
    return ids.flatMap((id) => (this.teams[id] ? [this.teams[id]] : []));
  }
  async claimedPlayers(ids: string[]): Promise<ClaimedPlayer[]> {
    return ids.flatMap((id) => (this.players[id] ? [{ id, ownerUid: this.players[id] }] : []));
  }
  async teamsById(ids: string[]): Promise<TeamDoc[]> {
    return ids.flatMap((id) => (this.teams[id] ? [{ id, ownerUid: this.teams[id] }] : []));
  }
}

describe("team activity", () => {
  it("a join request tells the captain who asked, and opens the team", () => {
    expect(joinRequestNotice("t1", "Lions", "Ravi")).toEqual({
      title: "Ravi wants to join Lions",
      body: "Open the team to add them, or ignore it.",
      data: { open: "team:t1" },
    });
  });

  it("only players added to a team already published count as added", () => {
    expect(addedPlayerIds({ playerIds: ["a", "b"] }, { playerIds: ["a", "b", "c", "c"] })).toEqual(["c"]);
    expect(addedPlayerIds(undefined, { playerIds: ["a", "b"] }), "first publish, e.g. at sign-in").toEqual([]);
    expect(addedPlayerIds({ playerIds: ["a"] }, undefined), "team removed").toEqual([]);
    expect(addedPlayerIds({ playerIds: ["a", "b"] }, { playerIds: ["a"] }), "someone left").toEqual([]);
  });

  it("an added player hears who added them", () => {
    expect(addedNotice("t1", "Lions", "Asha")).toEqual({
      title: "You're in Lions",
      body: "Asha added you to the team.",
      data: { open: "team:t1" },
    });
  });
});

describe("leaving a team", () => {
  const team: TeamDoc = {
    name: "Lions",
    players: [{ id: "p1", name: "Asha" }, { id: "p2", name: "Bala" }, { id: "p3", name: "Chitra" }, { id: "p4", name: "Dev" }],
    playerIds: ["p1", "p2", "p3", "p4"],
    captainId: "p1",
    viceCaptainId: "p2",
    keeperId: "p3",
  };

  it("takes the leaver off the squad, and off any role they held", () => {
    expect(withoutLeavers(team, ["p2"])).toEqual({
      players: [team.players![0], team.players![2], team.players![3]],
      playerIds: ["p1", "p3", "p4"],
      viceCaptainId: null,
    });
    expect(withoutLeavers(team, ["p4"]), "no role held").toEqual({
      players: team.players!.slice(0, 3),
      playerIds: ["p1", "p2", "p3"],
    });
  });

  it("changes nothing when no leaver is on the squad", () => {
    expect(withoutLeavers(team, [])).toBeNull();
    expect(withoutLeavers(team, ["gone-already"])).toBeNull();
    expect(withoutLeavers({}, ["p1"])).toBeNull();
  });

  it("takes a leaver off again when a stale save puts them back", () => {
    const stripped = { ...team, ...withoutLeavers(team, ["p2"]) };
    expect(withoutLeavers(stripped, ["p2"]), "already off").toBeNull();
    expect(withoutLeavers(team, ["p2"])?.playerIds, "back on, off again").toEqual(["p1", "p3", "p4"]);
  });

  it("never leaves a team with fewer than two players", () => {
    const three: TeamDoc = { players: team.players!.slice(0, 3), playerIds: ["p1", "p2", "p3"] };
    expect(withoutLeavers(three, ["p1", "p2", "p3"])?.playerIds, "the first goes, the rest stay").toEqual(["p2", "p3"]);
    const two: TeamDoc = { players: team.players!.slice(0, 2), playerIds: ["p1", "p2"] };
    expect(withoutLeavers(two, ["p1"])).toBeNull();
  });

  it("tells the captain who left, and opens the team", () => {
    expect(leftNotice("t1", "Lions", "Bala")).toEqual({
      title: "Bala left Lions",
      body: "They are off the squad. Open the team to see it.",
      data: { open: "team:t1" },
    });
  });
});

describe("cup updates", () => {
  it("a fixture set or moved counts, unless it has started or nothing changed", () => {
    const before: CupDoc = { ...cup, fixtures: [{ ...cup.fixtures![0], scheduledAt: null }, cup.fixtures![1]] };
    expect(movedFixtures(before, cup).map((f) => f.id)).toEqual(["f1"]);
    expect(movedFixtures(cup, cup)).toEqual([]);
    expect(movedFixtures(undefined, cup), "a cup published the first time").toEqual([]);
    const started: CupDoc = { ...cup, fixtures: [{ ...cup.fixtures![0], matchId: "m1", scheduledAt: "2026-12-06T12:30:00.000Z" }] };
    expect(movedFixtures(cup, started)).toEqual([]);
  });

  it("times read as India reads them", () => {
    expect(indiaTime("2026-12-05T12:30:00.000Z")).toBe("Sat 5 Dec, 6:00 pm");
  });

  it("a fixture notice names both teams, the cup, when and where", () => {
    expect(fixtureNotice("c1", cup, cup.fixtures![0])).toEqual({
      title: "Lions v Tigers",
      body: "Pongal Trophy Match 1: Sat 5 Dec, 6:00 pm · Anna Stadium",
      data: { open: "cup:c1" },
    });
  });

  it("a result in the final says so; others name the round", () => {
    expect(fixtureOfMatch(cup, "m7")?.id).toBe("f2");
    expect(fixtureOfMatch(cup, "nope")).toBeUndefined();
    expect(cupResultNotice("c1", cup, cup.fixtures![1], "Lions won by 12 runs").title).toBe("🏆 Pongal Trophy final");
    expect(cupResultNotice("c1", cup, cup.fixtures![0], "Tigers won").title).toBe("Pongal Trophy · Match 1");
  });

  it("goes to players who claimed their profile and to both captains, once each", async () => {
    const people = new FakePeople({ p1: "asha", p3: "chitra", p9: "dev" }, { lions: "captain", tigers: "asha" });
    expect((await peopleOfFixture(people, cup, cup.fixtures![0])).sort()).toEqual(["asha", "captain", "chitra"]);
  });
});

describe("sending to people", () => {
  it("leaves out phones that already heard, and those that do not want cup updates", async () => {
    const devices: Device[] = [
      { id: "d1", data: { ownerUid: "asha", token: "t1", platform: "android", kinds: { cup: true } } },
      { id: "d2", data: { ownerUid: "chitra", token: "t2", platform: "android", kinds: { cup: true } } },
      { id: "d3", data: { ownerUid: "dev", token: "t3", platform: "android", kinds: { follow: true } } },
    ];
    const store: DeviceStore = {
      devicesOf: async (uids) => devices.filter((d) => uids.includes(d.data.ownerUid)),
      devicesFollowing: async () => [],
      remove: async () => {},
    };
    const sent: OutgoingMessage[] = [];
    const sender: Sender = {
      sendEach: async (messages): Promise<SendResult[]> => {
        sent.push(...messages);
        return messages.map(() => ({ ok: true }));
      },
    };
    await sendToUsers(store, sender, ["asha", "chitra", "dev"], "cup", { title: "x", body: "y" }, undefined, new Set(["d1"]));
    expect(sent.map((m) => m.token)).toEqual(["t2"]);
  });
});
