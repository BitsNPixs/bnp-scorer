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
