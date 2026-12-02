// The admin console (docs/ROADMAP.md "Hat-trick rewards", step 3, and the
// reported Pavilion listings). Only admins reach it: Cloudflare Access and
// the Worker stand at the door. Data comes from Firestore with the admin's
// own Firebase sign-in (the rules let only accounts with the `admin` claim
// read awards and reports), and every change goes through the reviewAward
// or reviewReport Function. Values are always set as text, never as
// HTML.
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
  listingView,
  matchPage,
  reasonLabel,
  reasons,
  reportCount,
  reportGroups,
  reportKinds,
  reportOutcome,
  reportTabs,
  tabs,
  whatLine,
} from "./review.js";

const firebaseConfig = {
  apiKey: "AIzaSyBrEnzfMpp5wCwnOzNwRo0Lm0oPCXjVC-c",
  authDomain: "bnp-scorer.firebaseapp.com",
  projectId: "bnp-scorer",
  appId: "1:482745302753:web:5355e24b83a0088bcc41a0",
};
const SDK = "https://www.gstatic.com/firebasejs/13.4.0";
const root = document.getElementById("app");

/** An element with a class, text and children; text is never parsed. */
function el(tag, className, text, ...children) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text != null) node.textContent = String(text);
  for (const child of children) if (child) node.append(child);
  return node;
}

function button(label, className, onClick, disabled = false) {
  const b = el("button", `btn ${className}`, label);
  b.type = "button";
  b.disabled = disabled;
  b.addEventListener("click", onClick);
  return b;
}

function show(...nodes) {
  root.replaceChildren(...nodes);
  window.scrollTo(0, 0);
}

function topBar(user, onSignOut) {
  const bar = el("header", "top", null, el("span", "logo"), el("b", null, "BNP Scorer"), el("span", "tag", "ADMIN"));
  if (user) {
    const me = button((user.email ?? "?").slice(0, 2).toUpperCase(), "me", onSignOut);
    me.title = `Signed in as ${user.email}. Tap to sign out.`;
    bar.append(me);
  }
  return bar;
}

function message(title, text, ...actions) {
  return el("main", "center", null, el("span", "logo big"), el("h1", null, title), el("p", null, text), ...actions);
}

async function start() {
  let doorEmail = null;
  try {
    doorEmail = (await (await fetch("/api/whoami", { cache: "no-store" })).json()).email;
  } catch {
    show(topBar(), message("Could not check who you are", "Reload the page."));
    return;
  }

  const { initializeApp } = await import(`${SDK}/firebase-app.js`);
  const authLib = await import(`${SDK}/firebase-auth.js`);
  const fs = await import(`${SDK}/firebase-firestore.js`);
  const fn = await import(`${SDK}/firebase-functions.js`);
  const app = initializeApp(firebaseConfig);
  const auth = authLib.getAuth(app);
  await authLib.setPersistence(auth, authLib.browserLocalPersistence);
  const db = fs.getFirestore(app);
  const functions = fn.getFunctions(app, "asia-south1");
  const review = fn.httpsCallable(functions, "reviewAward");
  const reviewReport = fn.httpsCallable(functions, "reviewReport");
  const signOut = () => authLib.signOut(auth);

  let stopList = null;
  let stopHistory = null;
  let stopClaim = null;
  let stopReports = null;
  let stopListing = null;
  let awards = [];
  let reports = [];
  /** Why reports could not load, shown in their section only. */
  let reportsError = null;
  let ready = false;
  let user = null;
  /** What is on screen, so a live update never wipes what is being typed. */
  let view = { page: "list", id: null, json: null, gift: null };

  const stopAll = () => {
    stopList?.();
    stopHistory?.();
    stopClaim?.();
    stopReports?.();
    stopListing?.();
    stopList = stopHistory = stopClaim = stopReports = stopListing = null;
  };

  authLib.onAuthStateChanged(auth, async (signedIn) => {
    stopAll();
    user = signedIn;
    if (!user) {
      const go = button("Continue with Google", "google", async () => {
        try {
          await authLib.signInWithPopup(auth, new authLib.GoogleAuthProvider());
        } catch (e) {
          show(topBar(), message("Sign-in did not finish", `${e?.code ?? e}. Try again.`, go));
        }
      });
      show(
        topBar(),
        message(
          "Welcome",
          `Cloudflare let you in as ${doorEmail}. One more step on this device, to load the data. Use the same account.`,
          go,
        ),
      );
      return;
    }
    if ((user.email ?? "").toLowerCase() !== (doorEmail ?? "").toLowerCase()) {
      show(
        topBar(user, signOut),
        message("A different account", `You signed in to Google as ${user.email}, but the door let in ${doorEmail}. Sign out and use the same account.`, button("Sign out", "ghost", signOut)),
      );
      return;
    }
    // Picks up an admin flag granted since the last sign-in.
    const token = await user.getIdTokenResult(true);
    if (token.claims.admin !== true) {
      show(
        topBar(user, signOut),
        message("Not an admin yet", `${user.email} is let in at the door but has no admin flag. The owner adds it with scripts/admin.mjs; then sign out and in.`, button("Sign out", "ghost", signOut)),
      );
      return;
    }
    const list = fs.query(fs.collection(db, "awards"), fs.orderBy("createdAt", "desc"), fs.limit(300));
    stopList = fs.onSnapshot(
      list,
      (snapshot) => {
        awards = snapshot.docs.map((d) => ({ id: d.id, ...d.data() }));
        const first = !ready;
        ready = true;
        if (first || view.page === "list") return route();
        if (view.page === "award") {
          // Redrawn only when this award changed, keeping a gift being typed.
          const now = awards.find((a) => a.id === view.id);
          if (JSON.stringify(now ?? null) !== view.json) showAward(view.id, view.gift?.value);
        }
        // The reject form is never redrawn under the admin's fingers.
      },
      (e) => show(topBar(user, signOut), message("Could not load hat-tricks", String(e?.message ?? e))),
    );
    stopReports = fs.onSnapshot(
      fs.query(fs.collection(db, "reports"), fs.orderBy("createdAt", "desc"), fs.limit(500)),
      (snapshot) => {
        reports = snapshot.docs.map((d) => ({ id: d.id, ...d.data() }));
        reportsError = null;
        if (!ready) return;
        if (view.page === "list" || view.page === "reports") return route();
        if (view.page === "report") {
          // Redrawn only when this listing's reports changed, keeping a note being typed.
          if (JSON.stringify(groupOf(view.id) ?? null) !== view.json) showReport(view.id, view.note?.value);
        }
      },
      (e) => {
        // Hat-tricks keep working; only the Reports section says so.
        reportsError = String(e?.message ?? e);
        if (ready && view.page === "reports") route();
      },
    );
    show(topBar(user, signOut), message("Loading…", ""));
  });

  window.addEventListener("hashchange", () => route());

  function route() {
    if (!ready || !user) return;
    const hash = location.hash.replace(/^#\/?/, "");
    const [page, arg, more] = hash.split("/");
    if (page === "award" && arg) return showAward(decodeURIComponent(arg));
    stopHistory?.();
    stopClaim?.();
    stopHistory = stopClaim = null;
    if (page === "report" && arg && more) return showReport(`${arg}/${decodeURIComponent(more)}`);
    stopListing?.();
    stopListing = null;
    if (page === "reports") return showReports(reportTabs.some((t) => t.key === arg) ? arg : "open");
    view = { page: "list", id: null, json: null, gift: null };
    showList(tabs.some((t) => t.key === page) ? page : "review");
  }

  /** Hat-tricks or reports, with how many wait in each. */
  function sections(active) {
    const waiting = { awards: awardsIn(awards, "review").length, reports: reportGroups(reports, "open").length };
    const nav = el("nav", "sections");
    for (const [key, label, href] of [["awards", "Hat-tricks", "#/review"], ["reports", "Reports", "#/reports"]]) {
      const a = el("a", `section${key === active ? " on" : ""}`, label);
      a.href = href;
      if (waiting[key]) a.append(el("i", null, waiting[key]));
      nav.append(a);
    }
    return nav;
  }

  function showList(key) {
    const bar = el("nav", "tabs");
    for (const tab of tabs) {
      const count = awardsIn(awards, tab.key).length;
      const a = el("a", `tab${tab.key === key ? " on" : ""}`, tab.label);
      a.href = `#/${tab.key}`;
      if (count) a.append(el("i", null, count));
      bar.append(a);
    }
    const shown = awardsIn(awards, key);
    const cards = shown.length
      ? shown.map((award) => card(award))
      : [el("p", "empty", key === "review" ? "Nothing to review. New hat-tricks appear here as they are scored." : "None.")];
    show(topBar(user, signOut), sections("awards"), bar, ...cards);
    bar.querySelector(".on")?.scrollIntoView({ block: "nearest", inline: "nearest" });
  }

  function groupOf(id) {
    for (const tab of reportTabs) {
      const found = reportGroups(reports, tab.key).find((g) => g.id === id);
      if (found) return found;
    }
    return null;
  }

  function showReports(key) {
    view = { page: "reports", id: null, json: null, gift: null };
    const bar = el("nav", "tabs");
    for (const tab of reportTabs) {
      const count = reportGroups(reports, tab.key).length;
      const a = el("a", `tab${tab.key === key ? " on" : ""}`, tab.label);
      a.href = `#/reports/${tab.key}`;
      if (count) a.append(el("i", null, count));
      bar.append(a);
    }
    const groups = reportGroups(reports, key);
    const cards = reportsError
      ? [el("p", "error", `Could not load reports: ${reportsError}`)]
      : groups.length
      ? groups.map((group) => reportCard(group))
      : [el("p", "empty", key === "open" ? "No open reports. What players report from the Pavilion appears here." : "None.")];
    show(topBar(user, signOut), sections("reports"), bar, ...cards);
  }

  function kindIcon(kind) {
    return el("span", "kind rep", { ground: "G", scorer: "S", umpire: "U", academies: "A", boxes: "B", match: "M" }[kind] ?? "?");
  }

  /** Listing names by group id, looked up once per page load. */
  const names = new Map();

  function reportCard(group) {
    const head = el(
      "div",
      "row",
      null,
      kindIcon(group.kind),
      el("div", "who", null, el("b", null, reportKinds[group.kind].label), el("span", null, reportCount(group))),
      el("span", "when", ago(group.latest, Date.now())),
    );
    // The report keeps only the listing's id: its name is looked up once.
    names.get(group.id) ??
      names.set(
        group.id,
        fs.getDoc(fs.doc(db, reportKinds[group.kind].collection, group.targetId)).then(
          (snap) => listingView(group.kind, snap.exists() ? snap.data() : null),
          () => null,
        ),
      );
    names.get(group.id).then((listing) => {
      if (!listing) return;
      head.querySelector(".who b").textContent = listing.title;
      head.querySelector(".who span").textContent = `${listing.subtitle} · ${reportCount(group)}`;
    });
    const reasonsShown = el("ul", "reasons", null, ...group.reports.slice(0, 3).map((r) => el("li", null, r.reason ?? "")));
    const body = [head, reasonsShown];
    if (group.reports.length > 3) body.push(el("p", "note", `and ${group.reports.length - 3} more`));
    if (group.reports[0].status && group.reports[0].status !== "open") body.push(el("p", "note", reportOutcome(group.reports[0])));
    const open = el("a", "btn go", group.reports[0].status && group.reports[0].status !== "open" ? "Details" : "Review");
    open.href = `#/report/${group.kind}/${encodeURIComponent(group.targetId)}`;
    body.push(el("div", "btns", null, open));
    return el("section", "card", null, ...body);
  }

  function showReport(id, typedNote) {
    const group = groupOf(id);
    view = { page: "report", id, json: JSON.stringify(group ?? null), gift: null, note: null };
    const back = el("a", "back", "← Reports");
    back.href = "#/reports";
    if (!group) {
      show(back, message("Not found", "These reports are no longer there."));
      return;
    }
    const listingBox = el("section", "card", null, el("p", "note", "Loading the listing…"));
    const open = group.reports.some((r) => r.status == null || r.status === "open");
    const parts = [
      back,
      el("div", "h", null, el("h2", null, reportKinds[group.kind].label), el("p", null, `${reportCount(group)} · last ${ago(group.latest, Date.now())}`)),
      listingBox,
      el(
        "section",
        "card",
        null,
        el("label", null, "What players said"),
        el(
          "ul",
          "checks",
          null,
          ...group.reports.map((r) =>
            el("li", null, null, el("span", "m warn", "!"), el("div", null, r.reason ?? "", el("span", null, `${dateText(r.at)}${r.status && r.status !== "open" ? ` · ${reportOutcome(r)}` : ""}`))),
          ),
        ),
      ),
    ];
    if (open) parts.push(decideReport(group, typedNote));
    show(...parts);

    stopListing?.();
    stopListing = fs.onSnapshot(
      fs.doc(db, reportKinds[group.kind].collection, group.targetId),
      (snap) => listingBox.replaceChildren(...listingParts(listingView(group.kind, snap.exists() ? snap.data() : null)).filter(Boolean)),
      () => listingBox.replaceChildren(el("p", "note", "Could not load the listing.")),
    );
  }

  function listingParts(listing) {
    const photos = el(
      "div",
      "photos",
      null,
      ...listing.photos.map((url) => {
        const img = el("img");
        img.src = url;
        img.alt = "";
        img.loading = "lazy";
        img.referrerPolicy = "no-referrer";
        return img;
      }),
    );
    let page = null;
    if (listing.page) {
      page = el("a", "btn ghost", "Open the match page");
      page.href = listing.page;
      page.target = "_blank";
      page.rel = "noreferrer";
    }
    return [
      el("b", "listing", listing.title),
      el("p", "note", listing.subtitle),
      ...listing.lines.map((line) => el("p", "detail", line)),
      page,
      listing.photos.length ? photos : null,
      listing.gone ? el("p", "warn-note", "Its owner removed it, or it was taken down already. Dismiss or take down to close the reports.") : null,
    ];
  }

  function decideReport(group, typedNote) {
    const note = el("textarea", "input");
    view.note = note;
    if (typedNote) note.value = typedNote;
    note.maxLength = 300;
    note.placeholder = "Optional: why, for the record";
    const send = async (action, buttonEl) => {
      errorBox?.remove();
      buttonEl.disabled = true;
      try {
        await reviewReport({ kind: group.kind, targetId: group.targetId, action, note: note.value });
        location.hash = action === "dismiss" ? "#/reports/dismissed" : "#/reports/removed";
      } catch (e) {
        errorBox = el("p", "error", e?.message ?? String(e));
        root.prepend(errorBox);
        window.scrollTo(0, 0);
        buttonEl.disabled = false;
      }
    };
    const dismiss = button("Dismiss", "ghost", () => send("dismiss", dismiss));
    const isMatch = group.kind === "match";
    const takeDown = button("Take down", "danger", () => {
      const sure = isMatch
        ? "Take this match down? It is removed for everyone, with its page and its place in players' careers, and its scorer cannot publish it again. It stays on the scorer's own phone."
        : `Take this ${reportKinds[group.kind].label.toLowerCase()} listing down? It is deleted from the Pavilion for everyone; its owner can add it again.`;
      if (window.confirm(sure)) send("takeDown", takeDown);
    });
    return el(
      "section",
      "card",
      null,
      el("label", null, "Note"),
      note,
      el("div", "btns", null, dismiss, takeDown),
      el(
        "p",
        "note",
        isMatch
          ? "Dismiss keeps the match. Take down removes it for everyone and stops it being published again. Either closes every open report on it; the reporters and the scorer are not told."
          : "Dismiss keeps the listing. Take down deletes it. Either closes every open report on it; the reporters and the owner are not told.",
      ),
    );
  }

  function kindBadge(award) {
    return el("span", `kind ${award.kind === "sixes" ? "six" : "w"}`, award.kind === "sixes" ? "6" : "W");
  }

  function card(award) {
    const head = el(
      "div",
      "row",
      null,
      kindBadge(award),
      el("div", "who", null, el("b", null, award.playerName), el("span", null, `${kindTitle(award)} · ${award.teamName}`)),
      el("span", "when", award.checks?.finished ? ago(award.createdAt, Date.now()) : "Live"),
    );
    const line = el("p", "line", `${whatLine(award)} · scored by ${award.ownerName ?? "a scorer"}`);
    const body = [head, line];
    if (award.status === "approved") {
      body.push(giftRow(award));
    } else if (award.status === "rejected") {
      body.push(el("p", "line", `Rejected: ${reasonLabel(award.reason)}${award.note ? ` (${award.note})` : ""}`));
    } else {
      body.push(chipRow(award));
    }
    if (award.withdrawn) {
      body.push(el("p", "warn-note", award.matchGone ? "Withdrawn: the match was deleted." : "Withdrawn: the scorer took a ball back after review. Check the match before sending anything."));
    }
    const open = el("a", "btn ghost", "Open match ↗");
    open.href = matchPage(award.matchId);
    open.target = "_blank";
    open.rel = "noopener noreferrer";
    const details = el("a", "btn go", award.status === "pending" ? "Review" : "Details");
    details.href = `#/award/${encodeURIComponent(award.id)}`;
    body.push(el("div", "btns", null, open, details));
    return el("section", `card${award.withdrawn ? " struck" : ""}`, null, ...body);
  }

  function chipRow(award) {
    return el("div", "chips", null, ...chipsOf(award).map((c) => el("span", `chip ${c.ok ? "ok" : "warn"}`, c.text)));
  }

  function giftRow(award) {
    const toggle = el("input");
    toggle.type = "checkbox";
    toggle.checked = award.giftSent === true;
    toggle.addEventListener("change", () => act(award, { action: "giftSent", sent: toggle.checked }, () => (toggle.checked = !toggle.checked)));
    const label = el("label", "toggle", "Gift sent ", toggle);
    const row = el("div", "gift", null, el("span", null, "Gift: "), el("b", null, award.gift ?? ""), label);
    const who = award.reviewedBy?.email ? `Approved by ${award.reviewedBy.email} on ${dateText(award.reviewedAt)}` : "";
    const told = award.announcedAt ? ` · announced ${dateText(award.announcedAt)}` : " · announcing…";
    const claimed = award.claimedAt ? ` · claimed ${dateText(award.claimedAt)}` : " · not claimed yet";
    const sent = award.giftSent && award.giftSentAt ? ` · sent ${dateText(award.giftSentAt)}` : "";
    return el("div", null, null, row, el("p", "note", who + told + claimed + sent));
  }

  let errorBox = null;

  /** Sends one review; true when the server took it. */
  async function act(award, data, undo) {
    errorBox?.remove();
    try {
      await review({ awardId: award.id, ...data });
      return true;
    } catch (e) {
      undo?.();
      errorBox = el("p", "error", e?.message ?? String(e));
      root.prepend(errorBox);
      window.scrollTo(0, 0);
      return false;
    }
  }

  function showAward(id, typedGift) {
    const award = awards.find((a) => a.id === id);
    view = { page: "award", id, json: JSON.stringify(award ?? null), gift: null };
    const back = el("a", "back", "← Hat-tricks");
    back.href = "#/review";
    if (!award) {
      show(back, message("Not found", "This hat-trick is no longer there."));
      return;
    }
    const balls = el(
      "div",
      "balls",
      null,
      ...(Array.isArray(award.balls) ? award.balls : []).map((b) => el("span", `b ${b.kind}${b.part ? " ring" : ""}`, b.label)),
    );
    const open = el("a", null, "Open the match ↗");
    open.href = matchPage(award.matchId);
    open.target = "_blank";
    open.rel = "noopener noreferrer";
    const c = award.checks ?? {};
    const check = (ok, title, detail) =>
      el("li", null, null, el("span", `m ${ok ? "ok" : "warn"}`, ok ? "✓" : "!"), el("div", null, title, detail ? el("span", null, detail) : null));
    const umpires = Array.isArray(c.umpires) && c.umpires.length ? `Umpires: ${c.umpires.join(", ")}` : "No umpire named";
    const chips = chipsOf(award);
    const checks = el(
      "ul",
      "checks",
      null,
      check(c.finished === true, c.finished ? "Match finished" : "Match not finished yet", c.finished ? null : "Approve waits until it is."),
      check(c.playerClaimed === true, c.playerClaimed ? "Player confirmed their number" : "Player has not confirmed their number", "So BNP can reach them for the gift"),
      check(chips[2].ok, umpires, c.listedUmpires ? `${c.listedUmpires} listed in the Pavilion` : null),
      check(chips[3].ok, chips[3].text, c.venue ? `At ${c.venue}` : null),
      check(true, `Scored by ${award.ownerName ?? "a scorer"}, signed in`, `Match started ${dateText(award.matchCreatedAt)}`),
    );
    const parts = [
      back,
      el("div", "h", null, el("h2", null, award.playerName), el("p", null, `${kindTitle(award)} for ${award.teamName} v ${award.opponentName} · ${dateText(award.createdAt)}`)),
      el("section", "card", null, balls, el("p", "note", null, `${whatLine(award)} · `, open)),
      el("section", "card", null, checks),
    ];
    if (award.withdrawn) parts.push(el("p", "warn-note pad", "Withdrawn: check the match before doing anything."));
    if (award.status === "pending") parts.push(decide(award, typedGift));
    else if (award.status === "approved") {
      const claimBox = el("div", "claim", award.giftSent ? "Gift sent: the winner's details were deleted." : "Waiting for the winner to claim…");
      parts.push(el("section", "card", null, giftRow(award), claimBox));
      stopClaim?.();
      stopClaim = award.giftSent
        ? null
        : fs.onSnapshot(
            fs.doc(db, "awardClaims", id),
            (snap) => claimBox.replaceChildren(...(snap.exists() ? claimLines(snap.data()) : [el("span", null, "Not claimed yet. The winner claims from their profile in the app.")])),
            () => claimBox.replaceChildren(el("span", null, "Could not load the claim.")),
          );
    }
    else if (award.status === "rejected") parts.push(el("section", "card", null, el("p", null, `Rejected: ${reasonLabel(award.reason)}${award.note ? ` (${award.note})` : ""}`)));
    const history = el("ul", "checks");
    parts.push(el("section", "card", null, el("label", null, "History"), history));
    show(...parts);

    stopHistory?.();
    stopHistory = fs.onSnapshot(
      fs.query(fs.collection(db, "awards", id, "history"), fs.orderBy("at", "asc")),
      (snapshot) =>
        history.replaceChildren(
          ...snapshot.docs.map((d) => el("li", null, null, el("span", "m ok", "•"), el("div", null, historyText(d.data()), el("span", null, dateText(d.data().at))))),
        ),
      () => history.replaceChildren(el("li", null, "Could not load the history.")),
    );
  }

  function claimLines(claim) {
    const link = contactLink(claim);
    const reach = link ? el("a", "btn ghost", link.label) : null;
    if (reach) {
      reach.href = link.href;
      reach.target = "_blank";
      reach.rel = "noopener noreferrer";
    }
    return [
      el("b", null, `Claimed ${dateText(claim.claimedAt)}`),
      el("p", "note", `${claim.name ?? ""} · prefers ${claim.reach === "call" ? "a call" : "WhatsApp"}`),
      el("p", "address", addressLines(claim.address).join("\n")),
      el("p", "note", "Deleted when you mark the gift sent."),
      reach ? el("div", "btns", null, reach) : null,
    ];
  }

  function decide(award, typedGift) {
    const gift = el("input", "input");
    view.gift = gift;
    if (typedGift) gift.value = typedGift;
    gift.maxLength = 120;
    // Typed to read on in the announcement: "...and wins an SS cricket bat".
    gift.placeholder = "e.g. an SS cricket bat";
    const approve = button("Approve", "go", async () => {
      approve.disabled = true;
      await act(award, { action: "approve", gift: gift.value });
      approve.disabled = !canApprove(award);
    }, !canApprove(award));
    const reject = button("Reject…", "no", () => {
      stopHistory?.();
      stopHistory = null;
      showReject(award);
    });
    const why = canApprove(award)
      ? "The server checks again before saving: admin, match finished, still to review."
      : "Approve waits until the match is finished: an undo can still take it back.";
    return el(
      "section",
      "card",
      null,
      el("label", null, "Gift, as it reads after \"…and wins\""),
      gift,
      el("div", "btns", null, reject, approve),
      el("p", "note", `${why} Approving announces it to everyone with BNP Scorer news on.`),
    );
  }

  function showReject(award) {
    view = { page: "reject", id: award.id, json: null, gift: null };
    let picked = null;
    const choices = el("div", "chips");
    const note = el("textarea", "input");
    note.maxLength = 300;
    note.placeholder = "Optional; needed for Other";
    for (const r of reasons) {
      const chip = button(r.label, "chip pick", () => {
        picked = r.key;
        errorBox?.remove();
        for (const c of choices.children) c.classList.toggle("on", c === chip);
      });
      choices.append(chip);
    }
    // The address is still this award's, so going back redraws it directly.
    const toAward = (event) => {
      event.preventDefault();
      showAward(award.id);
    };
    const back = el("a", "back", `← ${award.playerName}`);
    back.href = `#/award/${encodeURIComponent(award.id)}`;
    back.addEventListener("click", toAward);
    const confirm = button("Reject", "danger", async () => {
      if (!picked) {
        errorBox?.remove();
        errorBox = el("p", "error", "Pick a reason.");
        root.prepend(errorBox);
        return;
      }
      confirm.disabled = true;
      const done = await act(award, { action: "reject", reason: picked, note: note.value });
      confirm.disabled = false;
      if (done) location.hash = "#/rejected";
    });
    const cancel = button("Cancel", "ghost", toAward);
    show(
      back,
      el("div", "h", null, el("h2", null, "Reject this hat-trick?"), el("p", null, "The player is not told; it moves to Rejected.")),
      el("section", "card", null, el("label", null, "Reason"), choices, el("label", null, "Note"), note, el("div", "btns", null, cancel, confirm)),
    );
  }
}

start().catch((e) => show(topBar(), message("Something went wrong", String(e?.message ?? e))));
