// Deleting an account (Settings › My account › Delete my account): what goes
// and what stays, without Firebase in the way. The Firestore and Auth calls
// come in through AccountStore (adapters.ts), so the rules are tested.

/** Who a document belongs to once its account is gone. */
export const deletedUid = "deleted";

export interface AccountStore {
  /** Deletes every document in [collection] whose [field] is [uid], with its subcollections. */
  deleteWhere(collection: string, field: string, uid: string): Promise<number>;
  /** Changes [fields] on every document in [collection] whose [field] is [uid]. */
  updateWhere(collection: string, field: string, uid: string, fields: Record<string, string>): Promise<number>;
  /** The ids of the player profiles [uid] owns. */
  playersOf(uid: string): Promise<string[]>;
  /** Deletes the join requests and leave records made as any of [playerIds], in any team. */
  deleteJoinRequests(playerIds: string[]): Promise<number>;
  /** Deletes the sign-in account. */
  deleteUser(uid: string): Promise<void>;
}

/**
 * Deletes [uid]'s account and what it owns. Published matches and
 * tournaments stay for the players' careers, without the account's name or
 * link (owner's decision, 2026-11-30); everything else it published goes.
 * The sign-in account goes last, so a failure part way can be run again.
 */
export async function deleteAccount(store: AccountStore, uid: string): Promise<Record<string, number>> {
  const done: Record<string, number> = {};
  done.matches = await store.updateWhere("matches", "ownerUid", uid, { ownerUid: deletedUid, ownerName: "A scorer" });
  done.tournaments = await store.updateWhere("tournaments", "ownerUid", uid, {
    ownerUid: deletedUid,
    ownerName: "An organiser",
  });
  done.joinRequests = await store.deleteJoinRequests(await store.playersOf(uid));
  for (const collection of ["schedules", "teams", "grounds", "academies", "boxes", "scorers", "umpires", "pushDevices", "players"]) {
    done[collection] = await store.deleteWhere(collection, "ownerUid", uid);
  }
  // Which matches it announced to their players: only a count for the day's limit.
  done.matchNotices = await store.deleteWhere("matchNotices", "ownerUid", uid);
  done.phones = await store.deleteWhere("phones", "claimedBy", uid);
  // A gift claim holds the winner's address and number: it goes with them.
  done.awardClaims = await store.deleteWhere("awardClaims", "uid", uid);
  // Profiles and number lookups this account made for players it invited
  // belong to those players: they stay, without the account's id.
  done.invitedPlayers = await store.updateWhere("players", "createdBy", uid, { createdBy: deletedUid });
  done.invitedPhones = await store.updateWhere("phones", "createdBy", uid, { createdBy: deletedUid });
  done.reports = await store.updateWhere("reports", "reporterUid", uid, { reporterUid: deletedUid });
  await store.deleteUser(uid);
  return done;
}
