import { describe, expect, it } from "vitest";

// The console's logic, imported as the module the browser runs.
import {
  addressLines,
  ago,
  contactLink,
  awardsIn,
  canApprove,
  chipsOf,
  dateText,
  historyText,
  isoOf,
  listingView,
  reportCount,
  reportGroups,
  reportKinds,
  reportOutcome,
  reportTabs,
  kindTitle,
  matchPage,
  reasonLabel,
  whatLine,
} from "../static/review.mjs";

const award = (fields: Record<string, unknown> = {}) => ({
  id: "m1-sixes-a1-i1-o7b3",
  kind: "sixes",
  status: "pending",
  withdrawn: false,
  playerName: "Siddiq Noor Mohamed",
  teamName: "Team B",
  opponentName: "Team C",
  over: 8,
  offBowlers: ["Arjun Patel"],
  createdAt: "2026-12-01T10:40:00.000Z",
  checks: {
    finished: true,
    playerClaimed: true,
    umpires: ["Rahul Nair", "Suresh P"],
    listedUmpires: 1,
    oversPerInnings: 10,
    playersPerSide: [11, 11],
  },
  ...fields,
});

describe("the tabs", () => {
  const awards = [
    award({ id: "a", createdAt: "2026-12-01T09:00:00Z" }),
    award({ id: "b", createdAt: "2026-12-01T11:00:00Z" }),
    award({ id: "c", status: "approved" }),
    award({ id: "d", status: "rejected" }),
    award({ id: "e", status: "approved", withdrawn: true }),
  ];

  it("sort each award into one tab, newest first", () => {
    expect(awardsIn(awards, "review").map((a: { id: string }) => a.id)).toEqual(["b", "a"]);
    expect(awardsIn(awards, "approved").map((a: { id: string }) => a.id)).toEqual(["c"]);
    expect(awardsIn(awards, "rejected").map((a: { id: string }) => a.id)).toEqual(["d"]);
    expect(awardsIn(awards, "withdrawn").map((a: { id: string }) => a.id)).toEqual(["e"]);
  });

  it("fall back to To review for an unknown tab", () => {
    expect(awardsIn(awards, "nonsense")).toHaveLength(2);
  });
});

describe("the trust checks", () => {
  it("are all reassuring for a finished, full-size, umpired match with a confirmed player", () => {
    expect(chipsOf(award())).toEqual([
      { ok: true, text: "Finished" },
      { ok: true, text: "Number confirmed" },
      { ok: true, text: "2 umpires (1 listed)" },
      { ok: true, text: "10 overs, 11 a side" },
    ]);
  });

  it("point at what is worth a look", () => {
    const small = award({
      checks: { finished: false, playerClaimed: false, umpires: [], oversPerInnings: 3, playersPerSide: [4, 4] },
    });
    expect(chipsOf(small)).toEqual([
      { ok: false, text: "Not finished" },
      { ok: false, text: "Number not confirmed" },
      { ok: false, text: "No umpire" },
      { ok: false, text: "3 overs, 4 a side" },
    ]);
  });

  it("show uneven sides, one umpire, and survive missing checks", () => {
    const uneven = award({ checks: { ...award().checks, umpires: ["A"], listedUmpires: 0, playersPerSide: [11, 9] } });
    expect(chipsOf(uneven).slice(2)).toEqual([
      { ok: true, text: "1 umpire" },
      { ok: true, text: "10 overs, 11 v 9" },
    ]);
    expect(chipsOf({}).every((c: { ok: boolean }) => !c.ok)).toBe(true);
  });
});

describe("the words", () => {
  it("name the kind, the opponent, the over and the bowler", () => {
    expect(kindTitle(award())).toBe("Hat-trick of sixes");
    expect(kindTitle(award({ kind: "wickets" }))).toBe("Hat-trick of wickets");
    expect(whatLine(award())).toBe("v Team C, over 8, off Arjun Patel");
    expect(whatLine(award({ offBowlers: ["A", "B"] }))).toBe("v Team C, over 8, off A and B");
    expect(whatLine(award({ kind: "wickets", offBowlers: [] }))).toBe("v Team C, over 8");
  });

  it("word the reasons and every history entry", () => {
    expect(reasonLabel("rulesNotMet")).toBe("Rules not met");
    expect(reasonLabel("unknown")).toBe("Other");
    const by = { email: "admin@example.com" };
    expect(historyText({ action: "found" })).toBe("Found by the server");
    expect(historyText({ action: "approved", by, gift: "Bat" })).toBe("Approved by admin@example.com: Bat");
    expect(historyText({ action: "rejected", by, reason: "duplicate", note: "Same match" })).toBe(
      "Rejected by admin@example.com: Duplicate (Same match)",
    );
    expect(historyText({ action: "giftSent", by })).toBe("Gift marked sent by admin@example.com");
    expect(historyText({ action: "withdrawn" })).toContain("took a ball back");
    expect(historyText({ action: "restored" })).toContain("again");
    expect(historyText({ action: "matchDeleted" })).toContain("deleted");
  });

  it("say how long ago, then the date in India's time", () => {
    const now = Date.parse("2026-12-01T12:00:00Z");
    expect(ago("2026-12-01T11:59:40Z", now)).toBe("just now");
    expect(ago("2026-12-01T11:30:00Z", now)).toBe("30 min ago");
    expect(ago("2026-12-01T10:00:00Z", now)).toBe("2 h ago");
    expect(ago("2026-11-29T12:00:00Z", now)).toBe("2 days ago");
    expect(ago("2026-11-01T10:40:00Z", now)).toBe(dateText("2026-11-01T10:40:00Z"));
    expect(dateText("2026-12-01T10:40:00Z")).toMatch(/1 Dec.*4:10/);
    expect(ago("nonsense", now)).toBe("");
  });

  it("link to the public match page, safely", () => {
    expect(matchPage("m 1&x")).toBe("https://bitsnpixs.github.io/bnp-scorer/match.html?id=m%201%26x");
  });
});

describe("a claim", () => {
  const claim = {
    name: "Siddiq Noor Mohamed",
    phone: "+919876543210",
    reach: "whatsapp",
    address: { line1: "12, Church Street", line2: null, town: "Marthandam", pin: "629165", state: "Tamil Nadu" },
  };

  it("gives the address on lines, leaving out what was not given", () => {
    expect(addressLines(claim.address)).toEqual(["12, Church Street", "Marthandam 629165", "Tamil Nadu"]);
    expect(addressLines({})).toEqual([]);
  });

  it("reaches the winner the way they asked", () => {
    expect(contactLink(claim)).toEqual({ href: "https://wa.me/919876543210", label: "WhatsApp +919876543210" });
    expect(contactLink({ ...claim, reach: "call" })).toEqual({ href: "tel:+919876543210", label: "Call +919876543210" });
    expect(contactLink({ ...claim, phone: "" })).toBeNull();
  });

  it("is told in the history", () => {
    expect(historyText({ action: "claimed" })).toBe("Claimed by the winner");
    expect(historyText({ action: "claimUpdated" })).toContain("changed their delivery details");
  });
});

describe("Approve", () => {
  it("is only for a pending hat-trick of a finished match, not withdrawn", () => {
    expect(canApprove(award())).toBe(true);
    expect(canApprove(award({ checks: { finished: false } }))).toBe(false);
    expect(canApprove(award({ withdrawn: true }))).toBe(false);
    expect(canApprove(award({ status: "approved" }))).toBe(false);
  });
});

describe("reported listings", () => {
  const ts = (iso: string) => ({ toDate: () => new Date(iso) });
  const reports = [
    { id: "r1", kind: "ground", targetId: "g1", reason: "Wrong details", reporterUid: "u1", createdAt: ts("2026-12-01T09:00:00Z") },
    { id: "r2", kind: "ground", targetId: "g1", reason: "Bad or rude photo: a selfie", reporterUid: "u2", createdAt: ts("2026-12-01T11:00:00Z") },
    { id: "r3", kind: "umpire", targetId: "uid9", reason: "Rude or fake", reporterUid: "u1", createdAt: ts("2026-12-01T10:00:00Z") },
    { id: "r4", kind: "boxes", targetId: "b1", reason: "x", reporterUid: "u3", createdAt: ts("2026-12-01T08:00:00Z"), status: "dismissed" },
    { id: "r5", kind: "academies", targetId: "a1", reason: "x", reporterUid: "u3", createdAt: null, status: "removed" },
    { id: "r6", kind: "matches", targetId: "m1", reason: "unknown kind", reporterUid: "u3" },
  ];

  it("group by listing, the latest reported first, in their tabs", () => {
    const open = reportGroups(reports, "open");
    expect(open.map((g: { id: string }) => g.id)).toEqual(["ground/g1", "umpire/uid9"]);
    expect(open[0].reports.map((r: { id: string }) => r.id)).toEqual(["r2", "r1"]);
    expect(open[0].latest).toBe("2026-12-01T11:00:00.000Z");
    expect(reportCount(open[0])).toBe("2 reports from 2 people");
    expect(reportCount(open[1])).toBe("1 report");
    expect(reportGroups(reports, "dismissed").map((g: { id: string }) => g.id)).toEqual(["boxes/b1"]);
    expect(reportGroups(reports, "removed").map((g: { id: string }) => g.id)).toEqual(["academies/a1"]);
    expect(reportGroups(reports, "nonsense")).toHaveLength(2);
    expect(reportTabs.map((t: { label: string }) => t.label)).toEqual(["Open", "Dismissed", "Taken down"]);
  });

  it("read times from text or Firestore", () => {
    expect(isoOf("2026-12-01T10:00:00Z")).toBe("2026-12-01T10:00:00Z");
    expect(isoOf({ seconds: 0 })).toBe("1970-01-01T00:00:00.000Z");
    expect(isoOf(null)).toBeNull();
  });

  it("show a listing's details and only the photos Worker's pictures", () => {
    const ground = listingView("ground", {
      name: "Melpuram Ground",
      town: "Marthandam",
      address: "Near the church",
      fee: 1500,
      whatsApp: "+919876543210",
      photoUrls: [
        "https://bnp-photos.quikfly-api.workers.dev/img/grounds/u1/g1-0.img?v=3",
        "https://evil.example.com/img/x.img",
        "javascript:alert(1)",
      ],
    });
    expect(ground).toEqual({
      title: "Melpuram Ground",
      subtitle: "Ground · Marthandam",
      lines: ["Near the church", "Fee ₹1500", "WhatsApp +919876543210"],
      photos: ["https://bnp-photos.quikfly-api.workers.dev/img/grounds/u1/g1-0.img?v=3"],
      gone: false,
    });
    const umpire = listingView("umpire", { name: "Rahul", town: "Nagercoil", places: "Kanyakumari", photoUrl: null });
    expect(umpire.subtitle).toBe("Umpire · Nagercoil");
    expect(umpire.lines).toEqual(["Works in Kanyakumari"]);
    expect(umpire.photos).toEqual([]);
    expect(listingView("boxes", null)).toMatchObject({ title: "Already gone", gone: true });
    expect(Object.keys(reportKinds)).toEqual(["ground", "scorer", "umpire", "academies", "boxes", "match"]);
  });

  it("show a reported match: who played, who scored it, and its page", () => {
    const match = listingView("match", {
      setup: {
        id: "hoo6 qm4r",
        teamA: { name: "Royal Strikers", players: [{ name: "Arun" }, { name: "Bala" }] },
        teamB: { name: "Marina Kings", players: [] },
        rules: { oversPerInnings: 10 },
        venue: "Main Ground",
      },
      events: [{}, {}, {}],
      ownerName: "Vignesh",
      createdAt: "2026-12-02T10:00:00.000Z",
    });
    expect(match.title).toBe("Royal Strikers v Marina Kings");
    expect(match.subtitle).toBe("Match · scored by Vignesh · Main Ground");
    expect(match.lines[0]).toMatch(/^10 overs · started 2 Dec.* · 3 entries scored$/);
    expect(match.lines.slice(1)).toEqual(["Royal Strikers: Arun, Bala", "Marina Kings: no players"]);
    expect(match.page).toBe("https://bitsnpixs.github.io/bnp-scorer/match.html?id=hoo6%20qm4r");
    expect(match.photos).toEqual([]);
    expect(listingView("match", {})).toMatchObject({ title: "A team v A team", subtitle: "Match · scored by A scorer", page: null });
    expect(listingView("match", null)).toMatchObject({ title: "Already gone", subtitle: "Match", gone: true });
  });

  it("say what was decided", () => {
    const by = { email: "admin@example.com" };
    expect(reportOutcome({ status: "dismissed", reviewedBy: by, reviewNote: "looks fine" })).toBe(
      "Dismissed by admin@example.com: looks fine",
    );
    expect(reportOutcome({ status: "removed", reviewedBy: by, reviewedAt: "2026-12-01T10:40:00Z" })).toMatch(/^Taken down by admin@example.com on 1 Dec/);
    expect(reportOutcome({})).toBe("Open");
  });
});
