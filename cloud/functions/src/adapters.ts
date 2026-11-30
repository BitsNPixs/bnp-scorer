// The real Firestore and Cloud Messaging behind push.ts's interfaces.
import { FieldPath, type Firestore } from "firebase-admin/firestore";
import type { Message, Messaging } from "firebase-admin/messaging";

import type { AccountStore } from "./account.js";
import type { CupDoc, PeopleStore } from "./activity.js";
import type { Auth } from "firebase-admin/auth";
import { chunks, type Device, type DeviceDoc, type DeviceStore, type OutgoingMessage, type Sender, type SendResult } from "./push.js";

export function firestoreDevices(db: Firestore): DeviceStore {
  const devices = db.collection("pushDevices");
  return {
    async devicesOf(uids: string[]): Promise<Device[]> {
      const snapshot = await devices.where("ownerUid", "in", uids).get();
      return snapshot.docs.map((doc) => ({ id: doc.id, data: doc.data() as DeviceDoc }));
    },
    async devicesFollowing(matchId: string): Promise<Device[]> {
      const snapshot = await devices.where("follows", "array-contains", matchId).get();
      return snapshot.docs.map((doc) => ({ id: doc.id, data: doc.data() as DeviceDoc }));
    },
    async remove(id: string): Promise<void> {
      await devices.doc(id).delete();
    },
  };
}

export function cloudMessaging(messaging: Messaging): Sender {
  return {
    async sendEach(messages: OutgoingMessage[]): Promise<SendResult[]> {
      const batch = await messaging.sendEach(messages as Message[]);
      return batch.responses.map((r) => (r.success ? { ok: true } : { ok: false, errorCode: r.error?.code }));
    },
  };
}

/** The `ownerUid` of each document among [ids] in [collection] that has one. */
async function ownersIn(db: Firestore, collection: string, ids: string[]): Promise<string[]> {
  const owners: string[] = [];
  for (const group of chunks([...new Set(ids)].filter(Boolean))) {
    const snapshot = await db.collection(collection).where(FieldPath.documentId(), "in", group).get();
    for (const doc of snapshot.docs) {
      const owner = doc.get("ownerUid");
      if (typeof owner === "string" && owner) owners.push(owner);
    }
  }
  return owners;
}

export function firestorePeople(db: Firestore): PeopleStore {
  return {
    ownersOfPlayers: (playerIds) => ownersIn(db, "players", playerIds),
    ownersOfTeams: (teamIds) => ownersIn(db, "teams", teamIds),
  };
}

/** Published tournaments with match [matchId] among their fixtures. */
export async function cupsWithMatch(db: Firestore, matchId: string): Promise<{ id: string; data: CupDoc }[]> {
  const snapshot = await db.collection("tournaments").where("matchIds", "array-contains", matchId).get();
  return snapshot.docs.map((doc) => ({ id: doc.id, data: doc.data() as CupDoc }));
}

export function firestoreAccounts(db: Firestore, auth: Auth): AccountStore {
  return {
    async deleteWhere(collection, field, uid) {
      const snapshot = await db.collection(collection).where(field, "==", uid).get();
      for (const doc of snapshot.docs) await db.recursiveDelete(doc.ref);
      return snapshot.size;
    },
    async updateWhere(collection, field, uid, fields) {
      const snapshot = await db.collection(collection).where(field, "==", uid).get();
      const writer = db.bulkWriter();
      for (const doc of snapshot.docs) void writer.update(doc.ref, fields);
      await writer.close();
      return snapshot.size;
    },
    async playersOf(uid) {
      const snapshot = await db.collection("players").where("ownerUid", "==", uid).get();
      return snapshot.docs.map((doc) => doc.id);
    },
    async deleteJoinRequests(playerIds) {
      let removed = 0;
      for (const group of chunks(playerIds)) {
        // Needs the collection-group index on joins.playerId (firestore.indexes.json).
        const snapshot = await db.collectionGroup("joins").where("playerId", "in", group).get();
        for (const doc of snapshot.docs) await doc.ref.delete();
        removed += snapshot.size;
      }
      return removed;
    },
    async deleteUser(uid) {
      try {
        await auth.deleteUser(uid);
      } catch (error) {
        // Gone already: a run that failed after this step, tried again.
        if ((error as { code?: string }).code !== "auth/user-not-found") throw error;
      }
    },
  };
}
