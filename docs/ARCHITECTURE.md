# Architecture

How BNP Scorer works, for anyone extending it. Rules for changing it are in
`AGENTS.md`.

## The whole system on one page

![BNP Scorer: the app, Firebase, Cloud Run, the website and Cloudflare](diagrams/system.svg)

A match is its setup plus an ordered list of events; the phone and the
server both replay them with `cricket_engine`, so nothing derived is stored
by hand. Teams, cups and Pavilion listings use the same app to Firestore
path and are not drawn separately.

The picture is generated, never edited by hand. Its source is
`docs/diagrams/system.architecture.json`; after changing a part of the
system, edit that file and rebuild with [Archify](https://github.com/tt-a1i/archify)
(`<archify>` is where its skill is installed, such as
`~/.claude/skills/archify`), from the repo root:

```sh
node <archify>/bin/archify.mjs finalize architecture docs/diagrams/system.architecture.json docs/diagrams/system.html --repo-root . --quality showcase
node <archify>/bin/export-svg.mjs docs/diagrams/system.html docs/diagrams/system.svg auto
```

`system.html` is the interactive copy (click a box for its source lines); it
and the build receipts beside it are not kept in git. The source lines it
links to are pinned to a commit (`meta.repository.revision`): move the pin
when the cited code moves.

## Repository layout

```
packages/cricket_engine/        Pure Dart scoring engine (no Flutter)
  lib/cricket_engine.dart       Public exports
  lib/src/models.dart           Player, Team, MatchRules, MatchSetup, enums
  lib/src/events.dart           MatchEvent (sealed) + 8 event types, JSON
  lib/src/state.dart            Immutable derived state: MatchState, InningsState, …
  lib/src/engine.dart           ScoringEngine.replay / apply, allowedDismissals
  lib/src/stats.dart            computeStats, MVP points, Player of the Match
  lib/src/moments.dart          momentOf: the big moments followers are told
  lib/src/hat_tricks.dart       hatTricksOf: three sixes or wickets in a row
  lib/src/tournament.dart       Tournament, Fixture, fixture generation, progressOf
  test/                         Rules, stats, tournament and no-result suites
packages/match_view/            Pure Dart: how a match reads to people
  lib/src/wording.dart          matchStatus, dismissalText, scoreLine, … (the app
                                re-exports them from ui/format.dart)
  lib/src/view.dart             matchCard, matchView: the JSON the API and website use
cloud/api/                      Dart server for Cloud Run: stores each match's copies
  lib/projection.dart           copiesOf: a match document into its card and view
  lib/store.dart                MatchStore, FirestoreMatchStore (REST, googleapis)
  lib/projector.dart            Projector: newest save wins, rivals retried
  lib/awards.dart               Awards: hat-tricks listed for BNP's gift review
  lib/server.dart               projectorHandler: the trigger and /rebuild
  lib/reads.dart                MatchReads, FirestoreMatchReads: the copies, read-only
  lib/api.dart                  apiHandler: the public /v1 API, kept answers, CORS
app/                            Flutter app (package name bnp_scorer)
  lib/main.dart                 Loads SharedPreferences, installs the error handlers,
                                overrides the repositories, seeds demo data in demo builds
  lib/app.dart                  BnpScorerApp (MaterialApp, light/dark themes, saved theme mode)
  lib/data/                     Records, repositories, LocalDocuments, Backup,
                                DeviceFiles, AppSettings, ErrorLog, app version,
                                demo data, newId, squad_import.dart (pasted lists
                                and CSV files into squads)
  lib/state/                    providers.dart (repositories, lists, stats, theme mode),
                                live_match.dart
  lib/screens/                  Home (the shell), MatchesTab, NewMatch, Scoring (with the
                                scorecard tabs), Stats, player and team stats, Tournaments,
                                Tournament, NewTournament, Teams, TeamEdit, Backup
  lib/widgets/                  Score hero, over strip, crease panel, pad, sheets, panels,
                                charts, overs timeline, wagon wheel, share card, bottom
                                bar, settings sheet, floodlight and confetti, match card,
                                number tiles, stumps art, logo, paste players sheet
  lib/theme/app_theme.dart      AppColors, AppFonts, AppTheme, scoreStyle()
  lib/ui/                       format.dart, feedback.dart, inputs.dart, motion.dart,
                                error_handling.dart
  test/                         fakes, unit tests, widget tests per feature
  tool/                         generate_app_icon_test.dart: writes the logo
                                (widgets/logo_mark.dart) as the app icon and splash
                                PNGs into android/ and the website's icons into
                                site/img/ (run by hand)
docs/                           This file and ROADMAP.md
```

## 0. Match views (`packages/match_view`)

The app, the server and the website must say the same thing about a match,
so the words and the JSON shape live in one pure Dart package built on the
engine. `matchCard(state)` is a match in a few lines for a list (teams,
`stage`, `status`, each innings' score, `result`); `matchView(state)` adds
the toss, the player of the match and, for each innings, `batters`,
`yetToBat`, `extras`, `bowlers`, `fallOfWickets`, `overByOver` and, while it
is being played, `atCrease`. Every key of the card is in the view.

Both carry `v` (`matchViewVersion`). The JSON is a storage and API format:
add fields freely, never rename one, and bump `v` only for a change an old
reader cannot handle. Neither holds who scored the match or when it was
saved; the server adds those from the match document.

### Stored copies (`cloud/api`)

A match document holds balls, not a score, so a reader would have to run the
engine. Instead a Firestore trigger (Eventarc, `matches/{matchId}` written)
calls the private Cloud Run service on every save. `Projector.project`
reads the match as it is now (the event only names it), replays it and
writes `matchCards/{id}` and `matchViews/{id}` in one commit. Each copy
carries `seq` (events it was made from), `ownerUid`, `ownerName`,
`createdAt`, `updatedAt`, `sourceUpdateTime` (Firestore's save time of the
match) and `projectedAt`; the card also has what finds a match, as on the
match itself: `playerIds`, `teamIds`, and `groundId` and `umpireIds` when
set.

A match that counts for stats (finished, with a result, not a Super Over)
gets a third copy in the same commit, `matchLines/{id}`: `matchLines` in
`packages/match_view`, the JSON of the engine's `MatchLines`
(`matchLinesOf`). It holds the two sides, the ground, the overs, the
result and one entry per player picked: `id`, `name`, `teamId`, `role`,
`bat` (`runs`, `balls`, `fours`, `sixes`, `out`), `bowl` (`balls`, `runs`,
`wickets`, `maidens`, `dots`, `wides`, `noBalls`), `catches`, `stumpings`,
`runOuts`, `mvp`, `potm` and `hatTricks` (`kind`, `innings`, `over`); what
a player did not do is left out. Then one entry per innings, `innings`
(`battingTeamId`, `bowlingTeamId`, `runs`, `wickets`, `balls`, and
`rateBalls`: the balls net run rate divides by, the full quota for a side
bowled out); lines stored before 2026-12-03 have none until the next
`rebuild.sh`. It carries the same save fields, `playerIds` and `teamIds`.
The same commit deletes it when the match no longer counts
(an undo of the winning ball). These names are a storage format: add,
never rename; `v` is `matchLinesVersion`.

### Tournament views
A published tournament gets two copies too, `tournamentCards/{id}` and
`tournamentViews/{id}` (`tournamentCard`, `tournamentView` in
`packages/match_view`; `cupCopiesOf`, `CupProjector`, `CupStore` in
`cloud/api/lib/cups.dart`). The view is the card plus the teams, every
fixture (a finished one with its match's card, one being played marked
`live`: its score is on the match's own card), the tables (none for a
knockout cup), the bracket with each side's name before it is known, the
prizes, and `stats` (`statsBookJson`: every team's and player's numbers
and each leaderboard's order, read back by `parseStatsBook`). Never who
has paid. Both carry `ownerUid`, `ownerName`, `sourceReadTime` and
`projectedAt`; the card also `matchStates` (each match as `live` or the
save a finished one was read at), which the API does not send.

A view is made from many documents, so the server reads the tournament
and then its matches as they were at that same moment (Firestore's
`readTime`), stamps the copies with it (`sourceReadTime`) and replaces a
copy only with one read at a later moment, refusing the write if the copy
changed meanwhile. It runs on every save of the tournament (its own
trigger) and, from the match's run, when a match starts, ends, changes
its result or is deleted (`CupProjector.matchChanged`, which compares
with `matchStates`, so a ball of a match in play costs one small read and
no rebuild). Tournaments are found from a match by `matchIds` on
`tournaments/{id}`. These names are a storage and API format: add, never
rename; `v` is `tournamentViewVersion`.

The app shows a tournament from that view alone. `parseCupPage`
(`data/cup_page.dart`) reads it into a `CupPage`, and `TournamentView`
draws every tab from the page: `WatchTournamentScreen` from the stored
copy (`CloudCups.watchPage`, `watchedCupProvider`), the organiser's own
screen from a view made on the phone (`TournamentView.own`, which also
keeps the `TournamentProgress` for what only the organiser does: start a
game, set up a round, correct one, edit details, record payments). A
game being played shows where it stands from the organiser's own match,
or for a watcher from that match's card (`CloudMatches.watchCard`,
`publishedStatusProvider`). A watcher never downloads a match's balls
until they open the match.

The app builds a player's career from a match's lines (`CloudMatches.linesOf`, by
`playerIds` and `createdAt`, newest first, 100 a page;
`playerLinesProvider`, `PlayerLinesNotifier.loadOlder`), with the matches
on its own phone turned into the same lines there. `computeStats` adds up
those lines too (`statsOfLines`, `PlayerCareerBuilder`), so a career from
stored lines and one from replayed matches are the same sum. A team's
stats are added up the same way from its lines (`CloudMatches.teamLinesOf`
by `teamIds` and `createdAt`, the latest 100; `teamLinesProvider`).

A team's, ground's, scorer's and umpire's lists of matches, and the count
on a scorer's or umpire's card, read the cards (`CloudMatches.cardsWhere`
and `countWhere` with `MatchesOf`: `teamIds`, `groundId`, `ownerUid`,
`umpireIds`, most recently saved first, the latest 100); a match's balls
are downloaded only when it is opened. Each of these queries has its
index in `firestore.indexes.json`.

Events can arrive twice or out of order, and two instances can work on one
match at once. So a copy is replaced only by one from a save that is not
older (`sourceUpdateTime`; `seq` cannot decide, because an undo lowers it),
and the write holds only if the copy is still the one that was read;
otherwise the match is done again. A deleted match loses its copies; one
that cannot be read (a newer `schema`, damaged data) keeps its last good
copies and logs an error. `POST /rebuild` stores every match again after a
change to the view.

After storing the copies, `Awards.sync` keeps `awards/{id}` in step with
the match's hat-tricks (only when `AWARDS_FROM` is set, and only for
matches created from it; no Super Overs). The id names the match, kind,
player and completing ball, so a later save finds the same award. A new
one is created `pending` (never over an existing one); later saves rewrite
only the server's fields, with a field mask, so the admin's review
(`reviewFields`) is never touched. A hat-trick that is gone (an undo, or the
match deleted) deletes an award still `pending`, but only if it is
unchanged since it was read, and otherwise marks it `withdrawn` (and
`matchGone`). An award written from a newer save is left alone, as copies
are. A failure answers 500, so Eventarc sends the save again and the
copies are stored once more, harmlessly.

### Public API (`cloud/api`, `ROLE=api`)

The same image runs a second, public Cloud Run service with an account that
can only read. `apiHandler` serves `GET /v1/matches` (cards, newest save
first by `sourceUpdateTime`, with `state`, `limit` and a `before` cursor)
and `GET /v1/matches/{id}` (the view), leaving out `ownerUid`. A stored
copy cannot change as time passes, so the API adds `state` (`matchNow`) as
it sends each one: a match not finished and not saved for `stoppedAfter`
(six hours) is `stopped`, and `state=live` leaves those out. The rule is
`matchNow` in `packages/match_view`; the app uses it through `nowOf` and
`clockProvider` (`state/providers.dart`). It keeps each
answer for a few seconds, keyed only by what changes the answer, so traffic
does not turn into Firestore reads; bad input and impossible ids are
refused before any read. `bin/server.dart` exits unless `ROLE` is set, so
a misconfigured deploy can never put the writer on the internet.

## 1. Engine (`packages/cricket_engine`)

### Event sourcing
A match is `MatchSetup` (teams, rules, toss, venue) plus an ordered list of
`MatchEvent`s. `ScoringEngine.replay(setup, events)` folds the list into an
immutable `MatchState`. Nothing derived is ever stored.

- **Undo** = replay without the last event.
- **Validation** = `ScoringEngine.apply(setup, events, next)` replays and
  applies `next`. It throws `ScoringException(message)` if the event is illegal
  now and returns the new state otherwise. Messages are written for scorers
  ("Select a bowler first.", "Bowled is not possible on a free hit.").
- Replay cost is linear in events. A 20-over match is about 150 events, which
  is trivial. Cache snapshots only if profiling shows a need.

### Events (JSON envelope: `{type, id, at, ...payload}`)
| Class | `type` | Payload | Meaning |
| --- | --- | --- | --- |
| `OpenersSelected` | `openersSelected` | `strikerId`, `nonStrikerId` | Starts an innings |
| `BowlerChanged` | `bowlerChanged` | `bowlerId` | Bowler for the next over, or a mid-over replacement |
| `BallBowled` | `ballBowled` | `runsOffBat`, `extra` (`none/wide/noBall/bye/legBye`), `extraRuns`, `boundary`, `wicket?` {`type`, `batterOutId`, `fielderId?`, `end?` (run outs: `striker/bowler`)}, `shotZone?`, `legByes?` (no-balls) | One delivery |
| `NewBatter` | `newBatter` | `batterId` | Fills the empty slot (also a returning retired-hurt batter) |
| `BatterRetired` | `batterRetired` | `batterId`, `hurt` | Retired hurt (not out, may return) or retired out (a wicket) |
| `StrikeSwapped` | `strikeSwapped` | — | Manual correction |
| `InningsClosed` | `inningsClosed` | `reason` | Declared / ended early |
| `MatchAbandoned` | `matchAbandoned` | `reason` | Ends the match with no result |

`id` must be unique per event (`newId()`). It is the key for idempotent cloud
sync later. `at` is stored as UTC ISO-8601.

### Phases (`MatchPhase`) drive the UI
`awaitingOpeners → awaitingBowler → inPlay ⇄ awaitingBatter`, then
`inningsBreak` (innings 1 complete; the next `OpenersSelected` starts innings 2
with target = first innings runs + 1), then `completed` (result set).

### Rules implemented (each has tests)
- **Strike:** rotates on odd *completed* runs; swaps at the end of an over.
  A new batter takes the dismissed batter's end (so after a caught dismissal
  the new batter faces, unless the over just ended).
- **Run-out ends (Law 38):** a run out records the end where the wicket was put
  down (`Wicket.end`). The not-out batter goes to the other end, whoever had
  crossed, and the new batter comes in at the run-out end; the end-of-over swap
  still follows. The wicket sheet pre-selects the end the out batter was running
  to and shows who faces next, from `LiveMatchNotifier.previewWicketBall`. Run
  outs logged before the field existed follow the runs completed.
- **Wide:** not a legal ball and not faced by the batter. Penalty
  (`wideRuns`, default 1) plus any runs go to wides and are charged to the
  bowler.
- **No-ball:** not a legal ball, but faced. Bat runs go to the batter. The
  penalty (`noBallRuns`) and bat runs are charged to the bowler; other runs off
  a no-ball are byes, or leg byes when `BallBowled.legByes` is set (only allowed
  on a no-ball, with no bat runs). The next ball is a **free hit** (configurable)
  and stays a free hit through wides / no-balls.
- **Byes / leg byes:** legal and faced, at least 1 run, not charged to the
  bowler.
- **Dismissals allowed per delivery** (`allowedDismissals`):
  - free hit, no-ball, bye or leg bye: run out and obstructing the field only;
  - wide: stumped, hit wicket, run out and obstructing;
  - legal ball: everything.

  Only run out and obstructing can dismiss the non-striker or come with runs.
  Bowled, caught, lbw, stumped and hit wicket are credited to the bowler.
- **No wicket after the winning runs:** a ball whose runs reach the target
  can't also carry a wicket (Law 16.6: the match ended first).
- **Retirements:** retired hurt is not a wicket and the batter may return.
  Retired out is a wicket.
- **Bowling:**
  - a bowler can't bowl two overs in a row, or parts of two consecutive overs
    (Law 17.8);
  - a mid-over change is allowed, and that over can't be a maiden;
  - optional max overs per bowler, where a part over counts against the limit;
  - nobody is ever left unable to bowl. When no one is free under the usual
    rules, `bowlingRelaxation` eases them in steps and uses the first that frees
    someone: a bowler from part of the last over (not the bowler of its last
    ball), then the overs limit lifted, then the bowler of the last over (only
    needed mid-over). It is derived from the state, so nothing new is stored and
    old matches replay the same. `bowlerBlockReasons` gives each greyed-out
    bowler a short reason for the picker;
  - a bowler gets a figures row only after bowling a ball.
- **Innings end:**
  - all out (`teamSize - 1` wickets, or `teamSize` with last man stands);
  - overs completed;
  - target reached;
  - closed manually.
- **Last man stands:** the lone batter is always on strike.
- **Result:** won by wickets (with balls remaining), won by runs, tie, or no result
  when abandoned.
- **Super Over:** `MatchRules.superOver` ends an innings at two wickets.

### Derived state (`state.dart`)
`MatchState`:
- `setup`, `phase`, `innings[]`, `result?`, `eventCount`;
- `current`: the latest innings.

`InningsState`:
- **score:** runs, wickets, legal balls, extras;
- **players:** `batters` (`BatterScore`), `bowlers` (`BowlerFigures`);
- **crease:** striker, non-striker and bowler ids, `lastOverBowlerId`;
- **overs:** `completedOvers` and `currentOver` (`BallSummary`: label, kind, runs,
  batter, bowler, direction and the score after the ball), with `overs`
  (`OverSummary`) and `shots` for the Overs tab and charts;
- **innings record:** fall of wickets, partnership runs and balls (balls faced,
  wides excluded);
- **status:** free hit, target, complete and close reason;
- **rule helpers:** `availableBatterIds`, `eligibleBowlerIds`;
- **getters:** `oversText`, `runRate`, `runsNeeded`, `requiredRunRate`,
  `ballsRemaining`, `batter(id)`, `bowler(id)`.

### Stats (`stats.dart`)
`computeStats` folds finished matches, oldest first, into a `StatsBook` of
`PlayerStats` and `TeamStats`. Nothing is stored. Definitions:
- Average: runs per dismissal, with no value until the batter is out. Retired
  hurt is not out.
- Bowling average is runs per wicket, strike rate balls per wicket, economy
  runs per over. Run outs are not credited to the bowler.
- Points: 2 for a win, 1 for a tie.
- Net run rate: runs per over scored minus conceded. A side bowled out is charged
  its full overs. A chase that ends early uses the overs actually faced.
- A duck is out for nought; nought not out and retired hurt are not ducks.
- Formats (`formatOf`) go by the overs a side gets: T10 up to 10, T20 up to 20,
  20+ beyond. Career tables per format filter the matches and call
  `computeStats` once per column.
- `playerMatchLines(playerId, matches)` gives one `PlayerMatchLine` per finished
  match the player was picked in (sides, ground, format, result, their batting
  and bowling), in the order given. It carries no date: the app joins
  `MatchRecord.createdAt` by match id.

MVP points (`matchPoints`): a run is a point, +1 a four, +2 a six, +5 for 30,
+10 for 50, +20 for 100, 20 a wicket, 10 a maiden, 8 for a catch, stumping or run
out. Player of the Match is the top score with winners weighted by 1.25, so a
standout performance on the losing side can still take it.

### Tournaments (`tournament.dart`)
A `Tournament` holds teams, groups and `Fixture`s, and each fixture may name the
match played for it. `progressOf` joins them with the matches to derive a table
per group (league games only, including teams yet to play), a `StatsBook` of every
game, `nextRound` (fixtures ready to schedule) and the champion. A deleted match
reopens its fixture.

Formats (`TournamentFormat`): a league (one group or two, then optionally a
final, semi-finals or quarter-finals), or a straight knockout cup.

Knockouts come from `Tournament.bracket`: every knockout game, known from the
start, each side a `BracketSide` saying where its team comes from: a
`DrawnTeam`, a `TablePlace` once the league is done, or the `WinnerOf` an earlier
game. `progressOf` offers a game in `nextRound` as soon as both its teams are
known (a cup's semi-final need not wait for the other quarter-final), and gives
the teams known so far per game in `bracketTeams`; `Tournament.sideName` names an
unknown side ("Winner of Quarter-final 2"). Ids are stable: `final`, `sf1`,
`qf1`, then `r16-1` and so on.
- After a league: one group plays 1 v 8, 4 v 5, 2 v 7, 3 v 6 (quarter-finals),
  1 v 4 and 2 v 3 (semi-finals) or 1 v 2 (final). Two groups cross over (A1 v B4,
  B2 v A3, B1 v A4, A2 v B3; or A1 v B2, B1 v A2; or the group winners), so a
  group's top two meet only in the final.
- A cup (`knockoutBracket`, `knockoutFixtures` for its first round): teams in
  the draw order (`teams`) pair in order. When the number is not a power of two,
  the first teams get byes and each meets a first-round winner in round two. A
  round with one game has no number ("Semi-final"). At most 64 teams.

Organiser details: `prizes` (a title and free text, "Rs 25,000 + trophy"),
`entryFee` in whole rupees, `paid` (each team's total so far; `dueFrom`), `rules`
(free text), and a `venue` per fixture that overrides the tournament's in
`titleOf`. `toPublicJson` is everything except `paid`, for anything that leaves
the phone. New JSON fields are written only when set, so a plain league stores
exactly what it did before.

A tied knockout game gets a
decider fixture (`deciderOf`) played as a one-over match with
`MatchRules.superOver`, so an innings ends at two wickets and the side that batted
second bats first. A tied Super Over gets another. If a result changes after a knockout game is
scheduled, `outdated` offers that game with the teams the results now call for.

### Adding a rule or event (checklist)
1. Write the failing test in `engine_test.dart` using the `Scorer` helper
   (`start()`, `runs()`, `wide()`, `out()`, `rejects()`).
2. For a new event: add the class plus `typeName` in `events.dart`, add a
   `fromJson` switch case, handle it in `_MatchBuilder.apply` (the switch is
   exhaustive over the sealed class), and add a JSON round-trip assertion.
3. Make the derived state expose what the UI needs. The UI must not compute
   cricket logic.
4. Update this file's rule list and CHANGELOG.

## 2. App (`app/`)

### Data
- `MatchRecord` = `setup` + `events` + `createdAt` / `updatedAt`.
  `withEvents()` returns a copy.
- `MatchRepository`: `loadAll()` (newest first), `load(id)`, `save(record)`
  (upsert the whole record), `delete(id)`.
- `LocalDocuments`: generic JSON documents in shared_preferences, used by the
  match, team and tournament repositories. `read(id)` gives one document, or
  null if it is missing or unreadable.
- `LocalMatchRepository` (shared_preferences, through `LocalDocuments`):
  - storage layout:
    - `bnp_scorer.matchIds`: a list of ids;
    - `bnp_scorer.match.<id>`: the JSON of one `MatchRecord`;
  - a corrupt document is skipped, not fatal;
  - fine for hundreds of matches; move to Drift/SQLite before tournaments
    and stats.

- `TeamRepository`: `loadAll()` (by name), `save(team)`, `delete(id)`.
  `LocalTeamRepository` stores `bnp_scorer.teamIds` and `bnp_scorer.team.<id>`.
  `mergeIntoSquad` decides what to store when a match starts: the saved squad
  stays whole, newcomers are added, and "Fill to 11" placeholders are dropped.
  Its `sameAs` (old id to shared id) comes only from the captain confirming
  that a player added by number is a squad member of the same name; that
  member takes the shared id and keeps name, role, captaincy and gloves.
  Names alone never change an id.
- **Add by number** (cloud builds): `showAddByNumberSheet`
  (`widgets/add_by_number_sheet.dart`) looks the number up
  (`PlayerDirectory.lookupByPhone`), then offers Add to team (disabled when
  the id is already in the team) or, for a number nobody has, a name and Add
  as invited (`invite`). It returns the `PlayerProfile`; `confirmSamePlayer`
  asks when its name is already in the team. The team page swaps that
  member's id (and captain, vice-captain, keeper) or adds a second player;
  New match puts the name under the shared id (`_TeamDraft.addByNumber`,
  recording `replacedIds` for the squad) or, for someone else of the same
  name, asks to rename one first. Signed out, the button says to sign in.
  "Pick from contacts" (`DeviceContacts`, `data/device_contacts.dart`) uses
  Android's contact picker (`ACTION_PICK` on `Phone.CONTENT_URI`) through the
  `com.bitsnpixs.bnp_scorer/contacts` channel in `MainActivity.kt`: the picker
  grants access to the one tapped entry, so there is no `READ_CONTACTS`. The
  number is normalised and looked up at once; the contact's name fills the
  invite. `available` is false off Android, hiding the button.
  The team page marks each player Verified or Invited from
  `playerProfileProvider`, and the player actions sheet has View profile.
- `TournamentRepository`: newest first. `LocalTournamentRepository` stores
  `bnp_scorer.tournamentIds` and `bnp_scorer.tournament.<id>`.
- `ScheduleRepository`: scheduled friendlies (`ScheduledMatch`), soonest first.
  `LocalScheduleRepository` stores `bnp_scorer.scheduleIds` and
  `bnp_scorer.schedule.<id>`. Not in backups: a schedule is short-lived.
  `upcomingMatches` (`state/upcoming.dart`) joins them with dated fixtures into
  `UpcomingMatch`es for `upcomingProvider`.
- `Backup`: versioned JSON of matches, teams and tournaments. `Backup.decode` checks
  the whole file first, and `restoreBackup` only adds missing records.
- **Cloud** (docs/ROADMAP.md "Cloud: shared matches"):
  - `Accounts` (`data/accounts.dart`): Google sign-in through Firebase Auth
    (`FirebaseAccounts`), or `LocalOnlyAccounts` in builds without the cloud and
    in tests. `accountsProvider`, `scorerProvider`. A signed-in scorer may add a
    mobile number: `requestPhoneCode` texts a code (null when Android confirms
    the number by itself), `linkPhone` links it to the same Firebase user, or
    swaps it for the old one, and refreshes the token so rules see
    `request.auth.token.phone_number`. `Scorer.phone` carries it; it is never
    published. `changes` follows `userChanges` (linking fires no auth-state
    change) with `distinct`, since `Scorer` compares by value. Signed out,
    the same `requestPhoneCode` and `confirmPhone` sign in with the number
    (the account that has it, or a new one). A new number account has no
    name (`Scorer.needsName`, shown as `unnamedScorer`): the sheet asks for
    one (`setName`), Settings offers "Add your name" until it is set, and
    `myProfileProvider` waits for it before claiming. `Scorer.hasGoogle` is
    false for a number-only account, which Settings offers to link to Google
    (`linkGoogle`, which keeps a typed name).
  - `CloudMatches` (`data/cloud_matches.dart`): `matches/{id}` in Firestore, the
    `MatchRecord` JSON plus `ownerUid`, `ownerName`, `schema` and `savedAt`. The
    field names are a storage format, like the event JSON: never rename them.
    Since beta.7 it also carries `playerIds` (`matchPlayerIds`: everyone picked,
    both sides), which the server copies onto the match's card and lines so
    a player's matches can be found for their profile (`linesOf`, `cardsOf`). Matches
    published earlier lack it: `republishForPlayerIds` (`data/backfill.dart`)
    sends a signed-in scorer's own published matches once more, once per
    account per phone (`bnp_scorer.playerIdsBackfill`), started from `main()`
    on every sign-in. Other scorers' old matches show once they update.
  - Reading: `CloudMatches.recent` (newest 30 by `savedAt`, live) and `watch`
    (one match, live); `parsePublishedMatch` refuses a newer `schema`.
    `publicMatchesProvider` replays each match and leaves out ones that do not
    replay; `publishedMatchProvider` streams one. Neither retries on error:
    Firestore reconnects by itself, and retries cost reads.
  - `SyncingMatchRepository`: wraps the local repository. Saves locally first,
    then publishes the match if `MatchRecord.publishedBy` is the signed-in
    scorer, without awaiting the cloud (Firestore queues writes offline).
    `publisherOf` and `sendInBackground` are shared with the two below.
  - `CloudCups` (`data/cloud_cups.dart`): `tournaments/{id}` holds
    `Tournament.toPublicJson` (never `paid`), `schedules/{id}` a
    `ScheduledMatch` without `publishedBy`, each plus `ownerUid`, `ownerName`,
    `schema` and `savedAt`. `recentTournaments` (newest 20), `watchPage` (the
    server's `tournamentViews/{id}`, read as a `CupPage`),
    and `upcomingSchedules(from:)` (a range on the ISO `startsAt`, soonest
    first). `SyncingTournamentRepository` and `SyncingScheduleRepository`
    (`data/syncing_cups.dart`) publish one created while signed in
    (`Tournament.publishedBy`, `ScheduledMatch.publishedBy`), by that account.
  - `publicTournamentsProvider`, `publicSchedulesProvider`,
    `publicUpcomingProvider` (both joined by `upcomingMatches`), and
    `watchedCupProvider`, a watched tournament's page as the server keeps it
    (one document; a match scored signed out counts as not played), with
    `publishedStatusProvider` for the score of a game being played (that
    match's card).
  - `PlayerDirectory` (`data/player_directory.dart`): players by mobile number.
    `players/{id}` holds `id`, `name`, `createdBy`, `ownerUid` (null while only
    invited), `schema`, `savedAt`; the id is the `Player.id` squads and matches
    use, so stats follow the player across scorers. `phones/{hash}` maps the
    lowercase hex SHA-256 of an E.164 number (`phoneHash`) to `playerId`,
    `createdBy` and, once claimed, `claimedBy`. The number itself is never
    stored. `invite` writes both in one batch; the rules refuse a number already
    taken, and the app then uses the first player. `claim` takes over the
    invited player under the scorer's confirmed number, or creates one in
    their name. Lookups read from the server with a 10 s timeout and report
    offline instead of failing silently. `playerDirectoryProvider` (null
    without the cloud), `playerProfileProvider(id)`; `FakePlayerDirectory` in
    tests.
  - `CloudTeams` (`data/cloud_teams.dart`): `teams/{id}` holds `Team.toJson()`
    plus `playerIds`, `joinCode` (`joinCodeOf`: six characters from
    `joinCodeAlphabet`, derived from the team id, so nothing extra is stored),
    `ownerUid`, `ownerName`, `schema`, `savedAt`; anyone may read it so a code
    finds its team. `teams/{id}/joins/{playerId}` is a request to join, created
    only by the owner of that player profile and readable only by them and the
    captain. `SyncingTeamRepository` (`data/syncing_teams.dart`) is both the
    `TeamRepository` and the `TeamSharing` in cloud builds: `share` publishes a
    team and remembers it (`bnp_scorer.sharedTeamIds`), later saves republish
    it, and deleting unshares it. A team is public only once its invite is
    shared. `cloudTeamsProvider`, `teamSharingProvider`, `teamJoinsProvider`,
    `playerTeamsProvider`; `FakeCloudTeams` in tests.
  - Invite links: `site/join.html?code=...` shows the code and an "Open in BNP
    Scorer" button whose `intent://` URL starts the app with
    `bnpscorer://join?code=...` (intent filter in `AndroidManifest.xml`;
    `flutter_deeplinking_enabled` is off so the link never becomes a Navigator
    route). `MainActivity` keeps the first link and passes later ones on the
    `com.bitsnpixs.bnp_scorer/links` channel; `AppLinks`
    (`data/app_links.dart`, `appLinksProvider`, `FakeAppLinks` in tests)
    reads them, and `HomeScreen` turns an invite (`joinCodeFromLink`) into the
    Teams tab with `showJoinTeamSheet(code:)`, which looks the code up at once.
    Verified App Links were not used: they need `/.well-known/assetlinks.json`
    at the root of bitsnpixs.github.io, outside this project's Pages site.
    `showTeamInviteSheet` (`widgets/team_invite_sheet.dart`) shows the code and
    a `qr_flutter` QR of `joinPageLink(code)`.
  - Photos (`data/photo_store.dart`): `cloud/photos-worker` is a Cloudflare
    Worker in front of the R2 bucket `bnp-photos`. `PUT|DELETE /v1/avatar`
    and `/v1/team-logo/{teamId}` need `Authorization: Bearer <Firebase ID
    token>`; the Worker verifies it against Google's keys (`jose`, issuer and
    audience = the project) and writes only `avatars/{uid}.img` or
    `teams/{uid}/{teamId}.img`, so nobody can overwrite another account's
    photo. It accepts JPEG, PNG or WebP by their first bytes, up to 512 KB,
    and returns `/img/<key>?v=<time>`, which it serves with a year-long
    immutable cache (each upload changes `v`). `HttpPhotoStore` (dart:io,
    `Accounts.idToken`) talks to it at `photosBaseUrl`
    (`--dart-define=BNP_PHOTOS_URL`; empty turns photos off);
    `PlatformDevicePhotos` picks from the gallery at 1024 px, quality 80
    (sharp as the profile's full-width header).
    `PlayerProfile.photoUrl` is the owner's to set; the rules accept only an
    address ending `/img/avatars/<their uid>.img`, and claiming a profile
    clears a previous owner's photo. Team logos (`Team.logoUrl`, optional,
    written only when set) upload from the team page under the team's id,
    which a new team fixes before its first save; `mergeIntoSquad` and the
    import keep a saved team's logo. `trustedPhoto` loads only addresses under
    `photosBaseUrl/img/`, since matches and teams carry them from other
    phones. `photoStoreProvider`,
    `devicePhotosProvider`; `FakePhotoStore`, `FakeDevicePhotos` in tests.
  - `main()` starts Firebase with `Firebase.initializeApp()`; the Android config
    comes from `google-services.json` through the Google Services Gradle plugin,
    which `app/build.gradle.kts` applies only when the file exists.
- `DeviceFiles`: the share sheet (image, file or plain text) and file picker,
  replaced in tests.
- `ErrorLog`: the last 20 uncaught errors with the top of their stack, in
  `bnp_scorer.errorLog`. A repeat of the newest error raises its count instead
  of adding an entry. `installErrorHandlers` (in `main()`) feeds it from
  `FlutterError.onError` and `PlatformDispatcher.onError`, still printing to the
  console, and replaces Flutter's error box with `FriendlyErrorPanel`. Nothing
  leaves the phone: Settings > Something's not working? puts `problemReport` text (version,
  platform, a space to write, the errors) on the share sheet.

### State (Riverpod 3)
- `matchRepositoryProvider`: overridden in `main()` and in tests. It throws if
  not overridden.
- `teamRepositoryProvider` and `tournamentRepositoryProvider`, the same way.
- `savedTeamsProvider`, `tournamentsProvider` (with derived progress) and
  `statsProvider`, which follow the match list.
- `deviceFilesProvider`: defaults to the real platform, overridden in tests.
- `matchListProvider`: `FutureProvider.autoDispose` of
  `({MatchRecord record, MatchState state})` for the home list.
- `liveMatchProvider(matchId)`: `LiveMatchNotifier` (`AsyncNotifier`) holding
  `LiveMatch {record, state, saveFailed}`.
  - **Actions:** `openers`, `bowler`, `ball`, `newBatter`, `retire`,
    `swapStrike`, `closeInnings`, `abandon` each return `String?`. Null means success;
    otherwise it's the error to show. `undo()` returns `bool`.
    `previewWicketBall` returns the state a wicket would lead to without
    recording it, or null if it is not allowed.
  - **Flow:** `_add(event)` validates through `ScoringEngine.apply`, updates
    the state immediately (optimistic), then `_persist()` saves in the
    background.
  - **Save failure:** sets `saveFailed`, which shows a banner. The next
    successful save clears it, because every save writes the full log.

### A tap, end to end
Pad key → `ScoringScreen` handler (may open a sheet for runs / wicket details)
→ `notifier.ball(...)` → engine validates → new `MatchState` → widgets rebuild
from `state.phase` / `state.current` → record saved → home list invalidated.

### Screens
- **Home (the shell):** a floating bottom bar with four tabs (Matches,
  Tournaments, Stats, Teams) and a raised neon "+" that asks, from any tab,
  whether to start a New match or a New tournament (`showCreateSheet`). Tabs live in an `IndexedStack`, are built on first visit and fade in when
  chosen. Back on another tab returns to Matches.
- **Matches tab:** brand header with a Settings button (System / Light / Dark,
  Account with Google sign-in in cloud builds, Backup, then About: version and privacy note inline (in cloud builds: public only once signed in, and the policy address), Report a problem and the
  licences), a floodlit hero card with a "New match" button and stumps art, three
  number tiles (played, live, tournaments), filter chips, match cards (live pill
  with an overs bar and a neon edge, or a result tag with the winner's trophy),
  long-press to delete with a warning for tournament matches, empty state.
  Above it all, when there is any, an Upcoming strip (`UpcomingStrip`): dated
  fixtures not started yet and scheduled friendlies, soonest first, as cards
  ("Today, 6:00 PM", "Due since 6:00 PM" once the time has passed, kept for 12
  hours). A card, or a long press on a fixture in its tournament, opens the
  upcoming sheet: Start match (New match filled in), Change time, Change
  ground, Send invite (a WhatsApp-ready message, `inviteText`), and Cancel this
  match (a friendly) or Remove the time (a fixture). In
  cloud builds a "My matches / Everyone" switch sits under the header; Everyone
  shows, when there are any, Upcoming (public fixtures and friendlies; the
  sheet offers only Send invite and Open the cup) and Cups (cards with teams,
  format and organiser, opening Watch tournament), then published matches,
  live, with who scores each, opening them to watch. That list is drawn from
  the server's cards (`matchCards`, `CloudMatches.recentCards`); a match's
  balls are downloaded only when it is opened. A player's profile likewise
  reads each finished match's stored lines (`matchLines`), the latest 100
  first with Load older matches for the rest, and its lists of matches
  read the cards; so do the pages of a team (its stats from the lines), a
  ground, a scorer and an umpire.
- **New match:**
  - teams and players (type names, "Fill to 11", or pick a saved team, with extra
    squad members sitting out);
  - overs (stepper and presets 5/6/8/10/12/15/20);
  - toss winner and decision;
  - house rules: wide / no-ball runs, free hit, last man stands, max overs per
    bowler (ceil(overs/5)), shot direction;
  - venue;
  - a sticky Start button that explains what is missing (`_blocker`), and under
    it "Schedule for later": a day and time, then the teams, overs and ground
    are saved as a `ScheduledMatch` (no toss, no match yet);
  - from a scheduled friendly, teams, overs and ground are filled in (latest
    saved squads), and starting the match removes the schedule;
  - for a tournament fixture, teams and title are filled and locked. A Super Over
    also hides the overs and toss, because the rules decide them.
- **Scoring:**
  - `ScoreHeader`: floodlit hero; runs and wickets roll up when they change; an
    overs ring fills through the innings; CRR / target / RRR or projected in
    glass tiles; a FOUR!, SIX! or WICKET! burst for the ball just bowled (not on
    undo or reopening), and a shake on a wicket;
  - confetti when the match is won while scoring (not on reopening a result);
  - free-hit and save-failure banners;
  - `OverStrip`: this over's chips;
  - `CreasePanel`: batters, partnership, swap, bowler figures;
  - a bottom panel that switches by phase: `OpenersPanel`, `BowlerPanel`,
    `BatterPanel`, `ScorePad`, `InningsBreakPanel`;
  - AppBar: undo, share, and a menu with change bowler, retire batter, end
    innings and abandon match;
  - tabs under the AppBar: Live (Result once finished), one per innings, Overs
    and Charts. Swiping between tabs is off while the match is in play, so a
    hurried drag on the pad cannot leave the Live tab; tapping a tab works.
    A new innings adds its tab (the controller is keyed by the tab count);
  - once finished, the first tab is `MatchResultTab`: `ResultHero` with
    tappable innings lines, Top batter and Best bowler cards that open the
    innings they came from, and shortcut tiles to the scorecard, Overs and
    Charts.
- **Score pad (3×4):**
  - `0 1 2 3` (long-press 3 for 5+);
  - `4 6 WD NB`: WD and NB open sheets for extra runs; the NB sheet chooses bat
    runs, byes or leg byes;
  - `BYE LB OUT Undo`: OUT opens the wicket sheet. Its delivery is legal, wide,
    no-ball, bye or leg bye, and it offers only the dismissal types the engine
    allows for that delivery, plus who is out, runs completed (extras on a
    wide, bye or leg bye), where a run out happened, who faces next, and the
    fielder / keeper.
- **Scorecard (tabs on the Scoring screen):** a tab per innings
  (`InningsScorecard`), then an Overs tab and a Charts tab. Each innings tab has:
  - `ResultHero`: every innings, the result or the state of play (LIVE), and the
    Player of the Match; the open innings is marked in neon, and tapping
    another innings switches to its tab;
  - batting, with a run bar under each batter scaled to the top score (neon for
    the top scorer), `*` for not out, and 4s and 6s in coloured badges;
  - extras as chips (only kinds that happened) and a floodlit total band;
  - yet to bat as chips;
  - the fall of wickets as a horizontal timeline of red markers;
  - bowling, with the best figures (most wickets, then fewest runs) highlighted
    and wickets in a red badge.
  Columns are sized per column (`_battingWidths`, `_bowlingWidths`) so names keep
  room at 360 dp. Tapping a batter or bowler row opens their profile
  (`openPlayer`).
- **Stats:** Teams, Batting, Bowling, MVP and Boundaries across every match, leading
  to team and player profiles.
- **Player profile** (`PlayerProfileScreen`, opened by `openPlayer` from every
  stats list, a tournament's own or watched): a `NestedScrollView` whose
  pinned `SliverAppBar` holds the hero (the photo, 440 tall, or initials on
  the night gradient, 290; then name, home town, matches, role, styles, team
  and Verified or Invited) and collapses to the name; it sits in a
  `SliverOverlapAbsorber` and each tab starts with a `SliverOverlapInjector`
  (`_TabScroll`), so content never scrolls under the pinned bar. Four tabs: Info: personal
  details (`KeyValueTable`), the last five innings (each opens its match), teams,
  awards and fielding. Batting and Bowling: a period (Career, This year, Last
  10) carried across both, three headline numbers, then a `StatsTable` with an
  All column and one per format when more than one was played; a player who
  never batted or bowled gets a note, not zeros. Career: debut and last match,
  overall and per format, each opening its match. `playerCareerProvider` joins
  this phone's finished matches with the stored lines of everyone's published
  matches carrying the player's id (`linesOf`, the latest 100 first; "Load
  older matches" brings the rest). Info shows the profile's role, batting, bowling
  (`PlayerProfile.bowlingStyle`, e.g. "Right-arm medium") and home town, and
  the owner (signed in as `ownerUid`) gets a pencil that opens
  `showEditProfileSheet` (`widgets/edit_profile_sheet.dart`, saved through
  `PlayerDirectory.saveDetails`). The profile's role wins over the role in the
  latest scorecard; a match on the phone opens for scoring, any other read-only,
  and a failed cloud read shows a notice and the phone's matches. Matches
  published without `playerIds` (before beta.7) are not found.
- **Settings** (`screens/settings_screen.dart`, a full screen from the gear on
  Matches): a card at the top (signed out: what signing in gives, with Use
  mobile number and Use Google; signed in: name, "Friends can follow your
  matches live" and My profile), then Settings (Light or dark screen as a
  sheet, Reminders and alerts `AlertsScreen`, My account `AccountScreen`),
  Your data (Save a copy of my matches) and Help (Something's not working?,
  Privacy as a sheet), with the version and Credits at the foot. Every row
  is in plain words for any phone user (owner's rule, 2026-11-30).
- **Settings › My account** (signed in, cloud builds): "Add your mobile number"
  opens `showPhoneLinkSheet` (`widgets/phone_link_sheet.dart`): the number
  (`normalizePhone`), Send code, the 6-digit code, Send again, Change number;
  errors show inside the sheet, and the sheet closes by itself when Android
  confirms the number without a code (it watches `scorerProvider`). Once
  linked, "My profile" (`myProfileProvider`, which claims through
  `PlayerDirectory.claim`; claiming again is only reads) shows
  `Verified · +91 •••• 3210` and opens `PlayerProfileScreen`, and "Change
  number" reopens the sheet. Hidden without the player directory.
- **Tabs:** every `TabBar` uses the theme's `PillTabIndicator`, a pill inset 8 dp
  top and bottom (about 30 dp tall), so it hugs the label on a phone.
- **Tournaments:** the list, then one tournament with Matches, Bracket (when it
  has knockout games), Table (not for a cup), Prizes, Batting, Bowling, MVP and
  Boundaries tabs. Prizes (`PrizesTab`) shows the prizes (the first, the
  winner's, with a gold trophy), rules and notes, and the entry fee with each
  team's payment ("Paid", "Rs 1,000 of Rs 2,500", "Not paid") and the total
  collected, marked "Only on this phone. Never published."; tapping a team
  records what it has paid in total (or Paid in full / Not paid). "Edit prizes,
  fee and rules" opens Tournament details (`TournamentDetailsScreen`), which
  starts with Winner and Runner-up ready to fill in and leaves out a prize with
  nothing to win. The champions banner adds "Wins" and the first prize. The Matches tab offers the next games in one tap ("Set up the
  quarter-finals", "Set up Semi-final 1: A v B") and flags knockout games that a
  changed result has made wrong. Bracket shows every knockout game round by
  round: known teams with badges, unknown ones as "Winner of Quarter-final 2",
  the winner ticked (a trophy in the final, which has a gold edge), "bye" for a
  cup team drawn past round one, and a game ready to add as "Ready: set up on
  Matches". A game already set up opens like it does on Matches.
- **New tournament:** name, venue, teams, overs, optional dates, then Format:
  League (two groups, home and away, and Knockouts as chips: None, Final, Semis,
  Quarters, each offered once there are enough teams) or Knockout cup (the draw
  is the order teams were ticked, previewed as first-round games and byes, with
  Shuffle draw).
- **Tournament details:** prizes, entry fee per team and rules, saved together.
- **Teams and Team edit:** squads, roles, captain, vice-captain, keeper.
- **Backup:** create a backup file, or restore from one.
- **Watch tournament:** someone else's published tournament, read-only and
  live: `TournamentView` with an organiser, so "Organised by X", no set-up
  button, corrections, long press or edit, "Not started" instead of "Tap to
  start", played matches opening in Watch match, and Prizes without payments.
  Opened from Everyone > Cups or "Open the cup" on a public upcoming fixture.
- **Watch match:** someone else's published match, read-only and live. Same
  frame as scoring (`MatchTabsView`), with the score, this over and the crease on
  the Live tab, who scores it, and Share; no pad, undo or scoring menu. A match
  that is unpublished, or that this app cannot read, gets a plain message.

### Design system
- Light, dark, or follow the phone, chosen in Settings and stored as
  `bnp_scorer.themeMode` (`AppSettings`, `themeModeProvider`).
- **Brand:**
  - night `#081008`, with the hero gradient `#1F3F17` to `#0D1A0B`. Hero cards
    (score, champions, leaders, share card) stay dark in both themes, like a
    floodlit scoreboard;
  - the BitsNPixs green as the accent and the fill of primary buttons, always
    with night text: `#7DC43A` (`AppColors.neon`, the name kept from the
    earlier mint), a shade brighter than the logo's `#6FAE29`
    (`AppColors.brandGreen`) so it carries on night;
  - deep brand green `#3F7A14` (`AppColors.turf`) as `colorScheme.primary` in
    the light theme, for text and icons on light surfaces, where the accent is
    too faint;
  - cards have a hairline edge (`cardShape`) for a glassy look in the dark.
- **Outcome colours** (the same in both themes):
  - four: amber `#FFB21E`;
  - six: violet `#7C4DFF`;
  - wicket: `#FF4D5E`;
  - extras: blue `#1C72D8`, so extras never read as the green of runs;
  - dot: `#9AA3B5`;
  - live: `#FF3B5C`.
- **Type:** Inter for UI. Barlow Condensed, the tall scoreboard face, for
  headings and for numbers with tabular figures, through `scoreStyle()` and
  `AppFonts.display`. Both ship in `app/assets/google_fonts/` and are never
  downloaded (`AppFonts.useBundledFonts()`); their OFL licences show in
  Settings > Credits.
- **Motion** (`ui/motion.dart`), skipped when the phone asks for reduced motion:
  - list cards fade and lift in, staggered for the first eight (`EntranceFade`);
  - trophies spring in (`PopIn`);
  - screens rise and fade in on Android;
  - charts grow their bars and draw the worm when opened.
- **Interaction:**
  - 64 px pad keys with a press-scale animation and haptics. 4, 6 and OUT have
    a gradient and a glow;
  - score changes animate;
  - the next action is always shown in the bottom panel, so scorers never
    hunt for a menu.

## 3. Tests
- **Engine** (`dart test`, 146 tests):
  - `engine_test`: toss, phases, runs and strike, extras, wickets, retirements,
    bowling, innings and result, event log, `allowedDismissals`, `formatOvers`;
  - `stats_test`: batting, bowling, fielding, teams, no result, overs, MVP;
  - `tournament_test`: fixtures, formats, knockout cups and quarter-finals, prizes and payments, scheduling, progress, tied and abandoned
    knockouts, corrected results, storage;
  - `no_result_test`: abandoning a match and shot direction.
- **App** (`flutter test`, 161 tests):
  - data: `local_match_repository_test`, `team_repository_test`, `backup_test`,
    `demo_data_test`;
  - state: `live_match_test`;
  - flows, mostly at 360 dp: `scoring_flow_test`, `new_match_saved_teams_test`,
    `team_edit_test`, `tournament_screens_test`, `stats_screen_test`,
    `overs_timeline_test`, `match_charts_test`, `wagon_wheel_test`,
    `share_scorecard_test`.
- `test/fakes.dart`: in-memory match, team and tournament repositories (with
  `failSaves`) and `sampleRecord()` (team "a": Asha, Arun, Anil, Abdul; team "b": Bilal,
  Bharat, Bose, Bala; ids `a1…a4` and `b1…b4`; team "a" bats first).
