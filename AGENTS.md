# AGENTS.md — start here

Instructions for any coding agent (Claude Code, Codex, Cursor, Copilot, etc.) or
developer continuing **BNP Scorer**. Read this file fully before changing code.

## What this is
- **BNP Scorer**: a ball-by-ball cricket scoring app for local / gully matches,
  Android + iOS, built with Flutter. Owned by **BitsNPixs Technologies Private Limited (BNP)**.
- Long-term goal: a CricHeroes-style platform (live scores, teams, tournaments,
  stats). Scope is **cricket only**. v0.1 is the offline scorer.
- The UI must be **simple for local scorers and eye-catching** (big keys, clear
  colours, readable in sunlight). Keep that bar for every screen you add.

## Read in this order
1. `AGENTS.md` (this file): rules, status, gotchas.
2. `docs/ROADMAP.md`: product context, decisions, **what to do next**, open issues.
   `docs/PLAYER_PROFILES.md`: the registered-players work, step by step.
3. `docs/ARCHITECTURE.md`: how the engine, events, state, storage and UI fit.
   It opens with the whole system on one page (`docs/diagrams/system.svg`,
   generated from `system.architecture.json`; update it when a service,
   store or the path between them changes, never by hand).
4. `README.md`: setup and verify commands.
5. `CHANGELOG.md`: what changed and what is unverified.

## Current status (keep this section up to date)
- **0.9.0-beta.15 (build 16) built 2026-12-04** on the Mac, upload-signed
  (same key as beta.14; versionCode 16 read back from the APK), with the
  fix for published tournaments, the watched cup from the stored page and
  the three small fixes of 2026-12-03; notes in
  `docs/releases/0.9.0-beta.15.md`. **Released 2026-12-04** as GitHub
  Release `v0.9.0-beta.15` on the owner's word. **Not on a phone yet.**
  The API server was not redeployed for it: only the "bye" mark in a
  watched cup's bracket waits on `sh cloud/api/deploy.sh` and `rebuild.sh`.
- **Tournament view, slice 4 of 4 (2026-12-04): the web pages. Not
  pushed.** The owner turned down the light mockups (direction A) and
  asked for the current site's look; direction B, "the night ground"
  (same canvas, claude.ai/artifact/AJgUhJqx3AdBw98DvzXLxw), got the go.
  `site/tournaments.html` (list by stage) and `site/tournament.html?id=`
  (Matches, Bracket, Table, Stats, Prizes; a live game's score from its
  match), `site/tournaments.js` (helpers tested in
  `site_tests/tournaments.test.js`), styles in `matches.css`;
  `matches.js` now exports `BnpMatches.helpers` and `BnpMatches.ui`. Cups
  link on every page, the home page's features and FAQ, the privacy
  policy. 56 site tests; real-font renders with sample cups at 360 and
  1280 px, every tab, no sideways scroll. **Not seen with a real cup**
  (the live database has none yet) and not on a phone's browser. The
  tournament plan's four slices are all built; next, players.
- **Tournament view, slice 3 of 4 (2026-12-03): the app's watched cup
  reads the stored page. Not in a build.** `CupPage`, `PageFixture`,
  `PageGame`, `PageSide`, `parseCupPage` (`data/cup_page.dart`);
  `CloudCups.watchPage`, `WatchedCup`, `parseWatchedCup`;
  `CloudMatches.watchCard`; `watchedCupProvider`,
  `publishedStatusProvider`. `TournamentView` draws every tab from a
  `CupPage` alone: the watched screen from `tournamentViews/{id}` (one
  document, no match's balls), the organiser's own from the same view
  made on the phone (`TournamentView.own`, keeping the progress for the
  organiser's actions). A game being played reads its score from the
  match's card. `PrizesTab` takes the prizes, fee and rules, and the
  tournament only when it is the organiser's. The view gained `bye` on a
  bracket side (a cup's team drawn into a later round).
  `watchTournament`, `publishedTournamentProvider` and
  `publicTournamentProgressProvider` are gone. 37 match view, 87 API,
  809 app tests (the page against the phone's numbers for every demo
  cup; no match downloaded when watching); real-font renders of the
  watched cup at 360 dp in both themes; debug build passes. No screen
  looks different. **Owner to run `sh cloud/api/deploy.sh` and
  `sh cloud/api/rebuild.sh`** for `bye` to reach stored pages (nothing
  else needs it). **Not on a phone, not against the real Firestore**
  (the live database has no cup yet). A cup published seconds ago reads
  "no longer published" until the server has copied it, then fills in.
  The lists of cups (Everyone, Organisers) still read `tournaments`.
  Pushed. Next: slice 4, the web page, after a design direction is
  approved; what waits on the owner is listed at the top of
  docs/ROADMAP.md "Next, in order".
- **Tournament view, slice 2 of 4 (2026-12-03): the server stores it and
  the API serves it. Not deployed.** `cloud/api/lib/cups.dart`
  (`cupCopiesOf`, `CupProjector`, `CupStore`, `CupSnapshot`,
  `cupCardsCollection`, `cupViewsCollection`, `liveMatchState`,
  `cupSchema`), `FirestoreCupStore` (`store.dart`), `Projector(cups:)`,
  `cupIdOf` and `POST /rebuild-cups` (`server.dart`),
  `MatchReads.cupView` / `cupCards`, `GET /v1/tournaments` and
  `/v1/tournaments/{id}` (`api.dart`, kept `cupSeconds`). A tournament
  and its matches are read as they were at one moment and a copy is
  replaced only by one read later (`sourceReadTime`). `tournamentView`
  now marks a fixture being played `live` and embeds a match's card only
  once finished, so a view changes when a match starts, ends or changes
  result, never per ball (`matchStates` on the card tells). Rules:
  `tournamentCards`, `tournamentViews` (read all, write none). Index:
  `tournamentCards` by `stage`, `sourceReadTime`. `deploy.sh` adds the
  trigger `bnp-api-projector-tournaments`; `rebuild.sh` rebuilds cups
  after matches. 87 API, 37 match view, 803 app tests; the Firestore
  store, the rules and a full run in the emulator (26 checks).
  **Deployed 2026-12-03:** the owner ran `sh cloud/api/deploy.sh` and
  `sh cloud/api/rebuild.sh`, then on the owner's word the rules (the
  live rules matched the repo's before they were replaced). Checked
  live: the trigger `bnp-api-projector-tournaments` exists, the index is
  READY, anyone reads the two collections and nobody writes them (404
  and 403), `/v1/tournaments` answers with and without `stage`. **Not
  seen live with a real cup:** the live `tournaments` collection is
  empty until a phone with the publishing fix (not in a build yet)
  saves one, so the trigger and Firestore's `readTime` are proven only
  in the emulator. Slice 3 followed the same day (above).
- **Tournament view, slice 1 of 4 (2026-12-03): its definition.**
  `packages/match_view/lib/src/tournament.dart`: `tournamentCard` (for
  lists), `tournamentView` (the card, teams, every fixture with its
  match's card, tables, bracket with side names, prizes, the stats),
  `TournamentStage`, `tournamentStageOf`, `statsBookJson` /
  `parseStatsBook` / `parseTeamStats` (a `StatsBook` through JSON, with
  the leaderboards' orders as `leaders`), `tournamentViewVersion`. Never
  who has paid. A knockout cup's `tables` is empty, a plain league's
  `bracket` too: readers only show. `decimal`, `signedDecimal`,
  `highScoreText`, `bestBowlingText` moved to `packages/match_view`
  (still exported by `ui/format.dart`). 37 match view, 803 app tests:
  every demo cup's view, through JSON, gives back the phone's numbers.
  **Nothing stores or reads it yet:** next the server (slice 2), the
  app's watched cup (3), the web page (4).
- **Plan agreed (2026-12-03): one read side, and a website of its own.**
  The owner wants a dedicated, freshly designed website showing
  everything the app shows (view only), with no patchwork. Design: the
  server works out a finished view of every viewable thing (as it does
  for matches), the app reads the views from Firestore and the website
  through the API; screens and pages only display. Two trials passed (a
  tournament's view kept right under doubled, shuffled and simultaneous
  triggers; a server-built match page with the score in its link
  preview). Order: tournaments, players, teams, Pavilion, leaderboards
  and search, each end to end; mockups of the new site first. All of it:
  docs/ROADMAP.md "One read side, and a website of its own". **Nothing
  built yet. The trial Worker `bnp-web-trial` is still live.**
- **Published tournaments never arrived; fixed (2026-12-03); not in a
  build.** Found by a trial for the website plan: Firestore refuses a
  list inside a list, and `Tournament.toPublicJson` sends `groups` as
  one, so every `publishTournament` failed silently (`sendInBackground`);
  the live `tournaments` collection was empty. Now `tournamentDocument`
  (`data/cloud_cups.dart`) stores groups as `{teamIds: [...]}` (engine
  `groupsForStore`; `Tournament.fromJson` reads both), and
  `SyncingTournamentRepository.republishAll` sends an organiser's cups
  once more per account (`bnp_scorer.cupsRepublished`). `FakeCloudCups`
  runs what it is sent through `checkStorable` (`test/fakes.dart`), which
  refuses what Firestore refuses. 241 engine, 802 app tests; in the
  Firestore emulator under the repo's rules the old shape is refused, the
  new one stored and read back the same; debug build passes. **Not on a
  phone, not against the real Firestore.** Phones up to beta.14 skip
  cups in the new shape (they could never see any).
- **Small fixes (2026-12-03), owner's "go 5"; not in a build.** Last man
  stands results never read more than "won by 10 wickets" (owner's call:
  cap at 10; `matchStatus` in `packages/match_view`, the stored margin
  stays the wickets in hand). New match's Start checks are a pure
  function, `startBlocker` with `maxBowlerOversFor`
  (`state/team_draft.dart`), unit-tested case by case. A Super Over left
  over from a corrected result reads "Not needed: the result changed" and
  cannot be started (`TournamentProgress.unneededDeciders`). 240 engine,
  26 match view, 64 API, 800 app tests; debug build passes. The other
  tournament edge cases stay open with reasons in docs/ROADMAP.md "Open
  issues". Not seen in a real-font render.
- **0.9.0-beta.14 (build 15) built 2026-12-03** on the Mac, upload-signed
  (same key as beta.13; versionCode 15 read back from the APK), with the
  team, ground, scorer and umpire pages read from the server's copies
  (below, deployed); notes in `docs/releases/0.9.0-beta.14.md`.
  **Released 2026-12-03** as GitHub Release `v0.9.0-beta.14` (Latest;
  the website's download serves it, checked). Installed the same day on
  the iPhone as a Personal Team build over beta.9 (`devicectl`, data
  kept; the phone reports 0.9.0.14 / 15). **Not tried there yet; not on
  the Android phone.**
- **0.9.0-beta.13 (build 14) built 2026-12-02** on the Mac, upload-signed
  (same key as beta.12; versionCode 14 read back from the APK), with match
  reports, the notice for a match set for later, the Everyone list from
  cards and careers from stored lines (all below, all deployed); notes in
  `docs/releases/0.9.0-beta.13.md`. **Released 2026-12-02** as GitHub
  Release `v0.9.0-beta.13` (target a53e93d, Latest); the website's
  download serves it (downloaded and checked: versionCode 14, the same
  file as built). **Not on a phone yet;** the owner installs it from the
  website.
- **Team, ground, scorer and umpire pages read the server's copies
  (2026-12-03); website stage 5 done.** Owner's go ("go 1"). Engine
  `InningsLine`, `MatchLines.innings`, `statsOfLines` (`computeStats` now
  adds up lines through it); `matchLinesJson` / `parseMatchLines` carry
  `innings` (optional: old lines read with none); the projector adds
  `teamIds`, `groundId`, `umpireIds` to cards and `teamIds` to lines. App:
  `MatchesOf`, `CloudMatches.cardsWhere` / `countWhere` / `teamLinesOf`,
  `PublishedCard.ballsIn` (`byTeam`, `byGround`, `byOwner`, `byUmpire`,
  `countByOwner`, `countByUmpire` are gone); `FoundCards`, `_findCards`,
  `teamLinesProvider`; `teamMatchesProvider`, `groundMatchesProvider`,
  `personMatchesProvider` give cards (`CareerMatch`, `FoundMatches` are
  gone); `FoundMatchCard` (`widgets/match_card.dart`). Five new indexes
  in `firestore.indexes.json`. 238 engine, 25 match view, 64 API, 793 app
  tests; team numbers from stored lines equal those from replayed matches
  for every demo team; debug build passes. No screen looks different.
  **Deployed 2026-12-03:** the owner ran `sh cloud/api/deploy.sh` and
  `sh cloud/api/rebuild.sh` (live: all 14 cards carry `teamIds`, all 4
  lines `teamIds` and `innings`), then on the owner's word the five
  indexes (all READY); the app's five queries answered live. Pushed.
  **Not in a build, not on a phone.**
- **Careers read the server's stored lines (2026-12-02); website stage 5,
  second half.** Agreed with the owner (one record per finished match; the
  latest 100 first, the rest on "Load older matches"; team stats later).
  Engine `MatchLines`, `PlayerLine`, `matchLinesOf`, `careerOf`,
  `playerLinesIn`, `PlayerCareerBuilder` (`lines.dart`), with `computeStats`
  adding up the same lines; `matchLines`, `matchLinesJson`,
  `parseMatchLines` (`packages/match_view`); the projector writes
  `matchLines/{id}` with the card and view and removes it when a match no
  longer counts; rules (read only) and an index (`playerIds`, `createdAt`).
  App: `CloudMatches.linesOf` / `cardsOf` / `cardsById` (`byPlayer` is
  gone), `playerLinesProvider` with `PlayerLinesNotifier.loadOlder`,
  `playerCareerProvider` (now an `AsyncValue`, not a future),
  `playerMatchCardsProvider`, `hiddenMatchCardsProvider` (replaces
  `hiddenCareerProvider`), the "Showing the latest 100 matches" panel on
  the profile. 235 engine, 23 match view, 63 API, 783 app tests; a career
  from stored lines equals one from replayed matches for every demo
  player; store, paged query and rules in the Firestore emulator (11
  checks); the panel seen in real-font renders at 360 dp in both themes;
  debug build passes. Measured on the demo: 3.7 KB of lines against 26 KB
  for a ten-over match. **Deployed 2026-12-02:** the owner ran
  `sh cloud/api/deploy.sh` and `sh cloud/api/rebuild.sh` (14 matches
  re-stored, 4 finished ones got lines), then on the owner's word the
  rules, the index and the Functions; checked live (anyone reads
  `matchLines`, nobody writes; the app's career query answers through the
  new index). Pushed. **Not in a build, not on a phone.** The team,
  ground, scorer and umpire pages followed on 2026-12-03 (below).
- **Everyone's matches read the server's cards (2026-12-02), piece 3 of
  three; website stage 5, first half.** `CloudMatches.recentCards`,
  `PublishedCard`, `parsePublishedCard` (`data/cloud_matches.dart`);
  `MatchCardData.of` / `.ofCard` and `MatchCard.published`
  (`widgets/match_card.dart`); `publicMatchesProvider` now gives cards;
  `CloudMatches.recent` is gone. A test compares the two cards after every
  ball of the demo's matches (`serverCardOf` in `test/fakes.dart` builds a
  card as the server does). 776 app tests; the live `matchCards` were
  checked for every field read (14 cards). No server change. **Not in a
  build, not on a phone.** New dependency in behaviour: the list shows a
  match only once the server has stored its card (seconds after a save),
  and nothing new if the projector is down. **Careers are not done:** they
  need per-player lines stored by the server, a format to agree with the
  owner first (done the same day, above).
- **A match set for later tells both squads (2026-12-02), piece 2 of
  three.** Function `scheduleWritten` on `schedules/{id}`
  (`scheduleChange`, `peopleOfSchedule`, `scheduleNotice`,
  `scheduleNoticeKey` in `cloud/functions/src/playing.ts`): set or moved to
  another time, kind `team`, once per time through the same `matchNotices`
  log and daily limit as match starts. App: a tapped `schedule:<id>` opens
  the match's sheet (`CloudCups.schedule`, `home_screen.dart`). 772 app, 76
  Functions tests; the Function in the emulators (7 checks). **Deployed
  2026-12-02 (`scheduleWritten` created); not in a build, no real push
  sent.**
- **Report a match (2026-12-02), piece 1 of three the owner asked for
  ("complete 4": this, notices before a match, the app reading the stored
  copies).** `reportMatch` from the watched match's menu and the Not me
  sheet; report kind `match`; `reviewReport` takes a match down and writes
  `removedMatches/{id}`, which the rules check on create so the scorer's
  phone cannot put it back. Admin console shows a reported match
  (`listingView`). 770 app, 71 Functions, 30 admin tests; rules and the
  Function in the emulators (14 checks). **Deployed 2026-12-02 on the
  owner's word (rules, Functions, the admin console; checked live:
  `removedMatches` refuses a read); not in a build; the console's match
  card not seen in a browser.**
- **0.9.0-beta.12 (build 13) released 2026-12-02** with Leave a team
  (below): built and upload-signed on the Mac (same key as beta.11), GitHub
  Release `v0.9.0-beta.12` (target 43520d8, Latest); the website's download
  serves it (downloaded and checked: versionCode 13). The owner installed
  it on the Android phone from the website the same day (their word; the
  phone was not connected to the Mac, so the assistant has not read the
  version back).
- **Leave a team (2026-12-02).** Built to the approved mockup and the
  owner's go (no approval; the captain is told; the captain may add them
  again; on the team's page). `teams/{id}/leaves/{playerId}` written by the
  player (rules: their own profile, on the squad, a team keeps two);
  Functions `teamLeft` and `teamPlayersAdded` take leavers off the
  published squad, again after any stale save, until the captain's phone
  drops them (`TeamSharing.applyLeaves`, run by `teamLeavesSyncProvider` at
  start and on a tapped team alert) and clears the record. App:
  `leaveTeam`, `leftText` (`widgets/leave_team_sheet.dart`), the member
  strip and "You" row on `TeamPageScreen`, who-left notes on the Teams tab
  (`leftNotes`, `clearLeftNotes`), tappable squads on a profile
  (`playerTeamsProvider` now gives `PublishedTeam`s), `withoutPlayers`
  (`data/team_repository.dart`), `CloudTeams.leave` / `leaves` /
  `dismissLeave`. 766 app, 70 Functions tests; rules and both Functions in
  the emulators (25 checks); real-font renders at 360 dp in both themes.
  **Deployed 2026-12-02 on the owner's word** (rules, indexes, twelve
  Functions with the new `teamLeft`; the console's rules matched the repo's
  before they were replaced) and pushed. In beta.12. **Not on a phone.**
- **0.9.0-beta.11 (build 12) built 2026-12-02** on the Mac, upload-signed
  (same key as beta.10), with You're playing, Not me and Tell the team
  below; notes in `docs/releases/0.9.0-beta.11.md`. Installed the same day
  on the owner's Android phone (`adb install -r` over beta.10, data kept;
  the phone reports versionCode 12). **Released 2026-12-02** as GitHub
  Release `v0.9.0-beta.11` (target d550fd2, Latest); the website's download
  serves it (downloaded and checked: versionCode 12, same key as beta.10).
  **Sign-in SMS "not working" on the Android phone (2026-12-02): not
  a fault.** The number typed there is on Firebase's test list, which
  never gets an SMS (the request is accepted, nothing is sent or counted);
  a real number got its SMS on the iPhone and on another Android phone the
  same day, the first real SMS seen on Android. Still open: a real number
  on the test list (README "Cloud": keep them off before testers).
- **You're playing, Not me, Tell the team (2026-12-02).** Built to the
  owner's calls (no approval to be picked; the rest of the squad hears too;
  Tell the team comes up by itself) and an approved mockup. Functions
  `matchStarted` and the result through `matchHighlight`
  (`cloud/functions/src/playing.ts`, `sendToAudiences` in `push.ts`; 65
  Functions tests): the eleven and each published squad, kind `team`, once
  per match and 20 a day per scorer (`matchNotices/{id}`, server only),
  never for a match made over six hours before. App: `PlayingNowStrip` on
  Matches (ids from `matchCards` through `CloudMatches.unfinishedOf`),
  `NotMeButton` on the watched match, `showNotMeSheet`, `HiddenMatches` on
  the player's own profile (`widgets/playing_now.dart`);
  `PlayerProfile.hiddenMatchIds`, `PlayerDirectory.setHiddenMatches`;
  `playerCareerProvider` leaves hidden matches out for everyone;
  `showTellTeamSheet` after Start match for a published match
  (`widgets/tell_team_sheet.dart`, `matchStartingText`). 750 app tests;
  rules emulator 14 cases, the Functions' Firestore calls 12 checks;
  real-font renders at 360 dp in both themes; debug build passes.
  **Deployed 2026-12-02 on the owner's word** (indexes, rules, all eleven
  Functions with the new `matchStarted`; the console's rules matched the
  repo's before they were replaced; checked live: `matchNotices` refuses a
  read) and pushed. **Not on a phone; no real push sent.** The card and Not
  me need a new app build; the pushes reach beta.10 phones. Not built: a player leaving a team (needs its own design: only
  the captain's phone changes a squad), reporting a scorer from a match.
- **System diagram (2026-12-01 night).** `docs/diagrams/system.svg`, at the
  top of `docs/ARCHITECTURE.md` and linked from the README: the whole
  system on one page (18 boxes: app, shared Dart packages, Firebase, the
  two Cloud Run services, website, both Cloudflare accounts), generated
  with the Archify skill from `docs/diagrams/system.architecture.json`,
  each box pinned to source lines at 2001bfa (moved again for the stored tournament copies and their trigger; before that for the stored lines of careers, `matchLines`, and three times on
  2026-12-02: for `matchStarted` and the server-only `matchNotices`, for
  leaving a team, then for match reports with `removedMatches`, the
  schedule notice and the Everyone list reading the stored cards). A box takes at most three source links, and a rebuild fails on the
  last build's receipts: delete `docs/diagrams/system.*.json` (not the
  `.architecture.json`) and `system.html` first. Rule 8 keeps it current.
  Seen in dark and light renders at desktop size; pushed, **not yet
  looked at on GitHub.** Archify's code analysis reads no Dart: on the
  TypeScript (Functions, both Workers) it found no errors or cycles, only
  long functions (the admin console's `start`, 566 lines). Ideas not
  built: a Firestore ERD, one ball's sequence, match and award lifecycles.
- **0.9.0-beta.10 (build 11) built 2026-12-01** on the Mac, upload-signed
  (same key as beta.9), with the five pieces below; notes in
  `docs/releases/0.9.0-beta.10.md`. **Released 2026-12-01** as GitHub
  Release `v0.9.0-beta.10` (target f275a15, Latest) after the owner pasted
  the rules (checked live through the Rules API) and deployed the
  Functions; the admin console redeployed; the website's download serves
  it, same key as beta.9. Installed on the owner's Android phone the same
  night (`adb install -r`, data kept); the iPhone still has beta.9.
- **iOS polish (2026-12-01), piece 5 of the five; all five done.** App
  icon from `paintLogo` (`tool/generate_app_icon_test.dart` writes the
  AppIcon set as RGB PNGs, `rgbPng`; checked in `test/app_icon_test.dart`
  and in the built app); contact picker and invite links on iOS
  (`BnpBridge` in `AppDelegate.swift`, `SceneDelegate`, `Info.plist`
  scheme; `PlatformDeviceContacts.available` on iOS too). 729 app tests;
  Simulator build runs; the system offers to open `bnpscorer://` links in
  the app. **Not tried on the iPhone: the picker and a tapped link.**
- **Hand a match to another scorer (2026-12-01), piece 4 of the five.**
  `data/match_handover.dart` (`MatchHandovers`, `FirestoreMatchHandovers`,
  `Handover`, `HandoverException`, `newHandoverCode`,
  `normalizeHandoverCode`, `handoverCodeText`, `handoverFor`);
  `MatchRecord.handedOverTo` / `handedOver`; `matchHandoversProvider`,
  `handoverMirrorProvider`, `sameEvents`; `showHandOverSheet`,
  `showTakeOverSheet`, `handoverMatchLine`, `handoverMessage`
  (`widgets/handover_sheets.dart`); scoring menu Hand over, + sheet Take
  over a match (`CreateChoice.takeOver`); `ScoringScreen` shows a
  handed-over copy as `WatchMatchScreen`. Rules `takesOver`, `handovers`.
  728 app tests; rules emulator 18 cases; real-font renders. **Owner to
  paste the rules; not tried with two phones.**
- **Pavilion Organisers (2026-12-01), piece 3 of the five.**
  `data/pavilion_organisers.dart` (`Organiser`, `organisersOf`,
  `searchOrganisers`, `newestCupsFirst`, `deletedOwnerUid`),
  `CloudCups.tournamentsBy`, `organisersProvider`, `organiserCupsProvider`;
  `OrganisersScreen`, `OrganiserCard`, `OrganiserPageScreen`,
  `latestCupText` (`screens/organisers_screen.dart`); the person page's
  tile is now the public `HeaderTile`. 716 app tests; real-font renders at
  390 dp. Privacy policy and site updated. **Not on a phone.**
- **Cup details (2026-12-01), piece 2 of the five.** Engine `BallType`,
  `Tournament.city` / `logoUrl` / `ballType` / `dateRange` / `withLook`;
  `CupLogo`, `CupLookFields` (`widgets/cup_details.dart`), `cupFacts`,
  `cupDates` (`ui/format.dart`); New tournament and Cup details
  (`TournamentDetailsScreen`, renamed in the UI) set them; both cup cards
  and the cup page's title show them. Rules `cupLookOk` (reuses `logoOk`,
  `searchOk`). 231 engine, 709 app tests; rules emulator 8 cases;
  real-font renders at 390 dp in both themes; debug build passes. **Not
  on a phone; owner to paste the rules.**
- **Reports review in the admin console (2026-12-01).** The owner's
  go-ahead for five pieces in order (reports, cup details, Organisers,
  handing a match over, iOS polish); this is the first. Reports section
  (`static/console.mjs`, logic `reportGroups`, `listingView`,
  `reportOutcome` in `review.mjs`, 29 Worker tests); Function
  `reviewReport` (`cloud/functions/src/reports.ts`, 51 Functions tests);
  rules: admins read `reports`; CSP allows the photos Worker's images.
  Emulators: 14 end-to-end checks pass; seen in a local preview at 390 px.
  **Not deployed:** rules, Functions, `npx wrangler deploy`.
- **Hat-trick awards, step 4: announce, Hall of fame, claim; beta.9 released (2026-12-01).**
  Built to the approved mockup and the owner's calls (the gift in the push;
  news on for phones that already allow notifications, offered once to the
  rest; a full delivery address; the Hall of fame on the website too).
  Functions `awardWritten` (keeps `hallOfFame/{id}`, announces once to the
  FCM topic `announcements`) and `claimGift` (`cloud/functions/src/gifts.ts`,
  20 tests); `reviewAward` deletes the claim when the gift is sent; account
  deletion removes claims. Rules: `hallOfFame` public read, `awardClaims`
  admins only. App: `NewsSwitch`, `NewsOffer`, `newsProvider`,
  `newsSyncProvider`, `PushMessages.subscribe`, the token kept while news is
  on (`PushRegistration.setNews`); `HallOfFameStrip` on Matches › Everyone,
  `HallOfFameScreen`, `WinsCard` and the claim sheet on the winner's own
  profile; a tapped `hall:` push opens the Hall of fame (702 app tests). API
  `GET /v1/hall-of-fame` (61 tests) for the website's Hall of fame (26 site
  tests). Admin console shows announcement, claim and WhatsApp / call links.
  Privacy policy and Data safety updated. Emulators: 20 end-to-end checks
  pass (the push itself needs real FCM). Deployed by the owner on
  2026-12-01 (rules, Functions, API; checked live: `hallOfFame` readable,
  `awardClaims` refused, `/v1/hall-of-fame` answers); the test awards
  were deleted first. Version bumped to **0.9.0-beta.9 (build 10)** for
  release. **Released 2026-12-01** as GitHub Release `v0.9.0-beta.9`
  (target 34b77e8, Latest), the first built and upload-signed on the Mac
  (key in `~/.bnp/`); the website's download serves it, same key as beta.8.
  Installed the same day over beta.8 on the owner's Android phone (data
  kept) and as a Personal Team build on the iPhone. **Tried end to end
  the same day:** approval, Hall of fame (app and website), the
  announcement push on the Android phone, a claim, gift sent deleting the
  claim (docs/ROADMAP.md "Next, in order" item 0).
- **Hat-trick awards, step 3: the admin console (2026-12-01).** Built to the
  approved mockup in `cloud/admin-worker/static` (logic in `review.mjs`, 12
  tests; Worker serves the files with a strict content policy, 10 door
  tests) and deployed to `bnp-admin.bitsnpixs.workers.dev`. Reviews go
  through the callable Function `reviewAward` (`cloud/functions/src/review.ts`,
  11 tests): admin claim, match finished from `matchViews`, allowed moves
  only, a history entry each. `firestore.rules`: admins read `awards` and
  their `history`, nobody writes. The admin claim is granted with
  `cloud/functions/scripts/admin.mjs`. The API server now stores each
  award's ball row and adds history for found / withdrawn / restored /
  match deleted. Checked in the Firebase emulators (17 end-to-end checks)
  and a local preview. **Deployed by the owner and tried on real data
  (2026-12-01):** a test match's hat-tricks reached the console, were
  approved (gift sent) and rejected. `AWARDS_FROM` is set to 2026-12-01.
- **Hat-trick awards, step 3: the admin site's sign-in proven (2026-12-01).**
  Owner's call: a dedicated private admin site, never on the public
  website, on BitsNPixs's Cloudflare account (not the personal `quikfly-api`
  one). `cloud/admin-worker` (Worker `bnp-admin`, account pinned) behind
  Cloudflare Access (one-time code, policy "BNP admins" by exact email);
  the Worker verifies Access's signed token with `jose` and an
  `ADMIN_EMAILS` secret and answers everything else with one plain 404
  (10 Vitest tests). Firebase web app "BNP Admin" registered and the address
  added to Firebase Auth's authorized domains. Proven on the owner's Mac and
  phone: door, token check, Firebase Google sign-in. Lessons: the Worker's
  Access must be **All traffic**; `ctx.access` came through empty, so the
  documented token check is used instead; deploys keep Access. Setup:
  README "Admin site". The photos Worker is pinned to the personal account
  until it moves. Next: the console's mockup, without a public sign-in.
- **Hat-trick awards, step 2 (2026-12-01): the server lists candidates.**
  `cloud/api/lib/awards.dart` (`Awards`, `AwardStore`, `awardIdOf`,
  `awardsFromSetting`, `reviewFields`) and `FirestoreAwardStore`
  (`store.dart`); the projector syncs `awards/{id}` after storing a match's
  copies, and on a deleted match. Owner's call: off until `AWARDS_FROM` is
  set; only matches created from that date count. 56 API tests pass, the
  store was checked against the Firestore emulator (11 checks) and the
  rules refuse app reads and writes of `awards` (403). **Not deployed:**
  the owner runs `sh cloud/api/deploy.sh` (it now keeps settings between
  deploys). Next: step 3, the admin page.
- **Hat-tricks, step 1 of the hat-trick rewards (2026-12-01).** Planned
  with the owner (docs/ROADMAP.md "Hat-trick rewards": BNP gives the gifts,
  an admin web page reviews them, approval pushes to every user). Built to
  the approved mockup: engine `hatTricksOf` / `hatTricksIn` /
  `hatTrickBalls` (`hat_tricks.dart`, rules checked against the MCC Laws),
  `BallSummary.bowlerWicket` and `isWide`, moments `hatTrickSixes` and
  `hatTrickWickets`, `PlayerStats.hatTrickSixes` / `hatTrickWickets`; the
  HAT-TRICK! burst, gold rings (`BallChip.marked`, `AppColors.gold`),
  `HatTrickPill` on scorecards, profile chips, tiles and list, follower
  alerts, `matchView['hatTricks']` and the website's pills
  (`hatTrickPills`). 226 engine, 17 match view, 41 API, 683 app and 24
  site tests pass; real-font renders checked at 360 dp in both themes.
  **Not yet on a phone.** The website shows the pills once the owner
  redeploys the API server. Next: step 2, the server finds candidates.
- **Pavilion step 4, Academies and Box cricket & nets (2026-11-30); the
  Pavilion's five tiles all work now.** Built to the approved mockup, with
  academy facilities from the owner's CricHeroes reference.
  `data/pavilion_places.dart` (`PlaceKind`, `PlaceTag`, `Place`,
  `placeIdOf`, `DuplicatePlace`, `CloudPlaces`), `PlacesScreen`,
  `PlacePageScreen`, `PlaceEditScreen`; collections `academies`, `boxes`
  (rules `placeOk`, photos through the ground photo route). Account
  deletion removes places. 670 app, 23 Functions tests pass; rules checked
  in the emulator (43 Pavilion cases); real-font renders at 360 dp.
  Deployed by the owner and **tried on the owner's Android phone
  (2026-11-30)** over adb: every Pavilion tile opens, a test box cricket
  place was added, shown, re-priced and removed under the live rules;
  Academies opens with its filters. **Released as 0.9.0-beta.8 (build 9)
  on 2026-12-01:** GitHub Release `v0.9.0-beta.8` (target bd0858d, marked
  Latest), built and upload-signed on the Windows machine. Checked from
  the Mac: the website's Download for Android serves it (versionCode 9,
  versionName 0.9.0-beta.8), signed with the same upload key as beta.7,
  so it installs over beta.7 keeping data.
- **Pavilion step 3, Umpires (2026-11-30).** Built to the approved mockup.
  `MatchSetup.umpires` (engine, optional, at most `maxUmpires` = 2;
  `Umpire{name, uid?}`, `umpireIds`); New match's `UmpireField`
  (`widgets/umpire_field.dart`: listed umpires suggested, or a typed name);
  `MatchUmpires` on the Result tab; `matchView['umpires']` and the website
  match page (`umpiresLine`). Scorers and umpires share
  `data/pavilion_people.dart` (`PavilionRole`, `PersonListing`,
  `CloudPeople`) and `PeopleScreen` / `PersonPageScreen` /
  `PersonEditScreen`; published matches carry `umpireIds`, counted with
  `CloudMatches.byUmpire` / `countByUmpire`. Owner's call: every match
  naming a listed umpire counts; the umpire hides wrong ones
  (`hiddenMatchIds`). 653 app, 205 engine, 16 match view, 41 API, 23
  Functions, 23 site tests pass; rules checked in the emulator (23 cases);
  real-font renders at 360 dp. Deployed by the owner on 2026-11-30 and
  checked live (rules allow reading `umpires` and refuse signed-out
  writes; `deleteMyAccount` and both API services on new revisions). A
  match's stored copy gains `umpires` the next time it is saved. **Tried
  on the owner's Android phone (2026-11-30), driven over adb with the
  owner's go-ahead:** List me as an umpire, the umpire suggestion and a
  typed second umpire on New match, the published match carrying
  `umpireIds` under the live rules, the Result tab's Umpires opening the
  page, the count, hiding and showing a match, and taking the listing
  down; the test listing and match were then deleted. Fixed from it: the
  keyboard hid the umpire suggestions (now scrolled into view), "1 match
  ... is counted", and a spinner while a listing saves.
- **Pavilion step 2, Scorers (2026-11-30).** Built to the approved mockup:
  `ScorersScreen` (now `PeopleScreen`; search, All / Free / Paid, "List me" offer, cards with
  matches scored), `ScorerPageScreen` (now `PersonPageScreen`; Matches scored, Overs scored, Last
  scored, WhatsApp to ask, About, matches, Share, Report) and
  `ScorerEditScreen` (now `PersonEditScreen`; town needed; places, charge, note, WhatsApp; take
  down). Listings in `scorers/{uid}`; numbers never stored, counted from
  `matches` by `ownerUid` (`CloudMatches.byOwner`, `countByOwner`).
  Account deletion removes the listing. 640 app, 23 Functions tests pass;
  real-font renders checked at 360 dp in both themes. The owner pasted the
  rules and deployed the Functions on 2026-11-30; installed on the owner's
  Android phone the same day, not yet tried there.
- **Delete my account (2026-11-30), a release blocker cleared in code:**
  Settings › My account › Delete my account (`DeleteAccountScreen`), the
  photos Worker's `DELETE /v1/account`, and the callable Function
  `deleteMyAccount` (`cloud/functions/src/account.ts`, tested). Owner's
  call: published matches and tournaments stay, anonymised ("A scorer").
  624 app, 23 Functions, 10 Worker tests pass. Deployed by the owner on
  2026-11-30 (Function, index and Worker; both answer 401 when not signed
  in). **Tried from the iPhone the same day:** signed in (the first
  sign-in on iOS), deleted; the log shows 3 matches anonymised, 1 profile,
  1 phone, 2 teams and the sign-in removed. Still
  before Play: a private contact for privacy requests (the policy's
  "Contact"), the Data safety form, version and signing.
- **Alerts stages 4 and 5 done in code (2026-11-30):** My teams (join
  request to the captain, "You're in" to an added player) and My
  tournaments (fixture set or moved, cup results) are sent by new Functions
  (`cloud/functions/src/activity.ts`, 21 Vitest tests), so no switch in
  Settings sends nothing any more. 619 app tests pass. Deployed by the
  owner on 2026-11-30 (five Functions live in asia-south1); not yet tried
  with two phones. iOS still gets no push (needs the APNs key).
- **Checked on the owner's Android phone (2026-11-30), all as expected:**
  the New match team picker and Playing XI, team search, the + Create
  sheet, the new Settings, Matches opening on live, and Pavilion Grounds;
  the rules are in the console and the photos Worker is deployed. Team
  search across two accounts (two phones) is still to be tried.
- **Pavilion step 1, Grounds (2026-11-30).** Built to the approved mockup:
  the Pavilion grid in Settings (Grounds live, the rest SOON), the grounds
  list, add / change a ground (`screens/ground_edit_screen.dart`), a
  ground's page, reports, and New match's ground suggestions linking
  `MatchSetup.groundId`. Owner's calls: only who added a ground changes it;
  duplicates (same name and town) are refused by the id itself. New
  dependency `url_launcher`. 615 app, 202 engine, 9 Worker, 41 API tests
  pass; Android and iOS builds pass; real-font renders checked. **Before a
  phone gets this build: deploy the photos Worker (`npx wrangler deploy` in
  `cloud/photos-worker`) and paste `firestore.rules`.** Not tried on a phone
  or against the real Firestore.
- **Settings tidied, Matches opens on live (2026-11-30).** Owner's call:
  keep the bottom bar, put new things (the Pavilion, next) in Settings, and
  first organise what is there in words any phone user follows. Settings is
  now a full screen (`screens/settings_screen.dart`): a card that sells
  signing in or shows you, then Settings / Your data / Help rows opening
  their own pages, approved from a mockup. Matches opens on Everyone, live
  matches first, unless a match on this phone is live. 595 app tests pass;
  seen in real-font renders, not on a phone. Next: the Pavilion in Settings (docs/ROADMAP.md "Pavilion"),
  starting with Grounds (docs/ROADMAP.md "Teams and cups" and the owner's
  CricHeroes references).
- **Find any team (2026-11-30), step 1 of 3 of "Teams and cups"
  (docs/ROADMAP.md).** Owner's decisions: every signed-in scorer's team is
  published with a "Show in search" switch; using someone's team makes a
  linked copy refreshed with one tap; teams (and later cups) get an
  optional town. Search on the Teams tab and the New match picker, a team
  page (squad, stats, matches), linked copies that keep player ids. 586
  app, 200 engine, 41 API tests pass; seen in real-font renders, **not on
  a phone, not against the real Firestore**. The owner should paste the
  new `firestore.rules` (optional `search`/`city` checks). Next: step 2,
  cup logo, town and ball type.
- **New match picks teams (2026-11-30).** After the owner found the
  "Saved teams" link easy to miss and showed CricHeroes' flow, New match
  opens on two big Home / Away slots; each opens a team picker (My teams,
  Opponents, New, search, Join a team) and then the playing eleven as a
  checklist with the last match's players ticked and C / WK on the rows.
  Approved from an HTML mockup; 566 app tests, analyze (three deprecation
  notes in `push_messages.dart`, untouched) and the debug build pass; seen
  in real-font renders in both themes, **not yet on a phone**.
- **Website and API, stage 3 of 6: the public API (2026-11-27), deployed.**
  Planned with the owner (docs/ROADMAP.md "Website and API"): a Dart
  service on Cloud Run replays each saved match with `cricket_engine` and
  stores ready-to-read copies that an API, the website and later an admin
  page read. Live: `packages/match_view` (pure Dart, 15 tests: the wording
  moved from `ui/format.dart`, re-exported there, `matchCard` / `matchView`
  and `matchNow`); the private service `bnp-api-projector` with its
  trigger, storing `matchCards/{id}` and `matchViews/{id}` on every save
  (tried from the owner's phone: balls, undos and a deleted match); and
  the public read-only API `bnp-api`
  (`https://bnp-api-482745302753.asia-south1.run.app`, `/v1/matches` and
  `/v1/matches/{id}`, 41 tests in `cloud/api`), checked against the live
  service (README "API server"). The owner runs `sh cloud/api/deploy.sh`:
  the assistant's permission check refuses to deploy a public service. A
  match not finished and not saved for six hours is `stopped`, never live
  for ever: the API sends it as `state`, and the app shows STOPPED on
  match cards and the watch screen and leaves it out of the Live tile
  (seen in a real-font render, not on a phone). **Stage 4 is done and
  live** (pushed 2026-11-27, pages checked on GitHub Pages): `site/matches.html` and `site/match.html?id=…` read the API
  (`site/matches.js`, `site/matches.css`, 17 Node tests in `site_tests/`),
  approved by the owner from renders at 360 dp; the home page and privacy
  policy link and cover them; and a published match's share sheet has
  "Share a link to the match" (545 app tests). The match page also
  listens to Firestore (`watchMatch`, library in `site/vendor/firebase`),
  so a ball shows as soon as the server has stored it (22 site tests);
  live since 2026-11-27, tried by the owner scoring a match. Not seen in a phone's
  browser, and the link not shared from a phone, yet. Next: stage 5, the app reads the
  stored copies.
- **Notifications, stage 3 of 5: follow a live match (2026-11-26).** The
  engine's `momentOf` (`moments.dart`) finds the start, a wicket, a fifty or
  hundred, a five-for, the innings break and the result from the state
  before and after one event; `matchHighlight` (`ui/format.dart`) words it,
  and `SyncingMatchRepository` publishes it as `highlight` on the match
  (clipped to the rules' 120/200 characters). The Function `matchHighlight`
  sends a new `seq` once to devices whose `follows` holds the match and want
  "follow", never to the scorer. A bell on `WatchMatchScreen` follows
  (`followedMatchesProvider`, two days), turning the kind on if needed; a
  tapped update opens the match. Tests pass; **the new rules must be in the
  console before this build reaches a phone** (it writes `follows`), then
  deploy the Function and try two phones.
- **Notifications, stage 2 of 5: push setup (2026-11-26).** The Firebase
  CLI (Homebrew) and `cloud/functions` (TypeScript, Node 22, `asia-south1`,
  9 Vitest tests) with `pushTest`; the app (`firebase_messaging`, Android
  only until an APNs key) registers a signed-in phone in `pushDevices`
  once a kind is on in Settings > Notifications, removes it before sign-out,
  and shows pushes that arrive while open. Rules for `pushDevices` are in
  `firestore.rules`. **Deployed 2026-11-26:** the project is on Blaze
  (upgraded that day), the rules are in the console, `pushTest` is live in
  asia-south1 with a 1-day build-image cleanup policy. **Tried on the
  owner's phone (2026-11-26):** a debug build from the Mac (its debug key
  now registered in Firebase), signed in, Team activity on, and the test
  push arrived (Function log: sent 1, failed 0). The phone had a backup made
  first, then beta.7 was uninstalled for the differently signed build. The
  three kinds' switches send nothing until stages 3 to 5, so don't release
  between stages.
- **Notifications, stage 1 of 5: match reminders (2026-11-26).** Decided
  with the owner: all four kinds (reminders, following a live match, team
  activity, cup updates), pushes sent by Firebase Functions, Android first
  and iOS push once the paid Apple account exists, permission asked at the
  moment it is needed (docs/ROADMAP.md "Notifications"). Built: reminders
  made on the phone (`flutter_local_notifications`, `timezone`), an offer
  above the Upcoming strip, a Remind me switch on each upcoming sheet (one
  switch for this phone's matches; per match for Everyone's), a bell on
  reminded cards, Settings > Notifications with how long before, and a tap
  opening the match. AGP is now 9.1.1 and compileSdk 37 (the plugin needs
  both). Tests, analyze and both builds pass; not yet seen firing on a phone.
- **Registered players, all built (2026-11-21), beta 0.9.0-beta.7 (build 8):**
  analyze clean, 192 engine, 477 app and 8 Worker tests passing, built with
  Firebase and upload-signed (`dist/bnp-scorer-0.9.0-beta.7.apk`), installed
  on the owner's phone (`adb install -r`), **not released**; the owner pushes.
  In it: sign in with Google or a mobile number (SMS code; a number account
  is asked for a name once and can link Google); confirm a number to claim a
  player profile; the `PlayerProfileScreen` (big photo header that collapses,
  Info, Batting, Bowling, Career, after the owner's CricHeroes and Cricbuzz
  references) built from everyone's published matches with the player's id
  (`playerIds`); owner-edited role, styles, home town and photo; add players
  by number, typed or from contacts (Android's picker, no permission), on a
  team's page and New match; shared teams with join code, QR, WhatsApp text
  and `site/join.html`, join requests the captain accepts; team logos;
  scorecard rows open profiles; tab pills inset app-wide (owner's feedback).
  Photos and logos go to the R2 bucket `bnp-photos` through the Worker
  `cloud/photos-worker`, live at https://bnp-photos.quikfly-api.workers.dev
  (the app's default `BNP_PHOTOS_URL`). New dependencies: `qr_flutter`,
  `image_picker`.
  **Tried on the owner's phone (2026-11-21):** confirming a test number
  (after turning on the Phone provider and the SMS region policy, which
  blocks test numbers too) and uploading a profile photo. **Not yet tried
  on a phone:** number sign-in from signed out, add by number, the contact
  picker, invites and joins, team logos, the new header with a 1024 px
  photo, opening the app from the join page, and anything with two phones.
  Owner's open steps and what is next: docs/ROADMAP.md "Next, in order" and
  docs/PLAYER_PROFILES.md.
- Previous run (2026-11-18): analyze clean, 182 engine and 357 app tests passing,
  beta 0.9.0-beta.6 (build 7) built with Firebase and upload-signed
  (`dist/bnp-scorer-0.9.0-beta.6.apk`): beta.5 (cups, prizes, upcoming
  matches, cloud, ball logo, brand green, pasting and importing squads, the
  CSV template) with the company spelled BitsNPixs in Settings and the
  licences screen. Published as GitHub Release `v0.9.0-beta.6` (asset
  `bnp-scorer.apk`), which the website's Download for Android button serves
  (README "Beta builds"), and installed on the owner's phone. The privacy policy
  covers the clipboard read and imported files. A two-phone try of
  cups and schedules is still to come. **What to do next is in
  docs/ROADMAP.md "Next, in order".**
- **Cloud, step 4 (2026-11-17):** the privacy policy, website and Settings text
  cover sign-in and publishing, and the scorer name never falls back to the
  email. Beta.2 may go to testers once the site is pushed, so the policy link
  shows the new text. Before the Play upload: Data safety answers (README
  "Cloud"), in-app account deletion and a private contact for privacy requests
  (docs/ROADMAP.md "Cloud: shared matches").
- **Cloud, step 1 (2026-11-17):** Google sign-in in Settings and publishing a
  signed-in scorer's matches to Firestore (README "Cloud", docs/ROADMAP.md
  "Cloud: shared matches").
- **Cloud, step 3 (2026-11-17):** in cloud builds the Matches tab has a "My
  matches / Everyone" switch; Everyone lists the latest 30 published matches
  live, and tapping one opens `WatchMatchScreen`, a read-only view with the same
  tabs as scoring. Tried on 2026-11-17 across two phones: a match scored on the
  owner's phone updated live on a Pixel 9a (Android 16) that was not signed in.
  Step 1 was tried on the owner's phone on
  2026-11-17: Google sign-in worked, a new match was published as it was
  scored, older matches stayed private, and the cloud copy replays to the same
  score.
- **Beta prep (2026-11-17):** run outs off a bye or leg bye and leg byes off a
  no-ball now score correctly; release signing reads `app/android/key.properties`
  (README "Release signing"; the key is `C:/Users/AswinBlix/bnp-upload-keystore.jks`
  on the owner's machine, never in git); uncaught
  errors are kept on the phone (`ErrorLog`) and sent from Settings > Report a
  problem; Settings shows the version and a privacy note. The bowler picker never
  leaves the scorer stuck (`bowlingRelaxation`), and a run out records the end it
  happened at. The privacy policy is `site/privacy.html`, published to
  https://bitsnpixs.github.io/bnp-scorer/privacy.html (README "Website and
  privacy policy"). Beta 0.9.0-beta.1 (build 2) is an upload-signed APK, no demo
  data, shared over WhatsApp or Drive (README "Beta builds"). The remaining beta
  steps are in docs/ROADMAP.md "Beta readiness".
- **UI redesign (2026-11-10):** night-pitch and neon-green look, a bottom bar
  (Matches, Tournaments, a raised "+" that asks New match or New tournament (`showCreateSheet`), Stats, Teams), and a
  System / Light / Dark switch in Settings, saved on the device. Animations follow
  the content: cards slide in, the overs ring fills, FOUR! / SIX! / WICKET! burst
  on the score card, confetti on a win. All are skipped when the phone asks for
  reduced motion.
- **Checked by hand on the phone so far:** launch, Home and its filter, Stats, a
  tournament's matches, New match with saved teams, the Overs tab. After the
  redesign: Home in dark and light, the Teams tab, the new icon, the release
  build, and the scoring screen through to a result, scored by the owner. The
  Home chips no longer clip. On 2026-11-17: the beta (upload-signed) installed
  after an uninstall and launched cleanly, and a backup made on the old build
  restored everything on it. On 2026-11-18: beta.4 installed over beta.3
  keeping data, and a screenshot showed Home in the brand green with the ball
  logo in the header; beta.5 and then beta.6 installed over it, keeping data.
- **Not yet checked on a real phone:** pasting a list, importing a CSV and
  sharing the template (tests and real-font renders only), the ball logo as
  launcher icon and splash, the scorecard tabs and Result tab (seen only in
  test renders with the real fonts), the bursts and confetti, the Settings sheet and its Report a problem, the new
  wicket and no-ball sheet choices, the run-out end and the eased-rule note in
  the bowler picker, and the error panel (test renders only), the Tournaments and Stats tabs,
  sharing a scorecard image to WhatsApp (the tests replace the share sheet),
  charts, the wagon wheel, and Super Overs.
- A release build (`flutter build apk --release`) was installed and ran on the
  phone on 2026-11-10. Until `key.properties` exists it is signed with the debug
  key, so it installs over a debug build. Once a real key is used, phones must
  uninstall the debug-signed app first, which deletes their data. iOS runs in the Simulator only (below).
- Since 2026-11-17 work happens on `main`, which the owner pushed to
  `github.com/BitsNPixs/bnp-scorer` (a **public** repo); there is no `dev` branch.
  Commit each finished, verified piece of work; the owner pushes.
- `test-team.xlsx` in the repo root holds real names. The owner wants it left out
  of git. The same names are in `app/lib/data/demo_data.dart`, which is tracked;
  the owner is fine with them being public (2026-11-17).
- **Brand green (2026-11-18):** the app and website accent moved from mint
  neon to the BitsNPixs green, with the night surfaces warmed to match, after
  the owner approved a preview of every screen in both themes. Chart colours
  passed the dataviz check on the new card surfaces. Website screens and the
  link preview were re-rendered.
- Logo, app icon and splash (2026-11-18): a cricket ball in the BitsNPixs
  green (`AppColors.brandGreen`) with the company logo's thin b and p across
  it, after the owner's sketch `bnp-logo-idea.png` (repo root, untracked,
  like the company logo `bitsnpixs-offical-logo.webp`). On night the b is a
  cut-out and the p chalk, its stem running out of the ball.
  The art is `paintLogo` in `lib/widgets/logo_mark.dart`; `LogoMark` shows
  the ball in the Matches header and on the shared scorecard card, and
  `app/tool/generate_app_icon_test.dart` writes the Android icon layers, the
  splash mark and the website's `site/img/icon-64.png` (ball alone),
  `icon-512.png` (on night) and `logo.png` (ball, for the link preview) from
  it; edit the art in the widget and run the generator
  (`flutter test tool/generate_app_icon_test.dart`), never by hand, then
  `python tool/build_site_assets.py`. `test/app_icon_test.dart` checks sizes
  and wiring, site included. Beta.4 carries it. The bottom bar's Matches
  tab keeps its bat and ball icon (owner's call, 2026-11-18).
- Website screens: `app/tool/generate_screenshots_test.dart` renders the app with
  the demo data, and `app/tool/build_site_assets.py` makes `site/img/` and
  `site/fonts/` (README "Website and privacy policy"). Rerun both after a visible
  change; never edit the images by hand.
- `app/android` and `app/ios` are generated. **iOS (2026-11-26):** generated
  on the owner's Mac (bundle ID `com.bitsnpixs.bnpscorer`, minimum iOS 15,
  plugins through Swift Package Manager, no Podfile); a debug build ran in
  the iPhone 17e Simulator (iOS 27.2) to the Matches home. The contact
  picker and invite links have their Swift side since 2026-12-01
  (`BnpBridge` in `AppDelegate.swift`, links through `SceneDelegate`, the
  `bnpscorer` scheme in `Info.plist`). Cloud: the iOS app is in Firebase and its gitignored
  `GoogleService-Info.plist` is copied in, with the sign-in URL schemes, by
  the Runner build step "Copy Firebase Config" (README "Cloud"); installed
  on the iPhone, sign-in not yet tried there. The iOS app icon comes from `paintLogo` since
  2026-12-01 (the icon generator writes every size in the AppIcon set as
  RGB PNGs, no alpha; `test/app_icon_test.dart` checks them). A release, signed by the owner's free Personal
  Team through the gitignored `ios/Flutter/Signing.xcconfig`, was installed
  on an iPhone 16 Pro Max the same day and opens there. See README "Setup" and
  docs/ROADMAP.md "iOS".
- Saved teams work offline and are edited on the Teams tab.
- **Squad import (2026-11-18):** "Paste a list" on New match and the team page
  reads a WhatsApp-style list (marks like (c) and (wk) apply on the team page);
  the Teams tab imports a CSV saved from Excel or Google Sheets, in either of
  two shapes, with a preview before saving, after a first sheet that shows the
  format and shares the CSV template. No new dependency: .xlsx is refused with
  save-as-CSV steps. Released in beta.5 (beta.6 too) and on the owner's phone, not yet
  tried there.
- Stats (`computeStats`) cover finished matches only, grouped by team and player
  id, leaving out Super Overs. `StatsScreen` covers every match, and
  `TournamentScreen` covers one tournament.
- Abandoned matches give a point each, stay out of team run rates and totals, and
  still count for player stats.
- Tournament formats: one league or two groups (no more), one or two legs, and no
  knockouts, a final, semi-finals or quarter-finals; or a straight knockout cup
  of up to 64 teams with byes, drawn in the order teams are ticked (Shuffle
  draw on New tournament). Cups and quarter-finals, the Bracket tab and the
  draw, and the Prizes tab with entry fees, are seen only in tests and
  real-font renders, not on a phone yet. Groups are
  split by the order of the team list and cannot be arranged by hand. League ties
  share a point and only knockout games go to a Super Over. Every knockout game
  is in `Tournament.bracket`; `TournamentProgress.nextRound` offers each as soon
  as its teams are known, and the scorer confirms with one tap. Prizes, entry
  fee, amounts paid (never published: `toPublicJson`) and rules are on the
  Prizes tab.
- **Upcoming (2026-11-17):** an Upcoming strip on Matches (dated fixtures not
  started, and friendlies set with "Schedule for later" on New match), with a
  sheet to start, change the time or ground, send a WhatsApp invite, or cancel.
  A long press on a fixture opens the same sheet. Tests and real-font renders
  only so far.
- **Cloud, cups (2026-11-17):** in cloud builds, a tournament created and a
  friendly scheduled while signed in are published (`firestore.rules` now has
  `tournaments` and `schedules`; payments are never sent, and the rules refuse
  them). Everyone gains Upcoming and Cups, and a cup opens read-only in
  `WatchTournamentScreen`. The rules are in the console (2026-11-17); not yet
  tried against the real Firestore.
- Backups (`data/backup.dart`) are versioned JSON. Bump the version only for a
  change old readers cannot handle, and keep old files readable. Restore adds
  missing records and never overwrites.
- Demo builds: `--dart-define=BNP_DEMO=true` seeds teams, five finished
  tournaments and two friendlies at launch (README "Demo data"). All of it is
  simulated through the engine. Normal builds contain none of it.
- `kotlin.incremental=false` in `app/android/gradle.properties` works around a
  Kotlin cache failure when the pub cache and project are on different drives.

## Working rules (from the project owner, mandatory)
1. Never assume. If requirements, behaviour or architecture are unclear, inspect
   the code first or ask.
2. Inspect before modifying: read the related code, config and docs first.
3. Reuse before creating (DRY). Search for an existing helper, widget or rule
   first. See "Reuse map" below.
4. Preserve consistency with existing architecture, naming and style.
5. Keep changes focused. Don't touch unrelated code.
6. Prefer simple, maintainable solutions. No new dependencies or abstractions
   without a clear need.
7. Every behaviour change gets tests (unit for logic, widget for UI flows),
   covering success, failure and edge cases. Never skip, weaken or delete a
   test to make the suite pass. Find the root cause instead.
8. Before every commit, in this order: implementation → tests → lint/analyze →
   build → docs (README / docs/ / CHANGELOG / this file's "Current status") →
   website → review the full diff for dead code, duplication and side effects.
   **Website:** a feature users can see also goes into the feature list on
   `site/index.html` (and its FAQ when it answers a common question), and a
   change to a screen shown there re-renders the screenshots (README "Website
   and privacy policy"). Owner's rule, 2026-11-18: the site always lists every
   feature in the app.
   **System diagram:** a change that adds, removes or renames a service, a
   store (a Firestore collection group, a bucket, on-phone storage), a
   boundary (an account, a project, who may write) or a path between them
   also updates `docs/diagrams/system.architecture.json` and rebuilds
   `docs/diagrams/system.svg` in the same commit (commands in
   docs/ARCHITECTURE.md "The whole system on one page"). When cited code
   moves, move the pinned revision and line ranges too. Owner's rule,
   2026-12-01: the diagram always matches the system.
9. Don't call a task done until the checks pass. Report clearly anything you
   could not test and why.
10. If you use sub-agents, they follow these same rules, and you review their
    output before accepting it.

## Architecture rules
- **How a match reads lives in `packages/match_view`** (pure Dart): the words
  for scores, dismissals and results, and the JSON of a match (`matchCard`,
  `matchView`). Its field names are a storage and API format: add, never
  rename. The app re-exports the wording from `ui/format.dart`.
- **Cricket rules live only in `packages/cricket_engine`** (pure Dart, no
  Flutter). Widgets ask the engine (`MatchPhase`, `allowedDismissals`,
  `InningsState.eligibleBowlerIds`, `availableBatterIds`) and never re-implement
  rules.
- **Event sourcing:** a match is `MatchSetup` + an ordered list of `MatchEvent`.
  All state is derived by `ScoringEngine.replay`. Never store or edit derived
  numbers. New scoring action = new event class (with JSON and a `fromJson`
  case) + handling in `engine.dart` + tests.
- **Validation before storage:** `ScoringEngine.apply` throws `ScoringException`
  (scorer-friendly message). The UI shows the message; illegal events never
  reach the log.
- **Event JSON is a storage format.** Existing type names and field names must
  stay readable. Add fields as optional with defaults. Never rename them.
- **Storage goes through `MatchRepository`, `TeamRepository` and
  `TournamentRepository`.** A tournament stores only fixtures and the match played
  for each: tables and champions are derived. A match keeps
  its own copy of its teams, so editing a saved squad never changes a past
  scorecard. Firebase / Drift become new
  implementations, not rewrites of the notifier.
- **State:** Riverpod 3 without code generation. One `AsyncNotifier` per live
  match (`liveMatchProvider(matchId)`). Notifier actions return
  `String?` (null = OK, else the error message to show).
- **Stats are derived too:** add a number to `stats.dart`, never store one.
  A number that belongs in a career is added to `PlayerLine` and
  `PlayerCareerBuilder` (`lines.dart`), and to `matchLinesJson` /
  `parseMatchLines` as an optional field, so careers from stored lines
  carry it; old stored lines gain it at the next `rebuild.sh`. A number
  for a team's record comes from `InningsLine` and `statsOfLines` the
  same way.
- **Navigation:** plain `Navigator` (31 screens, with `OrganisersScreen`, `OrganiserPageScreen`, `PlacesScreen`, `PlacePageScreen`, `PlaceEditScreen`, `PeopleScreen`, `PersonPageScreen`, `PersonEditScreen`, `GroundsScreen`, `GroundEditScreen`, `GroundPageScreen`, `SettingsScreen`, `AlertsScreen`, `AccountScreen`, `PickTeamScreen`, `PlayingXiScreen`, `WatchMatchScreen`,
  `WatchTournamentScreen` and `TournamentDetailsScreen`). `HomeScreen` is the shell:
  a bottom bar over four tabs (Matches, Tournaments, Stats, Teams) kept in an
  `IndexedStack`, built on first visit. Every other screen is pushed over it.
  Back on a tab other than Matches returns to Matches. Add go_router only with
  deep links (shared scorecards). Team invite links come in through
  `AppLinks` and open a sheet, not a route.
- **Theme:** colours come from `Theme.of(context).colorScheme` or `AppColors`.
  The accent (`AppColors.neon`, the brand green since 2026-11-18; the name is
  kept) is a fill and an accent on dark surfaces. Text on light surfaces uses
  `colorScheme.primary`, which is deep brand green in the light theme.
  Hero cards stay dark in both themes.
- **No code generation in v0.1** (no freezed, json_serializable, Drift or
  riverpod_generator). Models are hand-written and immutable.

## Reuse map (check before writing new UI)
| Need | Use |
| --- | --- |
| Card / panel surface | `SurfacePanel`, `SectionLabel` (`widgets/surface_panel.dart`) |
| Pick players | `PlayerChoiceGrid` (`widgets/player_choice_grid.dart`) |
| Bottom sheets | `SheetBody`, `RoundOption`, `OptionChips` (one choice as wrapping chips) (`widgets/scoring_sheets.dart`) |
| Avatars / team badges | `PlayerAvatar`, `TeamBadge`, `colorForName` (`widgets/avatars.dart`) |
| Ball chips (dot/4/6/W/extras) | `BallChip` (`widgets/over_strip.dart`) |
| Live indicator, status word (RESULT, STOPPED) | `LivePill`, `StatusTag` (`widgets/score_header.dart`) |
| Coloured notice strip (failed save, free hit, eased rule) | `NoticeBanner` (`widgets/surface_panel.dart`) |
| Big pad keys | `PadButton` (`widgets/score_pad.dart`) |
| A published match's page on the website, and the message that shares it | `matchPageLink`, `matchPageAddress`, `matchLinkText`, `shareText(state, link:)` (`ui/format.dart`); `showShareScorecardSheet(..., publishedMatchId:)` |
| Names, scores, figures, dismissal text, result line, rupees (`rupees`, Indian grouping) | `ui/format.dart` (the match wording comes from `packages/match_view`; add shared wording there) |
| A tournament as JSON (a card for lists, the whole page), and a `StatsBook` through JSON | `tournamentCard`, `tournamentView`, `TournamentStage`, `tournamentStageOf`, `statsBookJson`, `parseStatsBook`, `parseTeamStats`, `tournamentViewVersion` (`packages/match_view`) |
| A match as JSON for the API and website | `matchCard`, `matchView`, `stageOf`, `matchViewVersion` (`packages/match_view`) |
| Is a match live, stopped or finished right now; the time in a widget | `matchNow`, `MatchNow`, `stoppedAfter` (`packages/match_view`); `nowOf`, `clockProvider` (`state/providers.dart`; override the clock in tests) |
| A published match on a list, from the server's card | `PublishedCard`, `parsePublishedCard`, `PublishedCard.ballsIn`, `CloudMatches.recentCards` (`data/cloud_matches.dart`); `MatchCardData`, `MatchCard.published` (`widgets/match_card.dart`); `publicMatchesProvider`; `serverCardOf` in tests |
| A team's, ground's, scorer's or umpire's matches, and how many | `MatchesOf`, `CloudMatches.cardsWhere`, `countWhere` (`data/cloud_matches.dart`); `FoundCards`, `PlayerMatchCard`, `teamMatchesProvider`, `groundMatchesProvider`, `personMatchesProvider`, `matchesDoneProvider`; `FoundMatchCard` (`widgets/match_card.dart`); `FakeCloudMatches.cardQueries` in tests |
| The server's stored copies of a match | `copiesOf`, `Projector`, `MatchStore`, `FirestoreMatchStore`, `projectorHandler`, `cardsCollection`, `viewsCollection` (`cloud/api/lib`); `FakeMatchStore`, `matchDoc` in its tests |
| The website's tournament pages | `site/tournaments.js` (helpers `cupFacts`, `cupDates`, `cupShape`, `progressText`, `groupCups`, `fixtureKind`, `fixtureStatus`, `fixtureSides`, `fixtureGroups`, `liveMatchIds`, `tabsOfCup`, `bracketRounds`, `tableColumns`, `formLetters`, `leaderboards`, `rupees`, `cupRefreshMs`, `readable`; `BnpTournaments.initList`, `initCup`), built from `BnpMatches.ui` and `BnpMatches.helpers`; styles in `site/matches.css` |
| The website's match pages | `site/matches.js` (helpers `sides`, `tabsOf`, `groupMatches`, `ago`, `trustedLogo`, `refreshMs`, `stateOf`, `viewFromCopy`, `mayReplace`; live updates `watchMatch`; `BnpMatches.initList`, `initMatch`), `site/matches.css`, `site/vendor/firebase` (never edit by hand beyond its README); sample API answers for previews: `dart run tool/sample_views.dart <folder>` in `packages/match_view` |
| Hat-trick awards on the server: find, keep in step with undos, never touch the review | `Awards`, `AwardStore`, `StoredAward`, `FirestoreAwardStore`, `awardIdOf`, `awardsFromSetting`, `awardsCollection`, `reviewFields`, `pendingStatus` (`cloud/api/lib/awards.dart`, `store.dart`); `FakeAwardStore`, `hatTrickDoc` in its tests |
| A tournament's stored copies on the server: build, keep in step, read | `cupCopiesOf`, `CupProjector` (`project`, `matchChanged`), `CupStore`, `CupSnapshot`, `CupCopyState`, `FirestoreCupStore`, `cupCardsCollection`, `cupViewsCollection`, `liveMatchState`, `cupIdOf`, `MatchReads.cupView` / `cupCards` (`cloud/api/lib`); `FakeCupStore`, `cupOf`, `cupDoc`, `cupMatchDoc`, `cupMatchId` in its tests |
| The public API over the copies | `apiHandler`, `MatchReads`, `FirestoreMatchReads`, `matchNow`, `MatchNow`, `stoppedAfter`, `saveTimeText`, `liveSeconds`, `finishedSeconds` (`cloud/api/lib`); `FakeReads` in its tests |
| Snackbars / action results | `showMessage`, `reportResult` (`ui/feedback.dart`) |
| Text field styling | `fieldDecoration` (`ui/inputs.dart`) |
| Pick a day and time, ask for a ground | `pickDateTime`, `askGround` (`ui/pickers.dart`) |
| Match reminders: plan, settings, switches, the phone's notifications | `planReminders`, `ReminderLead`, `WatchedReminder`, `isReminderPayload` (`state/reminders.dart`), `reminderSettingsProvider`, `reminderSyncProvider`, `deviceNotificationsProvider`; `DeviceNotifications` (`data/device_notifications.dart`); `ReminderOffer`, `ReminderSwitch`, `ReminderSettingsPanel` (`widgets/reminders.dart`); `FakeDeviceNotifications` in tests |
| Match moments for followers: find, word, follow | engine `momentOf`, `MatchMoment`, `MomentKind` (`moments.dart`); `momentText`, `matchHighlight`, `scoreVersus`, `clip` (`ui/format.dart`); `MatchHighlight` (`data/cloud_matches.dart`); `followedMatchesProvider`, `FollowMatchButton` (`widgets/push_settings.dart`); Functions `newHighlight`, `sendHighlight` |
| Push: kinds, registration, sending | `PushKind`, `PushMessages`, `PushDevices`, `PushDevice` (`data/push_messages.dart`), `PushRegistration` (`data/push_registration.dart`), `pushKindsProvider`, `pushSyncProvider`, `pushRegistrationProvider`, `permitNotifications`; `PushSettingsPanel` (`widgets/push_settings.dart`); Functions: `sendToUsers`, `sendToDevices` (`cloud/functions/src/push.ts`); `FakePushMessages`, `FakePushDevices` in tests |
| Upcoming matches: list, strip, sheet, invite | `upcomingMatches`, `UpcomingMatch` (`state/upcoming.dart`), `upcomingProvider`, `UpcomingStrip`, `showUpcomingSheet` (`widgets/upcoming.dart`), `inviteText`, `upcomingWhen` (`ui/format.dart`) |
| Start a fixture or scheduled friendly | `startFixtureMatch`, `startScheduledMatch` (`screens/new_match_screen.dart`) |
| Fake share sheet in tests | `TextShares` (`test/fakes.dart`) |
| Colours, fonts, numbers | `AppColors`, `AppTheme`, `AppFonts.display`, `AppFonts.body` (outside the theme), `scoreStyle()` (`theme/app_theme.dart`) |
| Card edge, section heading | `cardShape`, `SectionTitle` (`widgets/surface_panel.dart`) |
| Entrance, pop and reduced motion | `EntranceFade`, `PopIn`, `reduceMotion` (`ui/motion.dart`) |
| Screen glow, confetti | `Floodlight`, `ConfettiBurst` (`widgets/stadium_effects.dart`) |
| Bottom bar | `AppBottomBar` (`widgets/app_bottom_bar.dart`) |
| Match card, number tiles, stumps art | `MatchCard`, `SummaryTiles`, `StumpsArt` (`widgets/`) |
| Which list Matches opens on, live matches first (cards) | `openOnEveryone`, `liveFirst` (`screens/matches_tab.dart`) |
| The logo (ball), in a header or drawn to a canvas | `LogoMark`, `paintLogo` (`widgets/logo_mark.dart`) |
| A match screen's frame (title, Live/Result, innings, Overs, Charts, confetti) | `MatchTabsView` (`widgets/match_tabs_view.dart`), used by scoring and watching |
| Match summary card, one innings' scorecard, finished-match tab | `ResultHero` (`widgets/result_hero.dart`), `InningsScorecard` (`widgets/innings_scorecard.dart`), `MatchResultTab` (`widgets/match_result_tab.dart`) |
| Settings: the screen, its pages, light / dark choice | `openSettings`, `SettingsScreen`, `AlertsScreen`, `AccountScreen`, `showThemeSheet`, `publicNotice`, `privacyPolicyAddress` (`screens/settings_screen.dart`); `themeModeProvider`, `AppSettings` (`data/app_settings.dart`). Words for any phone user, no jargon |
| New ids | `newId()` (`data/ids.dart`) |
| Error log, problem report text | `ErrorLog`, `problemReport` (`data/error_log.dart`), `errorLogProvider` |
| Error hooks, error box | `installErrorHandlers`, `FriendlyErrorPanel` (`ui/error_handling.dart`) |
| App version | `appVersion`, `appBuild`, `appVersionLabel` (`data/app_info.dart`) |
| Stat lists and number grids | `LeaderRow`, `StatGrid`, `StatsEmpty` (`widgets/stat_widgets.dart`) |
| Label and value rows, numbers by row and column | `KeyValueTable`, `StatsTable` (keys `stat:<row>:<column>` for tests) (`widgets/stat_widgets.dart`) |
| A player's profile and career | `openPlayer`, `PlayerProfileScreen`, `careerColumns`, `matchesIn` (`screens/player_profile_screen.dart`), `playerCareerProvider`, `playerLinesProvider` (`PlayerLinesNotifier.loadOlder`, `pageSize`), `CareerLine`, `PlayerCareer`, `playerMatchCardsProvider`, `hiddenMatchCardsProvider`, `PlayerMatchCard`; engine `playerMatchLines`, `playerLinesIn`, `careerOf`, `formatOf` |
| Each player's line in a finished match: build, store, read, add up | engine `MatchLines`, `PlayerLine`, `BattingLine`, `BowlingLine`, `HatTrickLine`, `InningsLine`, `matchLinesOf`, `PlayerCareerBuilder` (`lines.dart`), `statsOfLines` (`stats.dart`); `matchLines`, `matchLinesJson`, `parseMatchLines`, `matchLinesVersion` (`packages/match_view`); server `MatchCopies.lines`, `linesCollection` (`cloud/api/lib`); app `PublishedLines`, `LinesPage`, `parsePublishedLines`, `CloudMatches.linesOf`, `cardsOf`, `cardsById`, `teamLinesOf` (`data/cloud_matches.dart`); `teamLinesProvider`; `serverLinesOf` in tests |
| Players by mobile number, numbers | `PlayerDirectory`, `PlayerProfile` (`data/player_directory.dart`), `playerDirectoryProvider`, `playerProfileProvider`; `normalizePhone`, `maskPhone`, `phoneHash` (`data/phone_numbers.dart`); `FakePlayerDirectory` in tests |
| Add a player by mobile number, same-name check | `showAddByNumberSheet`, `confirmSamePlayer`, `signInToAddByNumber` (`widgets/add_by_number_sheet.dart`); `mergeIntoSquad(..., sameAs:)` |
| A player edits their own profile | `showEditProfileSheet` (`widgets/edit_profile_sheet.dart`), `PlayerDirectory.saveDetails`, `BattingStyle`, `BowlingArm`, `BowlingType` |
| Confirm the scorer's own number | `showPhoneLinkSheet` (`widgets/phone_link_sheet.dart`), `myProfileProvider` |
| Tab bar pill | `PillTabIndicator` (`theme/app_theme.dart`), set in both themes |
| Stat text (`+1.25`, `48*`, `3/16`) | `decimal`, `signedDecimal`, `highScoreText`, `bestBowlingText` (`packages/match_view`, exported by `ui/format.dart`) |
| JSON documents in prefs | `LocalDocuments` (`data/local_documents.dart`) |
| Delete the account | `AccountDeletion`, `HttpAccountDeletion`, `AccountDeletionException` (`data/account_deletion.dart`), `accountDeletionProvider`, `DeleteAccountScreen` (`screens/settings_screen.dart`), `PhotoStore.removeAllMine`; Function `deleteMyAccount`; `FakeAccountDeletion` in tests |
| Sign-in, the scorer | `Accounts` (Google, or a mobile number with `requestPhoneCode`/`confirmPhone`, `setName`, `linkGoogle`), `Scorer`, `accountsProvider`, `scorerProvider` (`data/accounts.dart`); `FakeAccounts` in tests |
| Published matches | `CloudMatches`, `PublishedMatch`, `parsePublishedMatch` (`data/cloud_matches.dart`), `SyncingMatchRepository`, `publisherOf`, `sendInBackground`, `cloudMatchesProvider`, `publicMatchesProvider`, `publishedMatchProvider`; `FakeCloudMatches` in tests |
| Published tournaments and friendlies | `CloudCups`, `PublishedTournament`, `PublishedSchedule`, `tournamentDocument` (what is stored; engine `groupsForStore`) (`data/cloud_cups.dart`), `checkStorable` in fakes of Firestore stores, `SyncingTournamentRepository`, `SyncingScheduleRepository` (`data/syncing_cups.dart`), `cloudCupsProvider`, `publicTournamentsProvider`, `publicUpcomingProvider`; `FakeCloudCups` in tests |
| A tournament's tabs, own or watched, and the page they draw | `TournamentView`, `TournamentView.own` (`screens/tournament_screen.dart`); `CupPage`, `PageFixture`, `PageGame`, `PageSide`, `parseCupPage` (`data/cup_page.dart`); `CloudCups.watchPage`, `WatchedCup`, `parseWatchedCup`, `watchedCupProvider`; a live game's score: `CloudMatches.watchCard`, `publishedStatusProvider`; `cupFactsOf` (`ui/format.dart`); `serverCupOf`, `FakeCloudCups(matches:)`, `FakeCloudMatches.watched` in tests |
| Gone or unreadable notice | `ScreenMessage` (`screens/watch_match_screen.dart`) |
| Overs stepper and presets | `OversPicker` (`widgets/overs_picker.dart`) |
| Tournament logic | `roundRobinFixtures`, `leagueFixtures`, `knockoutFixtures`, `knockoutBracket`, `Tournament.bracket`, `sideName`, `progressOf`, `TournamentProgress.outdated`, `unneededDeciders` (`cricket_engine`, `tournament.dart`) |
| Charts | `MatchCharts` (`widgets/match_charts.dart`), `AppColors.chartSeries`. Run the dataviz palette check before changing colours |
| Share sheet, file picker | `DeviceFiles` (`data/device_files.dart`), `deviceFilesProvider`. Override it in tests |
| Shared teams, join codes, invites, join requests | `CloudTeams`, `PublishedTeam`, `JoinRequest`, `joinCodeOf`, `normalizeJoinCode` (`data/cloud_teams.dart`), `SyncingTeamRepository`, `TeamSharing` (`data/syncing_teams.dart`), `showJoinTeamSheet` (`widgets/join_team_sheet.dart`), `teamInviteText`, `joinPageAddress` (`ui/format.dart`), `site/join.html`; `FakeCloudTeams` in tests |
| Links that open the app, team invite sheet with QR, profile share line | `AppLinks`, `joinCodeFromLink` (`data/app_links.dart`), `appLinksProvider`; `showTeamInviteSheet` (`widgets/team_invite_sheet.dart`); `joinPageLink`, `profileShareText` (`ui/format.dart`); `FakeAppLinks` in tests |
| Photos and team logos: upload, pick, show | `PhotoStore`, `HttpPhotoStore`, `DevicePhotos`, `photosBaseUrl`, `trustedPhoto` (`data/photo_store.dart`), `photoStoreProvider`, `devicePhotosProvider`, `PlayerAvatar(photoUrl:)`, `TeamBadge(logoUrl:)`; the Worker is `cloud/photos-worker`; `FakePhotoStore`, `FakeDevicePhotos` in tests |
| Contact picker (one tapped contact, no permission) | `DeviceContacts`, `PickedContact` (`data/device_contacts.dart`), `deviceContactsProvider`, channel in `MainActivity.kt`; `FakeContacts` in tests |
| Over-by-over data | `InningsState.overs`, `OverSummary`, `overHeadline` (`ui/format.dart`) |
| Saved squads | `TeamRepository`, `mergeIntoSquad`, `refreshedCopy` (`data/team_repository.dart`) |
| Pavilion grounds: model, cloud, screens, suggestions, reports | `Ground`, `Pitch`, `Facility`, `groundIdOf`, `DuplicateGround`, `CloudGrounds`, `FirestoreCloudGrounds` (`data/grounds.dart`); `cloudGroundsProvider`, `groundSearchProvider`, `groundProvider`, `groundMatchesProvider`; `GroundsScreen`, `GroundPhoto` (`screens/grounds_screen.dart`), `GroundEditScreen`, `openGround`, `GroundPageScreen`, `groundShareText`, `showReportSheet`, `reportReasons` (`screens/ground_page_screen.dart`); `GroundSuggestions` (`widgets/ground_suggestions.dart`); `CloudMatches.cardsWhere(MatchesOf.ground, …)`; search words `searchTokensFor`, `tokensMatch`, `firstSearchWord` (`data/cloud_teams.dart`); `FakeCloudGrounds` in tests |
| Pavilion scorers and umpires: listings, screens, numbers from real matches, hiding a match | `PavilionRole`, `PersonListing`, `CloudPeople`, `FirestoreCloudPeople`, `maxPersonText`, `maxPersonNote`, `maxHiddenMatches` (`data/pavilion_people.dart`); `cloudPeopleProvider`, `peopleSearchProvider`, `personListingProvider`, `personMatchesProvider`, `matchesDoneProvider`, `PersonKey`; `PeopleScreen`, `PersonCard`, `ChargeFilter`, `openPersonForm`, `shownCount`, `personPlaces`, `personCharge` (`screens/people_screen.dart`), `PersonPageScreen`, `openPerson`, `doneAgo`, `personShareText`, `personReportReasons` (`screens/person_page_screen.dart`), `PersonEditScreen`; `CloudMatches.cardsWhere`, `countWhere` (`MatchesOf.scorer`, `MatchesOf.umpire`); `showReportSheet(..., reasons:)`; `FakeCloudPeople` in tests |
| Hat-tricks: find, mark, word | engine `hatTricksOf`, `hatTricksIn`, `hatTrickBalls`, `HatTrick`, `HatTrickKind`, `BallAt` (`hat_tricks.dart`), `BallSummary.bowlerWicket` / `isWide`, `PlayerStats.hatTrickSixes` / `hatTrickWickets`; `HatTrickPill`, `hatTrickPillText`, `nameWithHatTricks`, `hatTrickKindsByPlayer` (`widgets/hat_trick.dart`); `BallChip(marked:)`, `AppColors.gold`; `ScoreHeader.hatTrickBurstDuration`; `matchView['hatTricks']`; site `hatTrickPills` |
| Umpires on a match: pick, store, show | engine `Umpire`, `MatchSetup.umpires`, `umpireIds`, `maxUmpires`; `UmpireField` (`widgets/umpire_field.dart`), `MatchUmpires` (`widgets/match_umpires.dart`); `matchView['umpires']`; site `umpiresLine` |
| Pavilion academies and box cricket & nets | `PlaceKind`, `PlaceTag`, `Place`, `placeIdOf`, `DuplicatePlace`, `CloudPlaces`, `FirestoreCloudPlaces`, `maxPlaceText`, `maxPlaceAddress`, `maxPlacePhotos` (`data/pavilion_places.dart`); `cloudPlacesProvider`, `placeSearchProvider`, `placeProvider`; `PlacesScreen`, `PlaceCard`, `placeIcon`, `placeLine` (`screens/places_screen.dart`), `PlacePageScreen`, `openPlace`, `placeShareText`, `placeReportReasons` (`screens/place_page_screen.dart`), `PlaceEditScreen`; `GroundPhoto(icon:)`; `FakeCloudPlaces` in tests |
| The admin site's door: Access token check, admin list, one plain refusal | `handle`, `admins`, `teamKeys`, `Deps`, `Refusal`, `contentPolicy` (`cloud/admin-worker/src/index.ts`); signed test tokens in `test/door.test.ts` |
| The admin console: tabs, trust checks, words, review | `tabs`, `awardsIn`, `chipsOf`, `whatLine`, `historyText`, `canApprove`, `reasons` (`cloud/admin-worker/static/review.mjs`), the page `static/console.mjs`; Function `reviewAward` with `parseReview`, `planReview`, `rejectReasons` (`cloud/functions/src/review.ts`); claim script `cloud/functions/scripts/admin.mjs` |
| Reported Pavilion listings and matches: report, list, judge, dismiss or take down | `reportKinds`, `reportTabs`, `reportGroups`, `reportCount`, `listingView`, `reportOutcome`, `isoOf` (`cloud/admin-worker/static/review.mjs`); Function `reviewReport` with `parseReportReview`, `planReportReview`, `reportKinds`, `isOpen` (`cloud/functions/src/reports.ts`); a reported match: `reportMatch`, `matchReportReasons` (`widgets/playing_now.dart`), kind `match`, `removedMatchesCollection`, `ReportReviewPlan.blockMatch`, `listingView("match", …)` |
| Hat-trick gifts in the app: Hall of fame, news, the winner's claim | `HallEntry`, `CloudHallOfFame`, `FirestoreCloudHallOfFame` (`data/hall_of_fame.dart`); `GiftClaims`, `HttpGiftClaims`, `GiftAddress`, `ReachBy`, `GiftClaimException` (`data/gift_claims.dart`); `cloudHallOfFameProvider`, `hallOfFameProvider`, `playerWinsProvider`, `giftClaimsProvider`, `newsProvider`, `newsSyncProvider`; `HallOfFameStrip`, `HallCard`, `HallOfFameScreen`, `openHallOfFame`, `NewsOffer`, `NewsSwitch`, `hallWhere`, `hallWon` (`widgets/hall_of_fame.dart`); `WinsCard`, `showGiftClaimSheet` (`widgets/gift_claim_sheet.dart`); `PushRegistration.newsTopic`, `setNews`; Functions `awardWritten`, `claimGift` (`cloud/functions/src/gifts.ts`); `FakeCloudHallOfFame`, `FakeGiftClaims` in tests |
| Open WhatsApp or another app | `ExternalLinks`, `whatsAppLink` (`data/external_links.dart`), `externalLinksProvider`; `FakeLinks` in tests |
| Find anyone's team, a team's page, linked copies, Show in search | `CloudTeams.search`, `teamById`, `searchTokensOf`, `searchWords`, `teamMatches`, `maxCityLength` (`data/cloud_teams.dart`); `TeamSharing.isHidden`, `setHidden`, `linkedOwnerOf`, `addTeam`, `refreshLinked`, `SyncingTeamRepository.publishAll`; `teamSearchProvider`, `publishedTeamProvider`, `teamMatchesProvider`; `EveryoneTeams` (`widgets/everyone_teams.dart`), `TeamTile` (`widgets/team_tile.dart`), `openTeamPage`, `TeamPageScreen` (`screens/team_page_screen.dart`), `teamStatsSections` (`screens/team_stats_screen.dart`); `CloudMatches.cardsWhere(MatchesOf.team, …)`, `teamLinesOf`, `teamLinesProvider` |
| Pick a side on New match, its eleven, captain and keeper | `pickTeam`, `editPlayingXi`, `PickTeamScreen` (`screens/pick_team_screen.dart`), `showPlayingXi`, `PlayingXiScreen` (`screens/playing_xi_screen.dart`), `TeamDraft`, `playingSize`, `startBlocker`, `maxBowlerOversFor` (`state/team_draft.dart`), `teamHistories`, `TeamHistory` (`state/team_history.dart`), `teamHistoryProvider`; tests drive it with `test/new_match_helpers.dart` (`pickSavedTeam`, `typeTeam`, `tapStart`) |
| Hand a live match to another scorer | `MatchHandovers`, `FirestoreMatchHandovers`, `Handover`, `HandoverException`, `newHandoverCode`, `normalizeHandoverCode`, `handoverCodeText`, `handoverFor` (`data/match_handover.dart`); `MatchRecord.handedOverTo`, `handedOver`; `matchHandoversProvider`, `handoverMirrorProvider`, `sameEvents`; `showHandOverSheet`, `showTakeOverSheet`, `handoverMatchLine`, `handoverMessage` (`widgets/handover_sheets.dart`); `FakeMatchHandovers`, `FakeCloudMatches.setOwner` in tests |
| You're playing: tell a match's players and squads (and both squads of a match set for later: `scheduleChange`, `peopleOfSchedule`, `scheduleNotice`, `scheduleNoticeKey`, `CloudCups.schedule`), the card on Matches, Not me, Tell the team | Functions `startDue`, `claimStart`, `NoticeLog`, `peopleOfMatch`, `startAudiences`, `resultAudience`, `playingNotice`, `teamPlayingNotice`, `startsPerDay`, `startWindowMs` (`cloud/functions/src/playing.ts`), `Audience`, `sendToAudiences` (`push.ts`), `PeopleStore.claimedPlayers` / `teamsById`, `firestoreNotices`; app `PlayingNowStrip`, `NotMeButton`, `showNotMeSheet`, `setMatchHidden`, `HiddenMatches`, `sideOf` (`widgets/playing_now.dart`), `inningsOf` (`widgets/match_card.dart`), `showTellTeamSheet` (`widgets/tell_team_sheet.dart`), `matchStartingText` (`ui/format.dart`); `PlayerProfile.hiddenMatchIds` / `withHidden`, `PlayerDirectory.setHiddenMatches`, `CloudMatches.unfinishedOf`; `myLiveProfileProvider`, `myUnfinishedMatchesProvider`, `hiddenMatchIdsProvider`, `hiddenMatchCardsProvider` |
| Leave a team: the player's way out, the server's correction, the captain's phone catching up | `leaveTeam`, `leftText` (`widgets/leave_team_sheet.dart`); `CloudTeams.leave`, `leaves`, `dismissLeave`, `TeamLeave`, `minTeamPlayers` (`data/cloud_teams.dart`); `TeamSharing.applyLeaves`, `leftNotes`, `clearLeftNotes` (`data/syncing_teams.dart`); `withoutPlayers` (`data/team_repository.dart`); `teamLeavesSyncProvider`, `leftTeamsProvider`, `playerTeamsProvider`; Functions `teamLeft`, `withoutLeavers`, `leftNotice` (`cloud/functions/src/activity.ts`, `index.ts`); `FakeCloudTeams.left` in tests |
| Pavilion organisers, from published cups | `Organiser`, `organisersOf`, `searchOrganisers`, `newestCupsFirst`, `activeOf`, `deletedOwnerUid` (`data/pavilion_organisers.dart`); `CloudCups.tournamentsBy`; `organisersProvider`, `organiserCupsProvider`; `OrganisersScreen`, `OrganiserCard`, `OrganiserPageScreen`, `openOrganiser`, `organiserTowns`, `latestCupText` (`screens/organisers_screen.dart`); `HeaderTile` (`screens/person_page_screen.dart`) |
| A cup's logo, town and ball: show, edit, word | `CupLogo`, `CupLookFields` (`widgets/cup_details.dart`); `cupFacts`, `cupDates` (`ui/format.dart`); engine `BallType`, `Tournament.city` / `logoUrl` / `ballType` / `dateRange` / `withLook` |
| Read a pasted list or a CSV of teams, add players to a squad | `parsePlayerList`, `parsePlayerLine`, `parseTeamsCsv`, `parseCsv`, `addToSquad`, `planImport` (`data/squad_import.dart`), `showPastePlayersSheet` (`widgets/paste_players_sheet.dart`), `decodeTextFile` (`data/device_files.dart`); the CSV template is `teamsTemplateCsv` (same text as `site/teams-template.csv`, tested) |

## Gotchas
- **Overflow:** any `Text` in a `Row` must be `Expanded`/`Flexible` with
  `maxLines` + ellipsis. Widget tests run at 360 dp in the FlutterTest font,
  where every glyph is 1em wide, so long labels overflow and fail the test.
- **Fonts:** widget tests must set `AppFonts.useGoogleFonts = false`
  (`setUpAll`). The app ships Inter and Barlow Condensed in
  `app/assets/google_fonts/` and never downloads them (README "Fonts"). Using a
  new weight or italic means adding it to the lists in `AppFonts` and its
  `.ttf` to that folder, or it draws in the system font. `main()` awaits
  `AppFonts.preload()` (at most 3 s) so no text is laid out in a fallback font
  first.
- **Riverpod 3 specifics used here:** `ref.mounted` after `await`;
  `AsyncValue.value` is nullable; tests build
  `ProviderContainer(retry: (_, _) => null)` and keep auto-dispose providers
  alive with `container.listen`.
- **Async UI:** guard every use of `context`/`ref` after `await` with
  `context.mounted` (lint `use_build_context_synchronously`).
- **Dart 3.8 features in use:** null-aware collection elements (`{?x}`) and
  wildcard `_` parameters. Don't lower the SDK constraint.
- Storage keys are `bnp_scorer.matchIds`, `bnp_scorer.match.<id>`,
  `bnp_scorer.teamIds`, `bnp_scorer.team.<id>`, `bnp_scorer.tournamentIds`,
  `bnp_scorer.tournament.<id>`, `bnp_scorer.scheduleIds`,
  `bnp_scorer.schedule.<id>`, `bnp_scorer.themeMode`,
  `bnp_scorer.errorLog`, `bnp_scorer.playerIdsBackfill`,
  `bnp_scorer.sharedTeamIds`, `bnp_scorer.reminders`,
  `bnp_scorer.reminderLead`, `bnp_scorer.watchedReminders`,
  `bnp_scorer.pushKinds`, `bnp_scorer.deviceId`,
  `bnp_scorer.pushRegistered`, `bnp_scorer.followedMatches`,
  `bnp_scorer.hiddenTeamIds`, `bnp_scorer.linkedTeams`,
  `bnp_scorer.teamsPublished`, `bnp_scorer.teamIdsBackfill`,
  `bnp_scorer.news`, `bnp_scorer.teamLeftNotes` and
  `bnp_scorer.cupsRepublished`. Changing them loses users' data.
- **Firestore refuses a list inside a list.** A document with one is
  thrown away whole, and background sends hide the error. Store such a
  list as maps (`groupsForStore`), and make every fake of a Firestore
  store run what it is sent through `checkStorable`.
- **Cloud config:** `app/android/app/google-services.json` is gitignored. Builds
  without it have no sign-in. Firestore field names on `matches/{id}` are a
  storage format: never rename them. Rule changes go in `firestore.rules` and
  are pasted into the console by the owner. `matchCards/{id}` and
  `matchViews/{id}` are written only by the server (`cloud/api`); their
  field names are a storage and API format too, and so are
  `matchLines/{id}`'s (each player's line in a finished match, read by the
  app for careers), and `tournamentCards/{id}`'s and
  `tournamentViews/{id}`'s (a tournament worked out by the server). So are `awards/{id}`'s:
  the server writes what happened, the admin page the review fields.
  `matchNotices/{id}` (`ownerUid`, `startedAt`) is written by the Functions
  alone. The app writes the whole match document on every save, so a
  server's mark on `matches/{id}` would be wiped: keep such marks in their
  own collection.
- **Version:** bump `version:` in `app/pubspec.yaml` and `data/app_info.dart`
  together (`test/app_info_test.dart` fails otherwise). The build number must
  rise with every Play upload.
- **Animations in tests:** an animation starts its clock on the first frame after
  it starts, and reports done only once its time is past. After a tap, pump once,
  then pump past the duration (see `celebrations_test.dart`). Decorative
  animations must check `reduceMotion(context)`, and none may run longer than a
  test's settle step if it changes text a test reads.
- **`AnimatedDefaultTextStyle` replaces the inherited style** rather than merging
  it. Build its style from the theme (`textTheme.labelSmall!.copyWith`), or the
  text falls back to a serif face, as the bottom bar's labels once did.
- **Wrap and chips:** a `Container` with `alignment` fills its parent's width. Size
  to the content with `Center(widthFactor: 1)`, and test sizes as well as presence:
  `BallChip` once stretched across the screen with every test passing.
- **Wide tab bars:** scrollable tabs can start off-screen at 360 dp. Call
  `ensureVisible` before tapping one in a test.
- **Installing on a phone:** use `adb install -r`, which keeps saved data.
  `flutter install` can uninstall first.
- Name clash: "Crease" is another cricket app. The product name is BNP Scorer.
  The words crease / `CreasePanel` refer to the cricket crease, not the old name.

## Commands
```sh
# Functions (push)
cd cloud/functions && npm ci && npx tsc --noEmit && npx vitest run
# API server; the image builds from the repo root (deploy: sh cloud/api/deploy.sh)
cd cloud/api && dart pub get && dart analyze && dart test
docker build -f cloud/api/Dockerfile -t bnp-api .
# admin Worker (BitsNPixs's Cloudflare account; README "Admin site")
cd cloud/admin-worker && npm ci && npx tsc --noEmit && npx vitest run && npx wrangler deploy --dry-run
# photos Worker (run from an uppercase D: path on Windows, or Vitest loads twice)
cd cloud/photos-worker && npm ci && npx tsc --noEmit && npx vitest run && npx wrangler deploy --dry-run
# website match pages (their logic; needs Node, no packages)
node --test site_tests
# engine
cd packages/cricket_engine && dart pub get && dart analyze && dart test
# match view (wording and the API's JSON)
cd packages/match_view && dart pub get && dart analyze && dart test
# app
cd app && flutter pub get && flutter analyze && flutter test && flutter build apk --debug
```

## Definition of done for a change
Analyze is clean, all tests pass (new tests added), the debug build succeeds,
docs are updated (incl. "Current status" above and CHANGELOG), the website lists
any new feature and shows current screens, the system diagram matches the
system (rule 8), and the diff is reviewed. Commit
messages describe the why.
