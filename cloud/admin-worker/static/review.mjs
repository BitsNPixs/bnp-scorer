// What the admin console shows for a hat-trick award, worked out without the
// page or Firebase, so it is tested (test/review.test.ts); served as /review.js. The award's
// fields are written by the server (cloud/api/lib/awards.dart) and the
// review by the reviewAward Function (cloud/functions/src/review.ts).

/** The public page of a published match. */
export const matchPage = (matchId) =>
  `https://bitsnpixs.github.io/bnp-scorer/match.html?id=${encodeURIComponent(matchId)}`;

/** The tabs, in order, and which awards each holds. */
export const tabs = [
  { key: "review", label: "To review", holds: (a) => a.status === "pending" && a.withdrawn !== true },
  { key: "approved", label: "Approved", holds: (a) => a.status === "approved" && a.withdrawn !== true },
  { key: "rejected", label: "Rejected", holds: (a) => a.status === "rejected" && a.withdrawn !== true },
  { key: "withdrawn", label: "Withdrawn", holds: (a) => a.withdrawn === true },
];

/** The awards of tab [key], newest first. */
export function awardsIn(awards, key) {
  const tab = tabs.find((t) => t.key === key) ?? tabs[0];
  return awards.filter(tab.holds).sort((a, b) => String(b.createdAt ?? "").localeCompare(String(a.createdAt ?? "")));
}

export const kindTitle = (award) => (award.kind === "sixes" ? "Hat-trick of sixes" : "Hat-trick of wickets");

/** The reasons an admin may reject for, as the reviewAward Function stores them. */
export const reasons = [
  { key: "looksFake", label: "Looks fake" },
  { key: "rulesNotMet", label: "Rules not met" },
  { key: "duplicate", label: "Duplicate" },
  { key: "other", label: "Other" },
];
export const reasonLabel = (key) => reasons.find((r) => r.key === key)?.label ?? "Other";

/** Matches smaller than this are worth a closer look. */
export const smallMatch = { overs: 5, players: 6 };

/**
 * The trust checks as chips: `ok` when reassuring, `warn` when worth a
 * closer look. The admin decides; the chips only point.
 */
export function chipsOf(award) {
  const c = award.checks ?? {};
  const chips = [];
  chips.push(c.finished === true ? { ok: true, text: "Finished" } : { ok: false, text: "Not finished" });
  chips.push(c.playerClaimed === true ? { ok: true, text: "Number confirmed" } : { ok: false, text: "Number not confirmed" });
  const umpires = Array.isArray(c.umpires) ? c.umpires.length : 0;
  const listed = typeof c.listedUmpires === "number" ? c.listedUmpires : 0;
  chips.push(
    umpires === 0
      ? { ok: false, text: "No umpire" }
      : { ok: true, text: `${umpires} umpire${umpires === 1 ? "" : "s"}${listed ? ` (${listed} listed)` : ""}` },
  );
  const overs = typeof c.oversPerInnings === "number" ? c.oversPerInnings : 0;
  const sides = Array.isArray(c.playersPerSide) ? c.playersPerSide : [];
  const fewest = sides.length ? Math.min(...sides) : 0;
  const players = sides.length === 2 && sides[0] !== sides[1] ? `${sides[0]} v ${sides[1]}` : `${fewest} a side`;
  chips.push({
    ok: overs >= smallMatch.overs && fewest >= smallMatch.players,
    text: `${overs} over${overs === 1 ? "" : "s"}, ${players}`,
  });
  return chips;
}

/** "v Team C, over 8, off Arjun Patel", as on a card. */
export function whatLine(award) {
  const off = award.kind === "sixes" && Array.isArray(award.offBowlers) && award.offBowlers.length
    ? `, off ${award.offBowlers.join(" and ")}`
    : "";
  return `v ${award.opponentName ?? "?"}, over ${award.over ?? "?"}${off}`;
}

/** "2 h ago", "3 days ago", or the date. [now] in ms. */
export function ago(iso, now) {
  const at = Date.parse(iso ?? "");
  if (Number.isNaN(at)) return "";
  const minutes = Math.max(0, Math.round((now - at) / 60000));
  if (minutes < 1) return "just now";
  if (minutes < 60) return `${minutes} min ago`;
  const hours = Math.round(minutes / 60);
  if (hours < 24) return `${hours} h ago`;
  const days = Math.round(hours / 24);
  if (days < 7) return `${days} day${days === 1 ? "" : "s"} ago`;
  return dateText(iso);
}

/** "1 Dec, 4:10 pm" in India's time. */
export function dateText(iso) {
  const at = new Date(iso ?? "");
  if (Number.isNaN(at.getTime())) return "";
  return at.toLocaleString("en-IN", {
    timeZone: "Asia/Kolkata",
    day: "numeric",
    month: "short",
    hour: "numeric",
    minute: "2-digit",
  });
}

/** A history entry in words. */
export function historyText(entry) {
  const who = entry?.by?.email ? ` by ${entry.by.email}` : "";
  switch (entry?.action) {
    case "found":
      return "Found by the server";
    case "approved":
      return `Approved${who}: ${entry.gift ?? ""}`;
    case "rejected":
      return `Rejected${who}: ${reasonLabel(entry.reason)}${entry.note ? ` (${entry.note})` : ""}`;
    case "giftSent":
      return `Gift marked sent${who}`;
    case "giftNotSent":
      return `Gift marked not sent${who}`;
    case "withdrawn":
      return "Withdrawn: the scorer took a ball back";
    case "restored":
      return "Back again: the scorer scored it again";
    case "matchDeleted":
      return "Withdrawn: the match was deleted";
    case "claimed":
      return "Claimed by the winner";
    case "claimUpdated":
      return "The winner changed their delivery details";
    default:
      return String(entry?.action ?? "Unknown");
  }
}

/** Whether Approve may be pressed; the server checks again. */
export const canApprove = (award) =>
  award.status === "pending" && award.withdrawn !== true && award.checks?.finished === true;

/** A claim's address on lines, as on an envelope. */
export function addressLines(address) {
  const a = address ?? {};
  return [a.line1, a.line2, [a.town, a.pin].filter(Boolean).join(" "), a.state].filter((l) => typeof l === "string" && l.trim());
}

/**
 * How to reach the winner, as they asked: a WhatsApp chat or a call. The
 * number is the confirmed one on their account.
 */
export function contactLink(claim) {
  const phone = typeof claim?.phone === "string" ? claim.phone : "";
  const digits = phone.replace(/[^0-9]/g, "");
  if (!digits) return null;
  return claim.reach === "call"
    ? { href: `tel:+${digits}`, label: `Call ${phone}` }
    : { href: `https://wa.me/${digits}`, label: `WhatsApp ${phone}` };
}

// Reported Pavilion listings and published matches ("Something wrong?
// Report it" in the app). The
// app writes reports/{id}; the reviewReport Function
// (cloud/functions/src/reports.ts) closes them.

/** What a report can be about, and where that listing is kept. */
export const reportKinds = {
  ground: { collection: "grounds", label: "Ground" },
  scorer: { collection: "scorers", label: "Scorer" },
  umpire: { collection: "umpires", label: "Umpire" },
  academies: { collection: "academies", label: "Academy" },
  boxes: { collection: "boxes", label: "Box cricket & nets" },
  match: { collection: "matches", label: "Match" },
};

/** The report tabs, in order; a new report carries no status. */
export const reportTabs = [
  { key: "open", label: "Open", holds: (r) => r.status == null || r.status === "open" },
  { key: "dismissed", label: "Dismissed", holds: (r) => r.status === "dismissed" },
  { key: "removed", label: "Taken down", holds: (r) => r.status === "removed" },
];

/** An ISO time from text or a Firestore timestamp; null when neither. */
export function isoOf(value) {
  if (typeof value === "string") return value;
  if (value && typeof value.toDate === "function") return value.toDate().toISOString();
  if (value && typeof value.seconds === "number") return new Date(value.seconds * 1000).toISOString();
  return null;
}

/**
 * The reports of tab [key], one group per listing, the most recently
 * reported listing first; each group's reports newest first.
 */
export function reportGroups(reports, key) {
  const tab = reportTabs.find((t) => t.key === key) ?? reportTabs[0];
  const groups = new Map();
  for (const report of reports.filter(tab.holds)) {
    if (!Object.hasOwn(reportKinds, report.kind) || typeof report.targetId !== "string") continue;
    const id = `${report.kind}/${report.targetId}`;
    if (!groups.has(id)) groups.set(id, { id, kind: report.kind, targetId: report.targetId, reports: [] });
    groups.get(id).reports.push({ ...report, at: isoOf(report.createdAt) });
  }
  const list = [...groups.values()];
  for (const g of list) {
    g.reports.sort((a, b) => String(b.at ?? "").localeCompare(String(a.at ?? "")));
    g.latest = g.reports[0]?.at ?? null;
    g.reporters = new Set(g.reports.map((r) => r.reporterUid)).size;
  }
  return list.sort((a, b) => String(b.latest ?? "").localeCompare(String(a.latest ?? "")));
}

/** "2 reports from 2 people", "1 report". */
export function reportCount(group) {
  const n = group.reports.length;
  const people = group.reporters > 1 ? ` from ${group.reporters} people` : "";
  return `${n} report${n === 1 ? "" : "s"}${people}`;
}

/** Only pictures the photos Worker serves are shown. */
const photoPattern = /^https:\/\/[a-z0-9.-]+\.workers\.dev\/img\/[A-Za-z0-9/_.-]+(\?v=\d+)?$/;

/**
 * A listing as the admin needs to judge it: its name, kind and town, its
 * details on lines, and its photos. Null [listing]: already gone.
 */
export function listingView(kind, listing) {
  const label = reportKinds[kind]?.label ?? "Listing";
  if (!listing) return { title: "Already gone", subtitle: label, lines: [], photos: [], gone: true };
  const text = (v) => (typeof v === "string" && v.trim() ? v.trim() : null);
  if (kind === "match") {
    // A published match (`matches/{id}`): who played, who scored it, and
    // its page, where the whole scorecard is.
    const setup = listing.setup ?? {};
    const side = (team) => text(team?.name) ?? "A team";
    const names = (team) => (Array.isArray(team?.players) ? team.players.map((p) => text(p?.name)).filter(Boolean) : []);
    const overs = setup.rules?.oversPerInnings;
    const balls = Array.isArray(listing.events) ? listing.events.length : 0;
    return {
      title: `${side(setup.teamA)} v ${side(setup.teamB)}`,
      subtitle: [label, `scored by ${text(listing.ownerName) ?? "A scorer"}`, text(setup.venue)].filter(Boolean).join(" · "),
      lines: [
        [typeof overs === "number" && `${overs} overs`, text(listing.createdAt) && `started ${dateText(listing.createdAt)}`, `${balls} entries scored`]
          .filter(Boolean)
          .join(" · "),
        ...[setup.teamA, setup.teamB].map((team) => `${side(team)}: ${names(team).join(", ") || "no players"}`),
      ],
      photos: [],
      gone: false,
      page: typeof setup.id === "string" ? matchPage(setup.id) : null,
    };
  }
  const lines = [
    text(listing.address),
    text(listing.places) && `Works in ${text(listing.places)}`,
    text(listing.timings) && `Open ${text(listing.timings)}`,
    text(listing.note),
    typeof listing.fee === "number" && `Fee ₹${listing.fee}`,
    text(listing.whatsApp) && `WhatsApp ${text(listing.whatsApp)}`,
  ].filter(Boolean);
  const urls = Array.isArray(listing.photoUrls) ? listing.photoUrls : [listing.photoUrl];
  return {
    title: text(listing.name) ?? "(no name)",
    subtitle: [label, text(listing.town)].filter(Boolean).join(" · "),
    lines,
    photos: urls.filter((u) => typeof u === "string" && photoPattern.test(u)),
    gone: false,
  };
}

/** "Dismissed by admin@example.com: looks fine", for a closed report. */
export function reportOutcome(report) {
  const what = report?.status === "removed" ? "Taken down" : report?.status === "dismissed" ? "Dismissed" : "Open";
  const who = report?.reviewedBy?.email ? ` by ${report.reviewedBy.email}` : "";
  const when = report?.reviewedAt ? ` on ${dateText(report.reviewedAt)}` : "";
  return `${what}${who}${when}${report?.reviewNote ? `: ${report.reviewNote}` : ""}`;
}
