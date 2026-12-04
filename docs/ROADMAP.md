# Roadmap, decisions and open issues

## Product context
- **Owner:** BitsNPixs Technologies Private Limited (BNP). **Product:** BNP Scorer.
- **Brief:** replicate the core of [CricHeroes](https://cricheroes.com/) for
  Android and iOS with Flutter. The owner considered multi-sport and narrowed
  it to **cricket only**.
- **Users:** local / gully / club scorers, often on cheap Android phones at
  grounds with poor network. Scoring must work offline and be quick to learn.
- **UI bar:** "user friendly and eye-catching". Big touch targets, the next
  action always visible, strong colours, readable in sunlight.
- **Name:** "Crease" was dropped because another cricket app uses it. Check
  any future name on both stores.

## Agreed stack (target) and what v0.1 actually uses
| Area | Target | v0.1 | Why the difference |
| --- | --- | --- | --- |
| App | Flutter, Riverpod | Flutter 3.32+, Riverpod 3 | — |
| Routing | go_router | `Navigator` | 15 screens, no deep links yet. Add go_router with them |
| Models | freezed + json_serializable | hand-written | Builds without build_runner |
| Offline store | Drift (SQLite) | shared_preferences behind repositories | Enough for v0.1. Swap via the interfaces |
| Backend | Firebase on the free Spark plan: Auth (Google), Firestore; later FCM | Auth (Google) and Firestore: matches, tournaments, schedules | FCM not needed yet |
| Charts | fl_chart (wagon wheel, Manhattan, worm) | hand-drawn on a canvas | Keeps out a dependency; three simple charts did not need one |
| Sharing, files | — | share_plus, file_picker behind `DeviceFiles` | Needs platform code |
| QR codes | — | qr_flutter (team invites) | Drawing a QR by hand is not worth it |
| Photos | — | Cloudflare R2 behind a Worker (`cloud/photos-worker`), image_picker | Owner's choice; free downloads, and the app holds no keys |
| Stats at scale | Postgres later, only if Firestore aggregates hurt | — | Keep the event log portable |

## Next, in order (as of 2026-12-02)
**Pick up here (2026-12-04).** Tournaments are done, all four slices
(the web pages on 2026-12-04, committed, not pushed). The owner chose the
current site's night-ground look for the new website (mockups direction
B), so later pages follow `site/matches.css`. Next: players. Waiting on
the owner, in this order:
1. Run `sh cloud/api/deploy.sh` then `sh cloud/api/rebuild.sh`, so stored
   tournament pages carry the "bye" mark slice 3 reads.
2. Push, so GitHub Pages serves the tournament pages.
3. Say whether to release 0.9.0-beta.15. It would carry the fix for
   published tournaments never arriving, the watched cup reading the
   stored page, and the three small fixes of 2026-12-03. Until a phone
   has it, the live database holds no tournament, so the tournament
   trigger and the watched cup are proven only in the emulator and in
   tests. A temporary test cup written to the live database would prove
   them sooner; not done without the owner's word.
4. Say when the trial Worker `bnp-web-trial` may be deleted, and whether
   its link showed the score in a WhatsApp preview.
5. A kinder message than "no longer published" for a cup the server has
   not copied yet, if wanted.
After the tournament web page: players, teams, the Pavilion, then
leaderboards and search, each end to end.

**You're playing, Not me and Tell the team (2026-12-02) are built and
deployed (rules, indexes, Functions) and pushed; not on a phone**
("Notifications" step 6). Try with two phones: a signed-in scorer picking
a player who confirmed their number and has My teams on. The pushes reach
beta.10; the Matches card, Not me and Tell the team are in beta.11
(build 12), released 2026-12-02 (GitHub Release `v0.9.0-beta.11`) and on
the owner's Android phone. The sign-in SMS that "did not work" there was
a number on Firebase's test list (no SMS is ever sent to one); a real
number worked on the iPhone and on another Android phone. Before testers:
take real numbers off the test list.
**0.9.0-beta.13 (build 14) released 2026-12-02** (GitHub Release
`v0.9.0-beta.13`; the website's download serves it) with four pieces, all
deployed the same day (API server and its rebuild by the owner; rules,
index, Functions and the admin console on the owner's word): report a
match, notices for a match set for later, Everyone's matches read from
the server's cards, and careers read from the server's stored lines
(website stage 5, both halves). **Nothing in it has been tried on a
phone;** the owner installs it from the website. To try: your own
profile shows the same numbers as beta.12; Matches › Everyone looks
unchanged; another scorer's match has Report this match in its menu; a
match set for later reaches both squads (two phones); a reported match
in the admin console in a browser.
**Leave a team (2026-12-02) is built, deployed (rules, indexes,
Functions) and released in beta.12 (build 13)** ("Notifications" step 7).
The owner installed it on the Android phone from the website the same
day. Still to do: a try with two phones.
**Stage 5 finished (2026-12-03), server side live:** a team's stats
come from the server's stored lines, and the lists of a team's, a
ground's, a scorer's and an umpire's matches (and the counts) from its
cards, so no page downloads whole matches for a list any more. The server
now stores `teamIds`, `groundId` and `umpireIds` on cards, and `teamIds`
and each innings' score on lines. **Go-live order (it matters: a build
before the rebuild shows only the phone's own matches on those pages):**
the owner runs `sh cloud/api/deploy.sh` then `sh cloud/api/rebuild.sh`;
then the five new indexes (`firebase deploy --only firestore:indexes`, on
the owner's word), waiting until they are built; then an app build.
Steps one to three were done on 2026-12-03 and checked live; only the app
build is left.

**0.9.0-beta.10 (build 11) released 2026-12-01** with items 2 to 2d and
the iOS polish below; their rules, Functions and admin console are
deployed. Still to try on phones: handing over (two phones), cup details,
Organisers, and on the iPhone the contact picker and an invite link.
The owner's Android phone runs beta.10; the iPhone still has beta.9 (its
beta.10 build is made; install when it is plugged in).

Done on 2026-12-01: hat-trick rewards steps 1 to 4, all deployed (rules,
Functions, API, website); the six test awards from the owner's trial were
deleted first. **0.9.0-beta.9 (build 10) released** the same day as GitHub
Release `v0.9.0-beta.9` (notes `docs/releases/0.9.0-beta.9.md`), the
first built and upload-signed on the Mac (key in `~/.bnp/`, README "Beta
builds"); the website's download serves it. Installed over beta.8 on the
owner's Android phone (data kept) and on the iPhone (Personal Team build,
lapses after about 7 days; no push on iOS).

0. **Gifts tried for real (2026-12-01), all as expected:** the owner's
   6-6-6 approved in the admin console (gift a T-shirt) reached the Hall of
   fame in the app and on the website; the announcement push arrived on the
   owner's Android phone the same second FCM accepted it (phone's records:
   shown 18:00:12, seen 18:00:21 IST); the claim came in with WhatsApp,
   the confirmed number and a full address; marking the gift sent deleted
   the claim and set `giftSent` (history: found → approved → claimed →
   giftSent). Still open: the two test matches (hoo6qm4r…, hoo6w4kb…) are
   published and would re-list their hat-tricks if saved again;
   `AWARDS_FROM` is still 2026-12-01, the owner decides whether it stays.
1. **Before the Play Store:**
   - a private contact for privacy requests (a role address such as
     privacy@, the owner's call) in `site/privacy.html` "Contact"; Play also
     wants a web address for deletion requests: the policy's deletion
     section plus that contact can serve, or add a small page;
   - the Data safety form (answers in README "Data safety");
   - the $25 account and a closed test with about 12 testers for 14 days.
2. **Reports review, built 2026-12-01:** the admin console's Reports
   section (Dismiss or Take down, Function `reviewReport`). Checked in
   tests, the emulators (14 end-to-end checks) and a local preview.
   Deployed 2026-12-01 (rules, Functions, the admin console).
2d. **Hand a match to another scorer, built 2026-12-01:** Hand over to
   another scorer (scoring menu) shows an 8-character code good for 15
   minutes (`handovers/{code}`, readable only by whoever knows it); + ›
   Take over a match enters it and makes that scorer the match's owner
   (rules `takesOver`: a live code, nothing but who scores changes). The
   first phone marks its copy handed over (`MatchRecord.handedOverTo`),
   stops publishing, opens it to watch, and keeps it in step for two days
   (`handoverMirrorProvider`) so cup tables stay right. Checked in tests
   (12) and the rules emulator (18 cases). Rules deployed, in beta.10;
   not yet tried with two phones.
2c. **Pavilion Organisers, built 2026-12-01:** a sixth Pavilion tile. Nobody
   lists themselves: organisers come from the latest 200 published cups
   (`organisersOf`), a deleted account's cups left out, each with their
   towns, cups run, teams and latest cup; an organiser's page reads all
   their cups (`CloudCups.tournamentsBy`, one equality filter, no index).
   No rules change. In beta.10; not tried on a phone.
2b. **Cup details, built 2026-12-01** ("Teams and cups" step 2): checked in
   tests, the rules emulator (8 cases) and real-font renders. Rules
   deployed (they check a cup's town, logo and ball), in beta.10; not
   tried on a phone.
3. **Two-phone tries still owed:** team search and linked copies across two
   accounts, team and tournament alerts, cups and schedules on the real
   Firestore, number sign-in, add by number, invites and joins.
3b. **Move photos to BitsNPixs's Cloudflare account:** the `bnp-photos`
    Worker and R2 bucket are on the owner's personal account, and the app has
    `bnp-photos.quikfly-api.workers.dev` built in. Copy the bucket, deploy
    there, change the app's default address, keep the old one working until
    phones update. Before the Play Store.
4. **Features, the owner picks the order:** reviews and ratings later;
   YouTube / Facebook links on places once someone reviews links. Done
   since this list was written: Pavilion Organisers, cup details, handing a
   match to another scorer, and website stage 5 (the Everyone list,
   careers, team stats and the ground, scorer and umpire lists from the
   stored copies; beta.14).
4b. **A new look for the whole app: designed, on hold (2026-12-03).** The
   owner asked for a sportier, cricket-themed redesign and chose "G1 Night
   gold" from several rounds of mockups: the score on a glowing stadium
   scoreboard in a drawn night stadium, big word tabs (LIVE / UPCOMING /
   RESULTS), one match as a poster, tilted white batter cards, slanted
   scoring keys with the runs in one row, deep navy with a single gold
   accent and red only for wickets, OUT and Live. Rejected on the way: a
   recolour of today's layout, and team-coloured versions ("many colours
   look unprofessional"). Eight screens are drawn (Matches, scoring,
   result, scorecard, player, team, tournament, new match). **On hold by
   the owner's call:** it touches all 31 screens, about 50 widgets and the
   47 files with fixed colours, so it waits until it is needed. Open when
   it resumes: a light version for sunlight, whether 4 and 6 keep amber
   and purple (G1 makes them a gold fill and a gold outline), and new
   bundled fonts (Anton, Archivo).
5. **iOS:** the paid Apple account (APNs push, TestFlight). The app icon
   and the Swift sides of the contact picker and join link are done
   (2026-12-01); try both on the iPhone.
6. **Check on a phone what is only tested in renders:** AGENTS.md "Current
   status" lists it.

## Hat-trick rewards (planned 2026-12-01)
BNP gives a special gift to a player who hits three sixes in a row or takes
three wickets in a row, and the app announces it. Owner's decisions:
- **BNP gives the gifts**, not each organiser; the gift may differ each time.
- **Rules** (checked against the MCC Laws, 2017 Code 3rd ed. 2022, which do
  not define a hat-trick; see `packages/cricket_engine/lib/src/hat_tricks.dart`):
  wickets are the bowler's wickets on that bowler's consecutive deliveries,
  across overs; wides and no-balls without the bowler's wicket are skipped,
  a stumping or hit wicket off a wide counts, a run out breaks it. Sixes are
  sixes over the boundary on the batter's own consecutive balls faced,
  across overs; the partner's balls do not break it, a wide is skipped
  (Law 22.4: it cannot be hit), a six off a no-ball counts (Law 21.16) and
  a no-ball not hit for six breaks it. Super Overs are left out.
- Pills read **"6-6-6"** for a batter and **"HAT-TRICK"** for a bowler; the
  wickets alert says "Three in three".
- **Review on an admin web page** before a gift is confirmed.
- **Push to every user** once approved.

Steps:
1. **Spot and celebrate (done 2026-12-01):** engine `hatTricksOf`, moments
   `hatTrickSixes` / `hatTrickWickets`, the HAT-TRICK! burst, gold rings,
   scorecard pills (app and website), profile chips, tiles and list,
   follower alerts, `hatTricks` in `matchView`.
2. **Server finds candidates (done 2026-12-01, not deployed):** the
   projector writes a pending `awards/{matchId-kind-player-iN-oNbN}` for
   each hat-trick, with trust checks (finished, overs, players per side,
   umpires, the player's confirmed number). Owner's call: only matches
   created on or after a start date the owner sets on the server
   (`AWARDS_FROM`) count; off until then (README "API server"). Before
   setting it, the privacy policy should say published matches are checked
   for hat-trick gifts (with step 4's wording).
3. **Admin site** (later also for reports). Owner's calls (2026-12-01): a
   dedicated private site, not a page on the public website, on BitsNPixs's
   Cloudflare account; reject with a reason from a list plus a note;
   Approve only once the match is finished, enforced by the server.
   Design: Cloudflare Access (one-time code, policy **BNP admins**) in front
   of a Worker that verifies Access's signed token and an admin list
   (README "Admin site"); data stays in Firebase: admins carry a Firebase
   custom claim `admin`, Firestore lets only them read `awards`, and
   Approve / Reject / Gift sent go through a callable Function
   (`reviewAward`) that checks the move and keeps a history. **Proof done
   2026-12-01:** door, token check and Firebase Google sign-in on the
   admin address all work on the owner's Mac and phone. **Console built
   2026-12-01** to the approved mockup and deployed; `reviewAward`, the
   rules and the API server's ball row and history wait for the owner's
   deploys (README "Admin site"). Checked against the Firebase emulators
   (17 checks) and in a local preview with stand-ins. **Deployed and tried
   by the owner on 2026-12-01:** rules, `reviewAward`, the server and the
   admin claim live; with `AWARDS_FROM=2026-12-01` a test match's
   hat-tricks of sixes and wickets reached the console, two were approved
   with gifts marked sent and one rejected.
4. **Announce and claim (built 2026-12-01, not deployed):** owner's calls:
   the gift in the push; news on for phones that already allow
   notifications, offered once to the rest; a full delivery address; the
   Hall of fame on the website too (through the API, `/v1/hall-of-fame`).
   Planned as: approving sends a push to every phone through an
   FCM topic (signed in or not; a Settings switch turns it off), a Hall of
   fame strip on Matches and the website, and a Claim your gift button on
   the winner's profile (only the player who confirmed their number) that
   sends contact details privately to admins. A terms page, privacy policy
   and Data safety updates. iOS push still waits for the APNs key.

## Pavilion (planned 2026-11-30)

A directory of cricket people and places, asked for by the owner after
CricHeroes' "Community" screens. **The name is Pavilion** (owner's choice;
"Community" is the competitor's word), shown with the plain line "Grounds,
scorers, umpires near you". It lives in **Settings**, as a grid under the
card at the top: the bottom bar stays as it is for quick access.

Decided with the owner:
- **Order:** 1 Grounds (register: name, town, address, pitch types,
  facilities, photos, optional fees; its page shows matches played there,
  and New match's ground field suggests registered grounds), 2 Scorers
  (opt-in listing; "Matches scored" from published matches, so it cannot be
  faked), 3 Umpires (needs an optional Umpires field on New match first),
  4 Academies and Box cricket & nets (plain listings). Later: Organisers from
  published cups. Skipped: commentators and streamers (nothing in the app
  backs them).
- **Numbers from real matches**, never made-up points.
- **Contact:** a WhatsApp / Call button shown only with the lister's
  consent; never a number written out in lists. No in-app chat.
- **Report and remove:** every listing has Report, and its owner can delete
  it (needed for Google Play before release).
- **Privacy policy and Data safety** updated with each listing type.
- **Reviews and ratings:** later, by the owner's call.
- Search by town reuses the team search words (`searchTokensOf`).
- Each step starts with a real-font mockup the owner approves, in words any
  phone user follows.

Progress:
1. **Grounds (built 2026-11-30).** Owner's calls: only who added a ground
   changes it; the same name in the same town is refused (the id is made
   from both, `groundIdOf`), and the app opens the one there. The WhatsApp
   number is shown to whoever taps the button (the mockup's "never shown"
   was wrong: a WhatsApp chat shows the number), so the form says so.
   Photos go to the photos Worker under the owner's account. Not yet tried
   on a phone or against the real Firestore; the Worker deploy and the rules
   paste come first.
2. **Scorers (built 2026-11-30).** Approved from a mockup: list (search,
   All / Free / Paid, matches scored), a scorer's page and "List me". One
   listing per account (`scorers/{uid}`); matches scored are counted from
   published matches by `ownerUid`, never stored, so offline matches from
   before signing in do not count. The page's third number is Overs scored
   instead of the mockup's Tournaments (a match does not record its cup).
   Anyone signed in may list themselves, even with 0 matches. Rules paste
   and a Functions deploy (deletion removes the listing) come first.
   Deployed and the rules checked on 2026-11-30.
3. **Umpires (built 2026-11-30).** Approved from a mockup: New match's
   Umpires field (up to two; a listed umpire or a typed name), who umpired
   on the Result tab and the website, and an Umpires directory sharing the
   Scorers code. Owner's call on trust: every published match naming a
   listed umpire counts, and the umpire can hide a match they did not
   umpire. Rules paste, a Functions deploy and an API redeploy come first.
   Deployed and tried on the owner's phone on 2026-11-30.
4. **Academies and Box cricket & nets (built 2026-11-30).** Approved from
   a mockup; academy facilities from the owner's CricHeroes reference.
   Plain listings like grounds (no numbers to count): photos, what they
   offer, fee a month or an hour, days and times, WhatsApp, Share, Report;
   the same id rule against duplicates. Left out for now: YouTube and
   Facebook links (nobody reviews links yet). Rules paste and a Functions
   deploy come first. The Pavilion's planned steps are all built; next
   could be Organisers from published cups, then reviews and ratings.

## Teams and cups (planned 2026-11-30)

Asked by the owner after comparing with CricHeroes: a team added by one
scorer should be found by everyone, opened (squad, players, stats) and
played. Decided with the owner:

- **Who is findable:** every team a signed-in scorer saves, with a
  per-team "Show in search" switch (on by default). Signed out, nothing is
  published.
- **Using someone's team:** a linked copy with the same team and player
  ids, so careers stay one. Only the owner changes the original; the copy
  refreshes with one tap, keeping players added on the phone.
- **Town:** an optional town or city on teams, and later on cups, so
  same-named teams can be told apart.

Steps:
1. **Find any team (done 2026-11-30).** `search` words (every start of
   every word of the name and town) on `teams/{id}`, empty when hidden, so
   one array query finds a team without a composite index; `teamIds` on
   published matches for a team's results (old matches resent once per
   phone). Team page, search on the Teams tab and in the New match picker,
   linked copies, Show in search. Not yet tried on a phone or against the
   real Firestore.
2. **Cup details (built 2026-12-01):** logo, town and ball type (tennis /
   leather / other) on New tournament and in Cup details (the Prizes tab's
   edit page, renamed), shown on both cup cards and in the cup page's title
   with the dates worked out from the fixtures (`Tournament.dateRange`).
   The logo goes through the photos Worker's team-logo route keyed by the
   cup's id (no Worker change, as places reuse the ground-photo route). Optional chips for category and pitch, if wanted.
   Skipped: match types the engine cannot score (box, pair, Test, The
   Hundred), organiser phone (privacy), officials (marketplace).
3. **Later:** cups asking for teams, and "near you" lists by town.

## Website and API (planned 2026-11-27)
The owner wants match details on the website as they look in the app, and
maybe an admin page later, as a lasting design rather than a patch.

**The problem:** a published match is its setup and its balls; the score
exists only after `cricket_engine` replays them, and the rules must not be
written a second time in another language.

**The design (stored read copies):**
1. The scorer's app keeps writing `matches/{id}` as now. It stays the source
   of truth, and offline scoring is untouched.
2. A Dart service on Cloud Run (`cloud/api`, asia-south1) is called by a
   Firestore trigger on every match write. It imports `cricket_engine`,
   replays the match and stores a small card for lists and the full
   scorecard view. Only the server writes these. Triggers can arrive twice
   or out of order, so it re-reads the match and never replaces a copy made
   from more balls.
3. The same service serves them as a versioned, cached API
   (`/v1/matches`, `/v1/matches/{id}`, later tournaments and players).
4. The website reads the API; the admin page later uses it with sign-in.
5. Later the app's Everyone list and player careers read the stored copies
   and stop downloading every ball.

Why not Dart in Firebase Functions: experimental, and its Firestore
triggers cannot be deployed (checked 2026-11-27). Why not a copy of the
engine in JavaScript on the site: no API for the admin page or anyone else.
Fallback if the trigger cannot reach Dart directly: the TypeScript
Functions take the trigger and call the service over HTTP.

**Stages:** 0. the trial below; 1. the match view JSON as pure Dart with
tests (the wording helpers the app keeps in `ui/format.dart` move where
both can use them); 2. the service, trigger, rules for the new collections
and a rebuild of existing matches; 3. the API; 4. the website's match page
and list, and "share a match link" in the app; 5. the app reads the stored
copies; 6. the admin page. The privacy policy and the site's feature list
change with stage 4.

**Stage 4 (2026-11-27): done and live.** Pushed on the owner's word the
same day; `https://bitsnpixs.github.io/bnp-scorer/matches.html` and
`match.html?id=…` were then loaded from GitHub Pages in headless Chrome and
showed the real matches from the live API, and "Match not found" for a
wrong id. The owner saw the pages and
said go. `site/matches.html` (Live now, Results, Stopped) and
`site/match.html?id=…` (the score card with who is in the middle and this
over, a tab per innings with batting, extras, total, yet to bat, bowling
and fall of wickets, and an Overs tab) read the public API through
`site/matches.js`, styled by `site/matches.css` in the app's night look. A
live match is asked about every 10 seconds, a stopped one every minute, a
finished one never again, and nothing while the tab is hidden. Names from
the API are only ever set as text; logos only from the photos Worker. 17
Node tests (`node --test site_tests`). Rendered at 360 dp and on a wide
screen from sample matches played by the engine
(`packages/match_view/tool/sample_views.dart`), and loaded against the
live API from another origin (the real matches, "not found" and "no match
chosen"). The home page links to Matches (top bar, a hero button, the
feature list, a new question, the footer) and the privacy policy covers
the website showing published matches. In the app, the share sheet of a
published match (scoring it or watching it) has "Share a link to the
match", and the picture's caption ends with the link (`matchPageLink`,
`matchLinkText`). **Not checked:** the pages in a real phone browser, and
the link shared from a phone. Known limits: a link preview in WhatsApp shows the
site's general card, not the match (static pages cannot change it); the
pages need JavaScript; the link opens the website, not the app (no match
deep link yet). Next: stage 5, the app's Everyone list and player careers
read the stored copies.

**Stage 5, first half (2026-12-02): the Everyone list reads `matchCards`.**
`CloudMatches.recentCards` and `MatchCardData.ofCard`; a match is
downloaded only when opened. No server change.

**Stage 5, second half (2026-12-02): careers read `matchLines`.** Agreed
with the owner the same day: one record per finished match holding every
player's line (fields in docs/ARCHITECTURE.md "Stored copies"), the
100-match limit replaced by pages ("display limited data when there is too
much; load the rest when needed": the latest 100, then Load older
matches), and team stats left for a separate piece. Built: the engine's
`MatchLines` / `matchLinesOf` / `careerOf` with `computeStats` on the same
lines, `matchLines` / `parseMatchLines` in `packages/match_view`, the
projector writing and removing the record, rules and an index, and the
profile on top. **Live since 2026-12-02**, in this order (it matters:
a build before the rebuild would show only the phone's own matches):
`sh cloud/api/deploy.sh`, `sh cloud/api/rebuild.sh` (14 matches
re-stored, the 4 finished ones got lines), the rules and the index, then
beta.13. The rest followed on 2026-12-03: a
team's stats from its lines (`statsOfLines`; lines gained each innings'
score and `teamIds`), and the lists of a team's, ground's, scorer's and
umpire's matches from the cards (`cardsWhere`; cards gained `teamIds`,
`groundId`, `umpireIds`); server side deployed and rebuilt the same day.

**Stage 4b (2026-11-27): the match page updates as the app does.** The
owner asked why a web page could not be as live as the app (it asked the
API every 10 seconds, so a ball could take up to about 17 seconds). The
match page now also listens to `matchViews/{id}` in Firestore, as the app
listens to a match: `watchMatch` in `site/matches.js`, with Google's
Firebase web library 13.4.0 served from `site/vendor/firebase` (about
210 KB compressed, loaded only for a match that can still change). The API
still gives the first paint, the list and the fallback; while the
connection is open the page asks the API once a minute as a check, closes
the connection when the tab is hidden or the match finishes, and never
lets an older save replace a newer one. Tried in headless Chrome against
the real Firestore: the stored match arrived in 0.4 s, and a re-stored
copy was pushed to the open page. The six-hour "stopped" rule has a copy
in the page (a test holds it to the Dart rule). The library keeps a
`firebase-heartbeat-database` record in the browser (a date and its
version), which the privacy policy says. Cost: one Firestore read per
ball per viewer on the match page, no longer shared through the API's
cache. Next.js for the site and read API was discussed and put off until
the admin page or link previews call for it; the Dart service that scores
would stay either way. Pushed and live the same day; the owner then
scored a new match ("Testing", 37/1 after an over) with the pages open and
said they look fine, and the API showed that match as `live`, the first
real one seen in that state.

**Stage 3 (2026-11-27): deployed.** The public API is live at
`https://bnp-api-482745302753.asia-south1.run.app` (README "API server",
docs/ARCHITECTURE.md "Public API"): `GET /v1/matches` and
`GET /v1/matches/{id}` from the stored copies, the service `bnp-api` from
the same image with the read-only account `bnp-api-reader`
(`roles/datastore.viewer`). The owner ran `sh cloud/api/deploy.sh` (the
assistant's permission check refuses to deploy a public service). Checked
against the live service: the list, its `state` filters (so the index
works), paging, one match's view matching its stored copy, no `ownerUid`
sent, `Cache-Control` and CORS headers, 404/400 for bad requests, 405 for
every write, and 403 from the private writer without a token. About 0.15
to 0.27 s a call from the Mac. A match its scorer never finishes no longer
stays live for ever: the API calls it `stopped` after six hours without a
save (owner's ask, the same day), and the app follows the same rule from
`packages/match_view` (`matchNow`): STOPPED on match cards and the watch
screen, and out of the Live tile. The app judges by the match's
`updatedAt` (the scorer's phone clock), the API by Firestore's save time.
The first tab of a stopped match is still titled "Live". All four
published matches are test matches left unfinished, so `state=live` and
`state=finished` have only been seen empty on the live service. Known
limit: the API's address is Cloud Run's own until a BNP domain is put in
front. Next: stage 4, the website's match page and list, and "share a
match link" in the app.

**Stage 2 (2026-11-27): deployed.** `cloud/api` is the real service
(README "API server", docs/ARCHITECTURE.md "Stored copies"): it stores
`matchCards/{id}` and `matchViews/{id}` for every save, keeps the newest
save when events arrive out of order or twice, removes the copies of a
deleted match and keeps the last good ones of a match it cannot read. 23
tests with an in-memory store. Live as the private Cloud Run service
`bnp-api-projector` with the trigger `bnp-api-projector-matches`. The
rebuild stored all 5 published matches, twice (a first write and a
replacement), and Firestore refuses a stale copy with FAILED_PRECONDITION
and an existing one with ALREADY_EXISTS, both of which the store treats as
"do it again". The trial is removed (service, trigger and `trialViews`).
The owner pasted `firestore.rules` (a public read of a card answers 200)
and tried it from the phone the same day: 16 more saves were each stored
(30 to 130 ms; the last about 90 ms after Firestore saved the ball), undos
took the copy back from 29 events to 23, and deleting the match removed its
card and view.
Decided for stage 3: the public API will be a second service from the same
image with a read-only account, so the internet never reaches the one
that writes.

**Stage 1 (2026-11-27): done.** `packages/match_view` holds the wording
moved out of the app's `ui/format.dart` (which re-exports it, so screens
are unchanged) and `matchCard` / `matchView`, version 1 (docs/ARCHITECTURE.md
"Match views"). Not in the view yet: the result tab's top batter and best
bowler (private to the app's widget), and chart series beyond what
`overByOver` gives. Next is stage 2; `cloud/api`'s Dockerfile must copy
`packages/match_view` too.

**Stage 0, the trial (2026-11-27): passed.** `cloud/api` is a throwaway
service that stores only a score line in `trialViews/{id}`. Deployed as the
private Cloud Run service `bnp-api-trial` (asia-south1, at most 2
instances, running as the service account `bnp-api`, which holds only
Firestore access), with the Eventarc trigger `bnp-api-trial-matches` on
`matches/{matchId}`. The owner scored 13 balls of a published match on
their phone: all 14 saves reached the service in order, each was replayed
(8 to 37 ms; 89 ms on a cold start) and stored, and the stored score
matched the phone (25/2 after 1.2 overs). From the phone saving a ball to
the stored copy took 1.0 to 2.4 seconds, the slowest being the cold start.
The trigger's CloudEvent names the document in its `ce-document` header,
so the protobuf body is never parsed. Cost is not measured yet (too little
use to show on a bill). Build the image with `cloud/api/cloudbuild.yaml`
from a copy holding only `packages/cricket_engine` and `cloud/api`.
It was removed the same day, when stage 2's service replaced it.

## One read side, and a website of its own (planned 2026-12-03)
The owner wants a dedicated website showing everything the app shows
(view only; scoring and editing stay in the app, the site needs no
sign-in), a fresh design, and no patchwork: the app and the site must
never disagree. The address is decided later; build so it changes in one
place.

**The problem today:** matches are done properly (the server works a
match out once and stores it; app and website read that). Tournaments,
teams, the Pavilion and leaderboards are worked out on the phone from raw
documents, so a website would need a second way to work out the same
table.

**The design (the match design, for everything):**
1. **One place data is written.** The app saves what people enter to
   Firestore as now. Offline scoring and the rules are untouched.
2. **One place anything is worked out.** The server (`cloud/api`, the
   same engine) turns it into a finished view of every viewable thing:
   match (done), player, team, tournament, ground, scorer, umpire,
   academy, box, organiser, leaderboard, search.
3. **One definition of each view**, in `packages/match_view`, versioned,
   with the words and numbers final. Fields are added, never renamed.
4. **Two doors onto the same stored views.** The app reads them from
   Firestore (offline reading, a ball as it happens). The website and
   anyone else read them through the public API (cached, listed by
   Google, a preview in WhatsApp).
5. **Screens and pages only display.** No cricket sums for published
   data in the app's screens or the site's pages. For each view a test
   proves the phone's own numbers and the stored view are the same, as
   the match cards already do. A match not yet published is still worked
   out on the phone by the same engine code.

**Decided against, and why:** everything in the app through the API. It
loses offline reading, the push of each ball to a watching phone and the
tested Firestore rules, costs a server request per screen, and (for
writes) risks offline scoring, for nothing a user sees. Flutter for the
web: one codebase, but a heavy first load, no link previews, nothing for
Google.

**Trials (2026-12-03), both passed; trial code not kept.**
- *A tournament's view kept by the server,* in the Firestore emulator: a
  four-team league with a final, every ball saved, the triggers
  delivered doubled, shuffled and eight at once. 15 of 15 checks: after
  each league match, two matches scored at once, the final, three balls
  undone in a finished match, a match deleted, the final deleted and the
  cup deleted, the stored view (tables, fixtures, result wording,
  champion) equalled what the phone works out. How: read the cup, then
  its matches as they were at the same moment (Firestore's `readTime` on
  `batchGet`), stamp the view with that moment (`sourceReadTime`), and
  replace only a view from an earlier moment, with the write refused if
  the view changed meanwhile (tried again; after four tries left for the
  trigger to be sent again). A slow run that read old data and wrote
  after a newer one was refused. 9 ms for a small cup; a cup of 90
  twenty-over matches 200 ms and a 14 KB view (limit 1024 KB).
  **For the real build:** rebuild a cup only when one of its matches
  starts, ends or changes result (the server knows from the card), not
  on every ball (the big cup re-read 3 MB each time); find the cup of a
  match by `matchIds` on the tournament; check `readTime` once against
  the live service; a deleted cup's view can be put back by a slow run
  (keep a tombstone or check after writing).
- *A match page built on the server:* a Cloudflare Worker
  (`bnp-web-trial` on BitsNPixs's account, marked no-index) reading the
  public API gave the page with the real score in the link preview
  ("Melpuram Club 19/4 (1) v Anducode Kings 6/0 (1)", "Melpuram Club won
  by 13 runs"), the same to WhatsApp's and Facebook's readers, in 0.5 to
  0.9 s (the API 0.1 s), and a real 404 for a wrong id. **Not seen:**
  the preview inside WhatsApp. The preview picture is the app icon; a
  scorecard picture per match is later work. **The trial Worker is
  still live; delete it on the owner's word.**
- The first trial found that published tournaments never reached
  Firestore (fixed the same day, CHANGELOG).

**Order, each finished end to end before the next** (view, stored copy,
API route, the app's screen reading it, the web page):
1. Tournaments (the biggest gap; the trial's design). In four slices:
   the view's definition (**done 2026-12-03:** `tournamentCard`,
   `tournamentView` in `packages/match_view`; every demo cup's view,
   through JSON, gives back the phone's numbers), the server storing it
   with the API routes (**built and deployed 2026-12-03,** not yet seen
   with a real cup, as none is published:
   `cloud/api/lib/cups.dart`, `tournamentCards`, `tournamentViews`,
   `/v1/tournaments`; a view changes only when a match starts, ends or
   changes result, so a fixture being played is marked `live` and its
   score read from the match's own card), the app's watched cup reading
   it (**built 2026-12-03,** not in a build: `CupPage`,
   `CloudCups.watchPage`; the organiser's own cup is drawn from the same
   view made on the phone. Still reading the source documents: the lists
   of cups on Everyone and Organisers, which can move to
   `tournamentCards` with the leaderboards), the web page (**built
   2026-12-04:** `site/tournaments.html`, `site/tournament.html`,
   `site/tournaments.js`; seen with sample cups only).
2. Players (profile and career; lines are stored already).
3. Teams.
4. The Pavilion (grounds, scorers, umpires, academies, boxes,
   organisers).
5. Leaderboards (running totals or a rebuild on a timer, never every
   match on every save) and search (Firestore matches the start of words
   only; a search service only if that proves too little).

Alongside: the website's design. The owner turned down a light design
(direction A) on 2026-12-04 and chose the current site's night ground
(direction B: mockups of home, a live match and a player); then the site
on Cloudflare (BitsNPixs's account), page by page as each view lands.
Each view carries over what is private exactly (hidden matches, payments
never published, Show in search), with a test for each.

## Phases
**Phase 0: make v0.1 real (next)**
Done: Android folder, compile, analyzer and tests green, install on a phone, git.

Still to do:
1. On a real Android phone, score a full short match: wides, a no-ball and free
   hit, a run out, a mid-over bowler change, retired hurt, the innings break, the
   chase, the result and undo throughout. On 2026-11-10 the owner scored a match
   to its result; which of these cases it covered is not known.
2. Try sharing a scorecard on a real phone (open issue 1). Backup and restore
   were confirmed on 2026-11-17.
3. Fix the open issues below that bite during those tests.
4. ~~App icon and splash~~ Done on 2026-11-10 (the BNP letters over a red
   seam), replaced on 2026-11-18 by the owner's ball logo: a cricket ball in
   the BitsNPixs green with "bp" across it, as an adaptive icon with a
   themed-icon layer, a night splash, the Matches header and the website's
   icons. The whole app moved to the brand green the same day (beta.4). The
   header was seen on the owner's phone; the home-screen icon and the splash
   are still to be checked there. The bottom bar's Matches tab keeps its bat
   and ball icon (owner, 2026-11-18).
5. ~~A release build~~ Done on 2026-11-10: it builds, installs over the debug
   build keeping data, and runs, with no internet permission. It is still
   signed with the debug key; the Play Store needs a real upload key. iOS
   was started on a Mac on 2026-11-26 (see "iOS" below).

**Beta readiness (before testers outside the owner's circle)**
Done on 2026-11-17: release signing setup, byes and leg byes on run outs and
no-balls, Report a problem, version and privacy note in Settings, a bowler picker
that never leaves the scorer stuck, run-out ends, the repo pushed to GitHub, the
upload key, and the privacy policy at https://bitsnpixs.github.io/bnp-scorer/privacy.html.
The real names in `demo_data.dart` are fine to show (owner).

Still to do, all free unless noted:
1. Testers on an early debug-signed build back up, uninstall and install the
   beta once. The owner's phone made this move on 2026-11-17, and the restore
   brought everything back.
2. Score full matches on the phone covering the cases in Phase 0 step 1, plus a
   run out with the batters crossed and a side short of bowlers.
3. Share betas from the website's Download for Android button (the latest
   GitHub Release, since beta.3; beta.6 is the latest) or over WhatsApp (README "Beta builds"). Later, the Play Store needs a one-time $25 developer
   account; a new personal account must run a closed test with about 12 testers
   for 14 days before going public.
4. For the store: `flutter build appbundle --release --obfuscate
   --split-debug-info=build/symbols` (keep the symbols), screenshots, a 1024x500
   feature graphic, content rating, target audience not children, and Data
   safety as in README "Cloud" (the cloud build collects data). Bump the version first (AGENTS "Version").

**Cloud: shared matches (decided with the owner on 2026-11-17)**
Goal: everyone who installs the app sees the same, up-to-date matches.

Decisions:
- **Public:** every match a signed-in scorer saves to the cloud is visible to all
  app users. Player names become public, and the app says so before a scorer
  publishes.
- **Only its scorer changes a match.** Everyone else watches it update live. A
  handover to another scorer can come later.
- **Google sign-in** for scorers only. Watching needs no account. Scoring
  signed out still works, on the phone only, as today.
- **Firebase, free Spark plan:** Firestore and Firebase Auth. About 50,000 reads,
  20,000 writes and 1 GiB stored per day for free; it never bills, and past a
  limit syncing pauses until the next day while scoring carries on offline.
  Analytics stays off.

Design:
- `matches/{matchId}` holds one match whole, as `MatchRecord` already does: the
  setup, the event list, `ownerUid`, the scorer's display name, `createdAt`,
  `updatedAt`, and a few summary fields for lists (teams, score, status). One ball
  is one document write; a watcher pays one read per update. A long match stays
  far below the 1 MiB document limit (about 150 bytes per event).
- Local storage stays the scorer's source of truth. A cloud repository wraps the
  local one: save locally first, then write to Firestore, whose offline queue
  sends it when the phone is back online.
- Security rules: anyone may read; only a signed-in user may create a match with
  their own `ownerUid`; only that owner may change or delete it, and never its
  owner field. Rules cannot run the engine, so viewers replay defensively and
  show "can't display this match" on a broken log. A bad owner can only spoil
  their own match.
- Old local matches stay private unless the scorer chooses to publish them.
- New screens: a public "Live and recent" list and a read-only match view (no
  pad, no scoring menu) that streams updates.
- Teams and tournaments move to the cloud after matches, with the same rules.
- The app gains the internet permission. The privacy policy and Play Data
  safety must be updated **before** that build ships: account name and email,
  and public match content including player names.

Order of work:
1. Owner: create the Firebase project, Firestore (Mumbai, `asia-south1`), Google
   sign-in, and the Android app with the debug and upload key fingerprints, then
   put `google-services.json` in `app/android/app/` (gitignored). Done 2026-11-17.
2. Sign-in and the cloud match repository, with security rules in the repo and
   tests against a fake cloud. Done and tried on the owner's phone on
   2026-11-17, with `firestore.rules` published in the console.
3. The public list and the read-only live view. Done on 2026-11-17 and seen
   updating live on a second phone.
4. Privacy policy, in-app notice before publishing, beta.2 to testers. Done in
   code on 2026-11-17 (brought forward, owner's call, so testers get live
   watching sooner; cups ship as beta.3). Still owed before the Play upload:
   - the Play Data safety form (answers in README "Cloud");
   - an in-app "Delete my account" (done 2026-11-30: published matches are
     kept, anonymised, owner's call) plus a web page for the same request:
     Play requires both for apps with sign-in;
   - a private contact for privacy requests (a role address such as
     privacy@, not a personal email) in the policy instead of public GitHub
     issues.
5. Teams and tournaments in the cloud; handing a match to another scorer.

**Cups, prizes and upcoming matches (decided with the owner on 2026-11-17)**
Goal: run a local cash-prize cup or league in the app, and list what is coming
up, for organisers and for everyone following.

Decisions:
- **Formats: both.** A new straight-knockout cup: any number of teams in a
  bracket, losers out each round (round of 32 or 16, quarter-finals, semis,
  final), with byes for numbers that are not a power of two. And quarter-finals
  as a third knockout option after a league or groups (top 8; top 4 of each of
  two groups).
- **Prizes and entry fees.** Prizes (winner, runner-up, player of the series,
  and so on) shown on the tournament page and the champion's share card. An
  entry fee per team and how much each team has paid, for the organiser's own
  tracking. The app never handles money. Amounts default to rupees.
- **After comparing with CricHeroes and real cash-prize listings (owner agreed,
  2026-11-17):** a prize is a title plus free text ("Rs 3000 & trophy"), not
  just a number; the organiser records the amount paid, so deposits show
  ("Rs 10,000 of Rs 37,000"); a rules and notes box on the cup (ball, fees not
  refundable, invitation only); and a ground per fixture. Left out for now:
  player availability polls, sponsors, registration forms, spreadsheet
  upload.
- **Upcoming: cup fixtures and friendlies.** Fixtures get a start time and show
  as upcoming. Friendlies get "Schedule for later" on New match. A scheduled
  match is a fixture, not a match: the toss is set when it starts, through New
  match prefilled, as tournament fixtures already work.
- **Public.** A signed-in organiser's cups and scheduled matches appear under
  Everyone; only the organiser changes them. Who has paid the entry fee stays on
  the organiser's phone and is never published.

Order of work (each step tested and committed):
1. Engine: straight knockout with byes and round names, quarter-finals after
   groups, prizes and entry fees on `Tournament` (optional JSON fields), tests.
   Done 2026-11-17: one bracket model now drives every knockout game, old and
   new; a cup's draw pairs teams in list order with byes to the first teams.
2. App: format choice and draw order on New tournament, a bracket tab, prizes
   and entry fees (organiser-only paid status), prizes on the champion card.
   Done 2026-11-17: format choice, Quarters, the cup draw with Shuffle, the
   Bracket tab (2a); the Prizes tab with entry fees and payments, rules, and the
   prize on the champion banner (2b). A ground per fixture moved to step 3,
   with the fixture's time, on one fixture sheet.
3. Upcoming: fixture start times shown and editable, an Upcoming strip on My
   matches, "Schedule for later" for friendlies, and a WhatsApp invite. Done
   2026-11-17, with a ground per fixture on the same sheet.
4. Cloud: publish cups (without paid status) and scheduled friendlies; Everyone
   gains Upcoming and Cups. Done in code 2026-11-17, tested with a fake cloud.
   The owner must paste the new `firestore.rules` (tournaments and schedules)
   into the console before it works for real; until then those writes are
   refused and nothing else breaks.
5. Then update the privacy policy for cups and schedules (organiser name,
   prizes; never amounts paid) and ship beta.3. Done 2026-11-17: policy and
   notice live, rules pasted, beta.3 on the owner's phone and published as
   GitHub Release `v0.9.0-beta.3`, served by the website's download button.
   Not yet tried on two phones against the real Firestore (see "Next").

**iOS (started 2026-11-26 on the owner's Mac)**
Done: `app/ios` generated (bundle ID `com.bitsnpixs.bnpscorer`, minimum iOS
15, Swift Package Manager), a debug build seen running in the iPhone 17e
Simulator to the Matches home, phone-only.

Still to do, in order:
1. ~~App icon from `paintLogo`~~ Done 2026-12-01: the generator writes
   every AppIcon size (RGB, no alpha), checked in `test/app_icon_test.dart`
   and seen in the built app. The launch screen is still Flutter's.
2. Score a match in the Simulator; check the share sheet (iPad needs a
   share origin, or the app may crash there; or limit the app to iPhone),
   the file picker and the photo picker.
3. ~~Run on an iPhone~~ Installed on an iPhone 16 Pro Max (iOS 27.2.1) on
   2026-11-26, a release signed by the owner's free Personal Team (lasts 7
   days; README "Setup"). Not yet tried there.
4. ~~Firebase~~ Done in code on 2026-11-26: the iOS app is registered, its
   `GoogleService-Info.plist` is gitignored, and a build step copies it and
   adds the sign-in URL schemes (README "Cloud"). Installed on the iPhone;
   Google sign-in, number sign-in (reCAPTCHA page, no APNs on the free
   account) and publishing not yet tried there. APNs needs the paid Apple
   developer account ($99 a year).
5. ~~Swift sides of the two channels~~ Done 2026-12-01: `BnpBridge` in
   `AppDelegate.swift` (the contact picker, `CNContactPickerViewController`,
   no permission; links), `SceneDelegate` passing `bnpscorer://` links on
   and the rest to Flutter, the scheme in `Info.plist`. Built and run in
   the Simulator, which offers to open a `bnpscorer://join` link in BNP
   Scorer; tapping through, and the picker, not yet tried on the iPhone.
6. TestFlight and the App Store: the paid account, privacy labels, and
   account deletion (as for Play).

**Notifications (decided with the owner on 2026-11-26)**
Goal: tell people what matters without opening the app, on Android and iOS.

Decisions:
- **All four kinds:** match reminders, following a live match (start,
  wickets, fifties and hundreds, five-fors, innings break, result), team
  activity (a join request to the captain, "you're in" to the player, "you
  were added" to a player added by number), and cup updates (your team's
  next fixture set or moved, a team through, the champion).
- **Pushes are sent by Firebase Functions** on Firestore changes (Blaze is
  already on for SMS), so a scorer's phone sends nothing extra and nobody can
  fake a notification. The Functions live in `cloud/functions`; the owner
  logs the Firebase CLI in once.
- **Android first, iOS push later:** iOS push needs the paid Apple Developer
  Program ($99 a year) for its APNs key. Until then iOS has reminders only.
- **Permission asked at the right moment:** when the user turns reminders
  on, follows a match, or shares a team invite, with the reason shown first;
  never at launch. Settings > Notifications has a switch per kind.

Order of work (each step tested and committed):
1. Match reminders, made on the phone. Done 2026-11-26: the offer above
   Upcoming, Remind me on each sheet, a bell on reminded cards, Settings with
   how long before (15 min to 1 day), a tap opening the match. Up to 40
   pending reminders (iOS keeps 64). Not yet seen firing on a phone.
2. Push setup: done in code 2026-11-26. `firebase_messaging` (Android
   only until iOS has an APNs key), `pushDevices/{installId}` with token,
   owner, platform and kinds (rules in `firestore.rules`), a switch per
   kind and "Send me a test notification" in Settings > Notifications,
   pushes shown while the app is open, the registration removed before
   sign-out and a new one made if the last account's was left behind.
   `cloud/functions` with `pushTest`, deployed 2026-11-26 after the owner
   logged in, upgraded to Blaze and published the rules. The test push
   reached the owner's Android phone the same day.
3. Follow a live match: done in code 2026-11-26 (owner agreed the plan).
   The engine's `momentOf` finds the moment one event made; the scorer's app
   words it and publishes it as `highlight` (seq, kind, title, body) with the
   ball; the Function `matchHighlight` sends each new seq once to phones
   following the match, never the scorer's. Bell on the watched match,
   follows kept two days, a tap opens the match. Boundaries are not sent
   (too many). Still to do: paste the rules, deploy, try with two phones.
   Known limit: undoing a wicket and scoring it again sends it twice.
4. Team activity: done in code 2026-11-30. `teamJoinRequest` (a request to
   the captain) and `teamPlayersAdded` ("You're in", to players who claimed
   their profile, only for a team already published). A tap opens the team:
   the captain's edit page when it is on the phone, else its page.
5. Cup updates: done in code 2026-11-30. `cupFixtures` (a fixture set or
   moved, to both teams' players and captains, India time) and cup results
   from `matchHighlight` (`matchIds` on published tournaments; the final
   says so). A tap opens the cup. Not covered: "a team is through" as its
   own message (the result says who won), and fixtures dated when a cup is
   first published. Deploy the Functions, then try with two phones.

6. You're playing: done in code 2026-12-02 (owner's calls: no approval
   step, the rest of the squad hears too, Tell the team comes up by
   itself). `matchStarted` tells the eleven and each published squad when a
   match is first published; the result follows through `matchHighlight`.
   Once per match and at most 20 a day per scorer (`matchNotices`, server
   only); not for a match made more than six hours before. Not me takes a
   match off the player's own profile (`hiddenMatchIds`), which the career,
   the Matches card and the Functions all respect. Matches shows the live
   match a player is picked in (found through `matchCards`). Tell the team
   shares the live page's link after Start match. Not covered: a player
   added after the start (the engine has no such event), scheduled
   friendlies ("you're picked for Saturday"), a player leaving a team (only
   the captain's phone can change a squad: needs a leave request the
   captain's app applies, like join requests), and reporting a scorer from
   a match (reports cover Pavilion listings only). Deploy the rules, the
   indexes and the Functions, then try with two phones.

7. Leave a team: done in code 2026-12-02 (owner's calls: no approval, the
   captain is told, the captain may add them again, on the team's page).
   The player writes `teams/{id}/leaves/{playerId}`; `teamLeft` takes them
   off the published squad and tells the captain; the record stays until
   the captain's phone drops them from its saved squad, and until then a
   stale save is corrected by `teamPlayersAdded`. Not covered: players
   without an account, teams never published, blocking a captain from
   adding someone again, and other scorers' copies of the team (they
   update on Refresh).

8. A match set for later: done in code 2026-12-02. `scheduleWritten` tells
   both squads of a scheduled friendly when it is set or moved; a tap opens
   its sheet. Not covered: a friendly called off (removal looks the same as
   starting it), and a cup's fixtures that already had dates when the cup
   was first published.
9. Report a match: done in code 2026-12-02 (see "Next, in order").

**Phase 3: push**
- See "Notifications" above. Share a match link that opens the live view.

**Phase 4: tournaments and stats**
- Tournaments, fixtures, points tables, NRR, career stats and leaderboards work
  on the device from local matches, with groups, semi-finals and home-and-away
  formats. Still to do: more than two groups, arranging groups by hand, quarter-
  finals, and precomputing shared stats in Functions. Never let clients write
  aggregates.
- Manhattan, worm and wagon wheel charts are done.

**Phase 5: growth**
- Done: sharing a scorecard as an image, the main growth loop for local cricket.
- Vernacular UI, discovery of nearby teams and grounds.
- Later: social feed, live-stream overlays, premium.

**Ideas raised but not started**
- A Squads tab on the scorecard, listing both playing XIs.
- Automatic highlights from wickets, boundaries and milestones.

## Open issues (not yet fixed)
In priority order:

1. **Scorecard sharing is untested on a phone.** Tests replace the share sheet,
   so sharing a scorecard image to WhatsApp has never been run. Backup and
   restore were confirmed on the owner's phone on 2026-11-17.
2. **Unexplained install stalls.** `adb install` hung twice with the phone locked,
   then once worked while locked. A leftover "Installing" screen from the phone's
   installer was seen. The cause is unknown.
3. **Tournament edge cases:**
   - changing a league result after knockouts are scheduled shows no notice until
     that game is finished again (the table, and so who goes through, is not
     known while it is being played again);
   - fixture cards keep the name a team had when the tournament was created (a
     tournament keeps its own copy of its teams, as a match does);
   - groups are split by list order and cannot be arranged by hand (a feature,
     not a fix).
   Fixed 2026-12-03: a corrected final left its old Super Over in the list as
   if still to play; it now reads "Not needed: the result changed" and cannot
   be started (`TournamentProgress.unneededDeciders`).
4. **Closing an innings early** still decides on runs. Use "Abandon match" for a
   game that should have no result. Rain rules such as DLS are not implemented.
5. **Large text / long names.** The "Players · N" label is fixed. Other rows
   have not been checked at 200% text size.
6. **Cloud cups, known limits:** a fixture's match scored while signed out is
   never published, so a watched cup shows that fixture as not started;
   Everyone lists only the newest 20 cups; a friendly neither started nor
   cancelled stays in Firestore (it drops off the lists by time); a watched cup
   reads one document per played match.
7. **Minor:** `LiveMatchNotifier.build` uses `ref.read` for the repository
    (`ref.watch` is more idiomatic); `useMaterial3: true` is redundant.
8. **Two Flutter versions (2026-11-26):** the owner's Mac has Flutter 3.50,
    newer than the Windows machine's. `flutter analyze` there shows infos
    asking to import `package:material_ui` instead of
    `package:flutter/material.dart`, one per file. AGP is now 9.1.1 (the
    reminders plugin needed it, and so does 3.50). Settle on one Flutter
    version, then migrate the imports as their own change. Icons rendered on
    the Mac differ by a few edge pixels from the committed ones, so regenerate
    icons on one machine only.

## Out of scope for v0.1
- DLS, Test / multi-day formats, follow-on.
- Player photos. Cloud sync is planned in "Cloud: shared matches".
