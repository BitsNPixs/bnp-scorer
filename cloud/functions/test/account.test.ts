import { describe, expect, it } from "vitest";

import { type AccountStore, deleteAccount, deletedUid } from "../src/account.js";

type Doc = Record<string, string>;

/** Collections in memory, as maps of id to document. */
class FakeAccounts implements AccountStore {
  users = new Set(["u1", "u2"]);
  joins: { teamId: string; playerId: string }[] = [];
  constructor(public db: Record<string, Record<string, Doc>>) {}

  async deleteWhere(collection: string, field: string, uid: string): Promise<number> {
    const docs = this.db[collection] ?? {};
    const ids = Object.keys(docs).filter((id) => docs[id][field] === uid);
    for (const id of ids) delete docs[id];
    return ids.length;
  }

  async updateWhere(collection: string, field: string, uid: string, fields: Doc): Promise<number> {
    const docs = this.db[collection] ?? {};
    const ids = Object.keys(docs).filter((id) => docs[id][field] === uid);
    for (const id of ids) docs[id] = { ...docs[id], ...fields };
    return ids.length;
  }

  async playersOf(uid: string): Promise<string[]> {
    return Object.keys(this.db.players ?? {}).filter((id) => this.db.players[id].ownerUid === uid);
  }

  async deleteJoinRequests(playerIds: string[]): Promise<number> {
    const before = this.joins.length;
    this.joins = this.joins.filter((j) => !playerIds.includes(j.playerId));
    return before - this.joins.length;
  }

  async deleteUser(uid: string): Promise<void> {
    this.users.delete(uid);
  }
}

describe("deleting an account", () => {
  it("keeps matches and cups without the name, deletes what else it owns, and the sign-in", async () => {
    const store = new FakeAccounts({
      matches: { m1: { ownerUid: "u1", ownerName: "Asha" }, m2: { ownerUid: "u2", ownerName: "Bala" } },
      tournaments: { c1: { ownerUid: "u1", ownerName: "Asha" } },
      teams: { t1: { ownerUid: "u1" }, t2: { ownerUid: "u2" } },
      grounds: { g1: { ownerUid: "u1" } },
      scorers: { u1: { ownerUid: "u1" }, u2: { ownerUid: "u2" } },
      umpires: { u1: { ownerUid: "u1" } },
      academies: { a1: { ownerUid: "u1" }, a2: { ownerUid: "u2" } },
      boxes: { b1: { ownerUid: "u1" } },
      schedules: { s1: { ownerUid: "u1" } },
      pushDevices: { d1: { ownerUid: "u1" } },
      players: { p1: { ownerUid: "u1", createdBy: "u1" }, p2: { createdBy: "u1" }, p3: { ownerUid: "u2", createdBy: "u2" } },
      phones: { h1: { claimedBy: "u1", createdBy: "u1" }, h2: { createdBy: "u1" } },
      reports: { r1: { reporterUid: "u1", reason: "Wrong details" } },
      awardClaims: { a1: { uid: "u1", phone: "+919876543210" }, a2: { uid: "u2", phone: "+919000000000" } },
    });
    store.joins = [{ teamId: "t2", playerId: "p1" }, { teamId: "t2", playerId: "p3" }];

    const done = await deleteAccount(store, "u1");

    expect(store.db.matches.m1).toEqual({ ownerUid: deletedUid, ownerName: "A scorer" });
    expect(store.db.matches.m2.ownerName).toBe("Bala");
    expect(store.db.tournaments.c1.ownerName).toBe("An organiser");
    expect(Object.keys(store.db.teams)).toEqual(["t2"]);
    expect(store.db.grounds).toEqual({});
    expect(store.db.scorers).toEqual({ u2: { ownerUid: "u2" } });
    expect(store.db.umpires).toEqual({});
    expect(store.db.academies).toEqual({ a2: { ownerUid: "u2" } });
    expect(store.db.boxes).toEqual({});
    expect(store.db.schedules).toEqual({});
    expect(store.db.pushDevices).toEqual({});
    expect(Object.keys(store.db.players).sort()).toEqual(["p2", "p3"]);
    expect(store.db.players.p2.createdBy).toBe(deletedUid);
    expect(Object.keys(store.db.phones)).toEqual(["h2"]);
    expect(store.db.phones.h2.createdBy).toBe(deletedUid);
    expect(store.db.reports.r1).toEqual({ reporterUid: deletedUid, reason: "Wrong details" });
    expect(Object.keys(store.db.awardClaims)).toEqual(["a2"]);
    expect(store.joins).toEqual([{ teamId: "t2", playerId: "p3" }]);
    expect(store.users.has("u1")).toBe(false);
    expect(store.users.has("u2")).toBe(true);
    expect(done.matches).toBe(1);
  });

  it("removes the sign-in only after everything else, so it can be run again", async () => {
    const store = new FakeAccounts({});
    store.updateWhere = async () => {
      throw new Error("offline");
    };
    await expect(deleteAccount(store, "u1")).rejects.toThrow("offline");
    expect(store.users.has("u1")).toBe(true);
  });
});
