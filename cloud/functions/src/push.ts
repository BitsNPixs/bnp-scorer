// Sending pushes to people, without Firebase in the way: the Firestore and
// Cloud Messaging calls come in as small interfaces (adapters.ts), so every
// rule here is tested with fakes (test/push.test.ts).

/** The kinds a phone can turn on in Settings (the app's `PushKind`). */
export type PushKind = "follow" | "team" | "cup";

/**
 * A phone registered for push: `pushDevices/{id}`, written by the app
 * (`PushDevice.toJson`). The field names are a storage format.
 */
export interface DeviceDoc {
  ownerUid: string;
  token: string;
  platform: string;
  kinds?: Partial<Record<PushKind, boolean>>;
  /** Published matches this phone follows. */
  follows?: string[];
}

export interface Device {
  id: string;
  data: DeviceDoc;
}

/** What a person sees, and what a tap opens (`data.open`, read by the app). */
export interface Notice {
  title: string;
  body: string;
  data?: Record<string, string>;
}

export interface DeviceStore {
  /** Every device registered to any of [uids]. */
  devicesOf(uids: string[]): Promise<Device[]>;
  /** Every device whose `follows` holds [matchId]. */
  devicesFollowing(matchId: string): Promise<Device[]>;
  remove(id: string): Promise<void>;
}

/** One outgoing push; mirrors the subset of Cloud Messaging we use. */
export interface OutgoingMessage {
  token: string;
  notification: { title: string; body: string };
  data: Record<string, string>;
  android: { priority: "high"; notification: { channelId: string } };
}

export interface SendResult {
  ok: boolean;
  /** Cloud Messaging's error code when not ok, e.g. `messaging/...`. */
  errorCode?: string;
}

export interface Sender {
  /** Sends each message on its own; results in the same order. */
  sendEach(messages: OutgoingMessage[]): Promise<SendResult[]>;
}

/** The Android channel the app made for pushes (DeviceNotifications). */
export const updatesChannel = "updates";

/** Codes that mean the token will never work again: forget the device. */
const goneCodes = new Set([
  "messaging/registration-token-not-registered",
  "messaging/invalid-registration-token",
]);

export function isGone(result: SendResult): boolean {
  return !result.ok && result.errorCode !== undefined && goneCodes.has(result.errorCode);
}

/** Whether a device asked for [kind]. Missing means no. */
export function wants(device: DeviceDoc, kind: PushKind): boolean {
  return device.kinds?.[kind] === true;
}

export function messageFor(token: string, notice: Notice): OutgoingMessage {
  return {
    token,
    notification: { title: notice.title, body: notice.body },
    data: notice.data ?? {},
    android: { priority: "high", notification: { channelId: updatesChannel } },
  };
}

/** Firestore's `in` takes at most 30 values per query. */
export function chunks<T>(items: T[], size = 30): T[][] {
  const out: T[][] = [];
  for (let i = 0; i < items.length; i += size) out.push(items.slice(i, i + size));
  return out;
}

export interface Outcome {
  sent: number;
  failed: number;
  removed: string[];
}

/**
 * The phones of [uids] that want [kind], except phones of [skipUid] (whoever
 * caused it, who already knows) and [skipDevices] (which heard already).
 */
async function devicesFor(
  store: DeviceStore,
  uids: string[],
  kind: PushKind,
  skipUid?: string,
  skipDevices: ReadonlySet<string> = new Set(),
): Promise<Device[]> {
  const people = [...new Set(uids)].filter((uid) => uid && uid !== skipUid);
  const devices: Device[] = [];
  for (const group of chunks(people)) devices.push(...(await store.devicesOf(group)));
  return devices.filter((d) => wants(d.data, kind) && !skipDevices.has(d.id));
}

/**
 * Sends [notice] to every phone of [uids] that wants [kind], except phones of
 * [skipUid] (whoever caused it, who already knows). Devices whose token is
 * gone are removed, so the list cleans itself.
 */
export async function sendToUsers(
  store: DeviceStore,
  sender: Sender,
  uids: string[],
  kind: PushKind,
  notice: Notice,
  skipUid?: string,
  skipDevices: ReadonlySet<string> = new Set(),
): Promise<Outcome> {
  return sendToDevices(store, sender, await devicesFor(store, uids, kind, skipUid, skipDevices), notice);
}

/** Some people, the switch that lets a notice reach them, and the notice. */
export interface Audience {
  /** What the log calls it. */
  name: string;
  uids: string[];
  kind: PushKind;
  notice: Notice;
}

/**
 * Sends each of [audiences] its notice, in order. One thing happened, so a
 * phone hears it once: from the first audience that reaches it, and not at
 * all when it is in [reached] already (a follower, say). [reached] gains
 * every phone sent to.
 */
export async function sendToAudiences(
  store: DeviceStore,
  sender: Sender,
  audiences: Audience[],
  skipUid?: string,
  reached: Set<string> = new Set(),
): Promise<Record<string, Outcome>> {
  const outcomes: Record<string, Outcome> = {};
  for (const audience of audiences) {
    const devices = await devicesFor(store, audience.uids, audience.kind, skipUid, reached);
    outcomes[audience.name] = await sendToDevices(store, sender, devices, audience.notice);
    for (const d of devices) reached.add(d.id);
  }
  return outcomes;
}

/** Sends [notice] to [devices] as they are, removing any whose token is gone. */
export async function sendToDevices(
  store: DeviceStore,
  sender: Sender,
  devices: Device[],
  notice: Notice,
): Promise<Outcome> {
  if (devices.length === 0) return { sent: 0, failed: 0, removed: [] };
  // Cloud Messaging takes up to 500 messages per batch.
  const outcome: Outcome = { sent: 0, failed: 0, removed: [] };
  for (const group of chunks(devices, 500)) {
    const results = await sender.sendEach(group.map((d) => messageFor(d.data.token, notice)));
    for (const [i, result] of results.entries()) {
      if (result.ok) {
        outcome.sent++;
        continue;
      }
      outcome.failed++;
      if (isGone(result)) {
        await store.remove(group[i].id);
        outcome.removed.push(group[i].id);
      }
    }
  }
  return outcome;
}

/** The test notification Settings asks for. */
export const testNotice: Notice = {
  title: "BNP Scorer",
  body: "Updates reach this phone. You're all set.",
  data: { open: "test" },
};

/**
 * Whether a write to a device document asks for a test: `testRequestedAt`
 * newly set or changed. Timestamps compare by their string form.
 */
export function asksForTest(before: Record<string, unknown> | undefined, after: Record<string, unknown> | undefined): boolean {
  const now = after?.testRequestedAt;
  if (now === undefined || now === null) return false;
  return String(now) !== String(before?.testRequestedAt ?? "");
}

/**
 * The moment the scorer's app published with a ball (`MatchHighlight` in the
 * app): field names are a storage format.
 */
export interface Highlight {
  seq: number;
  kind: string;
  title: string;
  body: string;
}

/**
 * The highlight a write to `matches/{id}` adds: one present after, with a
 * [seq] it did not have before. A resent write (same seq) or an ordinary ball
 * (none) adds nothing.
 */
export function newHighlight(
  before: Record<string, unknown> | undefined,
  after: Record<string, unknown> | undefined,
): Highlight | null {
  const h = after?.highlight as Partial<Highlight> | undefined;
  if (!h || typeof h.seq !== "number" || typeof h.title !== "string" || typeof h.body !== "string") return null;
  const was = (before?.highlight as Partial<Highlight> | undefined)?.seq;
  if (was === h.seq) return null;
  return { seq: h.seq, kind: String(h.kind ?? ""), title: h.title, body: h.body };
}

/** What a follower sees; a tap opens the match live. */
export function highlightNotice(matchId: string, highlight: Highlight): Notice {
  return {
    title: highlight.title,
    body: highlight.body,
    data: { open: `match:${matchId}`, kind: highlight.kind },
  };
}

/**
 * Sends a match's new highlight to the phones following it that want match
 * updates, leaving out the scorer's own phones. [reached] holds the ids of
 * the phones it went to, so a cup update can leave them out.
 */
export async function sendHighlight(
  store: DeviceStore,
  sender: Sender,
  matchId: string,
  ownerUid: string | undefined,
  highlight: Highlight,
): Promise<Outcome & { reached: Set<string> }> {
  const followers = (await store.devicesFollowing(matchId)).filter(
    (d) => wants(d.data, "follow") && d.data.ownerUid !== ownerUid,
  );
  const outcome = await sendToDevices(store, sender, followers, highlightNotice(matchId, highlight));
  return { ...outcome, reached: new Set(followers.map((d) => d.id)) };
}

