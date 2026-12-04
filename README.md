# BNP Scorer

By BitsNPixs Technologies Private Limited (BNP, https://bitsnpixs.com/).

Ball-by-ball cricket scoring for local matches, for Android and iOS (Flutter).
Offline-first: scoring works with no network and every match is stored on the device.

> Status: **v0.1, builds and runs on Android, debug and release.** Release
> builds are debug-signed until an upload key is set up ("Release signing").
> iOS builds and runs in the Simulator and on the owner's iPhone (Personal
> Team build), with the cloud, the contact picker, invite links and the BNP
> Scorer icon (2026-12-01); no push on iOS until the APNs key.
> Run the checks in "Verify" below before building on it.

## Documentation
| File | For |
| --- | --- |
| [AGENTS.md](AGENTS.md) | **Start here** (people and coding agents): rules, current status, reuse map, gotchas |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Product context, stack decisions, next phases, open issues |
| [docs/diagrams/system.svg](docs/diagrams/system.svg) | The whole system on one page: app, Firebase, Cloud Run, website, Cloudflare |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Engine, events, rules implemented, app state, screens, design system, tests |
| [CHANGELOG.md](CHANGELOG.md) | What changed |
| [CLAUDE.md](CLAUDE.md) | Imports AGENTS.md for Claude Code |

## What's in v0.1

- **Match setup** in one screen: team names, players (type names or "Fill to 11"),
  overs (presets or stepper), toss, venue, and house rules (wide/no-ball run,
  free hit, last man stands, max overs per bowler, shot direction).
- **Look:** a night pitch in the BitsNPixs green, with light and dark themes. Pick
  Same as phone, Light or Dark in Settings (the gear at the top of Matches). A bottom bar holds Matches,
  Tournaments, Stats and Teams, with a big "+" that starts a match or a tournament from anywhere.
- **Teams:** edit a squad from the Teams tab: rename players, set roles, and
  mark the captain, vice-captain and wicket-keeper. Scorecards show (c) and (wk).
- **Paste a list:** on New match and on a team's page, "Paste a list" takes a
  squad as it arrives on WhatsApp, one name per line. Numbering, bullets and
  emoji are skipped; on a team's page, (c), (vc), (wk) and roles such as
  (bowler) set the captain, vice-captain, keeper and role. A list already
  copied is pasted in when the sheet opens, and every name can be taken off
  before adding. In a numbered list, an unnumbered line such as the team name
  starts taken off, with a tap to bring it back.
- **Import teams from a sheet:** the button at the top of the Teams tab reads a
  CSV file saved from Excel (File > Save As > CSV UTF-8) or Google Sheets (File
  > Download > CSV). Either one column per team with its name on top, or
  columns headed Team and Player, with an optional Role column (Captain, WK,
  Bowler). A team with a saved team's name adds its new players to that squad.
  A preview shows each team before anything is saved. Real .xlsx files are not
  read: the app says how to save one as CSV. The import button first shows the
  format and offers "Share the template", which sends a ready CSV to WhatsApp,
  email or Drive to fill in.
- **Saved teams:** a team is remembered when its first match starts, then
  "Saved teams" fills in its name and players next time. With more than 11 in
  the squad the rest sit out, and one tap swaps a player in.
- **Tournaments:** pick saved teams and get a full fixture list. Choose one league
  or two groups, once or home and away, with no knockouts, a final, or semi-finals
  and a final. Tied knockout games go to a Super Over. Pick a start date to date
  every fixture, and long-press a fixture to move it. Each tournament has its own
  points tables, batting, bowling and boundary leaderboards, and champion.
- **Home filter:** chips narrow the match list to a tournament or to friendlies.
- **Overs:** every scorecard lists each over, newest first: the score it ended on,
  who bowled to whom, and every ball.
- **Charts:** every scorecard has runs per over (Manhattan) and the run race (worm),
  with wickets marked. Tap or drag to read an over. Turn on "Record shot direction"
  in the house rules to add a wagon wheel, by innings or batter.
- **Backup:** save everything to one file from Settings, and restore it on
  this or another phone. Restoring only adds what is missing.
- **Share:** send any scorecard to WhatsApp or anywhere else as a branded picture
  with a caption.
- **Report a problem:** Settings sends a short report with recent error details
  to any app. Errors are kept on the phone and nothing is sent by itself.
- **Awards:** Player of the Match on every result, MVP rankings, and Player of the
  Tournament for each champion.
- **Stats:** team table with points, net run rate and form, batting, bowling, MVP
  and boundary leaderboards, and a full profile for each team and player. Worked
  out from finished matches, so they always agree with the scorecards.
- **Live scoring:**
  - one-tap 0–4 and 6, wides, no-balls (bat runs or byes), byes and leg byes;
  - wickets: only legal dismissal types are offered, including on free hits;
  - run outs at either end with runs completed, plus the fielder or keeper;
  - undo, swap strike, mid-over bowler change, retire hurt or out, end innings,
    abandon the match with no result.
- **Guided flow**: the bottom panel always shows the next thing to do
  (openers → bowler → score → new batter → next over → innings break → result).
- **Scorecard**: tabs on the match screen, a tap away while scoring: batting,
  extras, total, yet to bat, fall of wickets and bowling for each innings, plus
  Overs and Charts. A finished match opens on its result, with the stars of the
  match and shortcuts into each tab. Share is in the top bar.
- **Home**: match list with live/result status, filter chips, long-press to delete,
  and shortcuts to Tournaments, Stats, Teams and Backup.

```
packages/cricket_engine/   Pure Dart scoring engine (no Flutter) + rules test suite
packages/match_view/       Pure Dart wording and the match JSON the API and website use
cloud/api/                 Dart server for Cloud Run (a trial so far)
app/                       Flutter app (package bnp_scorer)
docs/                      Architecture and roadmap
```

## Setup

1. Install Flutter (stable, 3.32 or newer) and run `flutter doctor`.
2. `app/android` and `app/ios` are in the repo (iOS generated on 2026-11-26
   with `flutter create . --org com.bitsnpixs --project-name bnp_scorer
   --platforms ios`; if you ever regenerate, delete the counter-app
   `test/widget_test.dart` it adds).

   App IDs: Android `com.bitsnpixs.bnp_scorer`, iOS `com.bitsnpixs.bnpscorer`
   (iOS bundle IDs cannot contain underscores; owner's choice, 2026-11-26).
   The name under the icon is **BNP Scorer** on both
   (`android:label` in `AndroidManifest.xml`, `CFBundleDisplayName` in
   `ios/Runner/Info.plist`).

   **iOS on a Mac:** Xcode with an iOS Simulator runtime
   (`xcodebuild -downloadPlatform iOS`) and CocoaPods (`brew install
   cocoapods`). Plugins come in through Swift Package Manager (there is no
   Podfile); the first build fetches the Firebase and Google Sign-In
   packages. Minimum iOS is 15. Sign-in and the cloud need
   `GoogleService-Info.plist` (see "Cloud"); without it iOS builds run
   phone-only, like Android builds without `google-services.json`.

   ```sh
   cd app
   flutter build ios --simulator --debug
   ```

   (In Xcode 27 the simulator window is in DeviceHub, inside Xcode.app.)

   **iOS on a phone:** add an Apple ID in Xcode > Settings > Accounts (a
   free Personal Team works: the app stops opening after 7 days), connect
   the iPhone, tap Trust, and turn on Settings > Privacy & Security >
   Developer Mode. Put the team in `app/ios/Flutter/Signing.xcconfig`
   (gitignored, so a personal team never reaches this public repo; the
   Debug and Release configs include it when it exists):

   ```
   DEVELOPMENT_TEAM = <team id>
   CODE_SIGN_STYLE = Automatic
   ```

   The first time, let Xcode make the certificate and profile, then build
   and install a release (a debug build opens only from the Mac):

   ```sh
   cd app/ios && xcodebuild -workspace Runner.xcworkspace -scheme Runner \
     -configuration Release -destination id=<iPhone UDID> \
     -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
   cd .. && flutter build ios --release
   xcrun devicectl device install app --device <iPhone UDID> build/ios/iphoneos/Runner.app
   ```

   On the phone, allow the developer once under Settings > General > VPN &
   Device Management. `xcrun devicectl list devices` shows the UDID.
3. Run on a device or emulator: `flutter run`.

## Demo data

Build with `--dart-define=BNP_DEMO=true` to fill the app with sample data:

- the four full squads, in Saved teams;
- five finished tournaments: BNP Cup, Pongal Trophy (every format at once, with a
  tied final and a Super Over), Monsoon League, Summer Shield and Winter Bash;
- a friendly left in progress, so scoring can be shown straight away;
- an Exhibition match with a wagon wheel.

All performances are simulated through the scoring engine, so they are invented
even though the squad names are real.

```sh
cd app
flutter build apk --debug --dart-define=BNP_DEMO=true
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

Use `adb install -r` to keep what is already saved on the phone. Demo matches
are added at launch only if missing, so a match scored in a demo is kept and a
deleted one comes back on the next launch. Teams and tournaments work the same
way. Normal builds contain no demo data, but anything already stored on a phone
stays there.

## Verify

Run these in order and fix anything that fails before committing:

```sh
cd packages/cricket_engine
dart pub get
dart analyze
dart test

cd ../match_view
dart pub get
dart analyze
dart test

cd ../../app
flutter pub get
flutter analyze
flutter test
flutter build apk --debug      # and `flutter build ios --no-codesign` on a Mac
```

## Release signing

Release builds are signed with the key named in `app/android/key.properties`.
Without that file they fall back to the debug key: fine for a phone, refused
by the Play Store. The file and any `*.jks` are gitignored.

Create the upload key once (free; `keytool` comes with the JDK). Keep it
outside the repo:

```sh
keytool -genkeypair -v -keystore C:/Users/<you>/bnp-upload-keystore.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Then write `app/android/key.properties`:

```properties
storePassword=<the keystore password>
keyPassword=<the key password>
keyAlias=upload
storeFile=C:/Users/<you>/bnp-upload-keystore.jks
```

**Back up the `.jks` file and both passwords in two places** (for example a
password manager and a USB drive). If you lose the key you cannot update the
app. With Play App Signing, Google holds the app signing key and this one
only uploads, so a lost upload key can be reset through Play support.

Build for the Play Store with `flutter build appbundle --release`. Phones that
have a debug-signed build must uninstall it before installing a release-signed
one (Android refuses an update signed with a different key), which deletes
their data, so back up first.

## Cloud

Signed-in scorers publish their matches to Firebase (project `bnp-scorer`) so
everyone can follow them. Design and decisions: docs/ROADMAP.md "Cloud: shared
matches"; registered players: docs/PLAYER_PROFILES.md.

- **Config:** `app/android/app/google-services.json`, downloaded from the Firebase
  console (Project settings > Your apps > BNP Scorer). It is gitignored. Without
  it the app still builds and runs on the phone only, with no sign-in.
- **iOS config:** `app/ios/Runner/GoogleService-Info.plist`, from the iOS app
  `com.bitsnpixs.bnpscorer` on the same console page (registered 2026-11-26).
  Also gitignored. The Runner build step "Copy Firebase Config" copies it into
  the app when present and adds the two URL schemes it implies (the reversed
  client id for Google sign-in, the encoded app id for phone sign-in's
  reCAPTCHA) to the built Info.plist, so no Firebase ids are committed. Without
  APNs (it needs the paid Apple account) phone sign-in shows a reCAPTCHA page
  before the SMS.
- **Sign-in fingerprints:** Google sign-in only works in builds signed with a key
  whose SHA-1 and SHA-256 are listed on that console page: the debug key, the
  upload key, and later the Play app-signing key. Read them with
  `keytool -list -v -keystore <file>`, or from an APK with
  `apksigner verify --print-certs`.
- **Security rules:** `firestore.rules` in the repo root. After changing it, paste
  it into Firestore Database > Rules and Publish. Anyone may read matches,
  tournaments and schedules; only each one's owner may write it, and a
  tournament carrying `paid` is refused.
- **Phone numbers (beta.7 on):** confirming a number uses Firebase phone auth,
  which needs the **Blaze** plan (about $0.07 an SMS in India after 10 free a
  day). In the console: upgrade with a budget alert; Authentication > Sign-in
  method > Phone, on; Settings > SMS region policy, allow India (stops SMS
  fraud; it blocks test numbers too, so also allow the United States while
  testing with +1 650-555 numbers, and keep real numbers off the test list); add test numbers under Phone numbers for testing (fictional, such
  as +1 650-555-3434, each with a six-digit code like 123456; no SMS is sent and
  nothing is billed); and enable the Play Integrity API on the Google Cloud
  project, or users see a reCAPTCHA page in the browser first (it proves the
  request comes from the real app, so nobody can use the project to send SMS;
  sideloaded betas may get the page anyway). The same SHA-1 and SHA-256 fingerprints as sign-in apply.
  In the Rules Playground, check that `hashing.sha256(...).toHexString().lower()`
  gives the same lowercase hex as `phoneHash` in the app (the test number's
  hash is in `test/phone_numbers_test.dart`).
- **Privacy:** a cloud build uses the internet and publishes match content,
  including player names and the scorer's Google name (never the email,
  `publicScorerName`). `site/privacy.html` says so; update it before a build
  that publishes anything new reaches testers.
- **Play Data safety answers** (for the cloud build): data is collected, all of
  it optional (only when signed in), encrypted in transit, and deletable in
  the app (Settings › My account › Delete my account, which keeps published
  matches without the name) or on request (an account made with a mobile number has no email: its name is
  the one typed). Photos and videos > Photos: only a profile photo the
  player chooses to add (app functionality; shown publicly on their profile).
  Collected: Personal info > Name, Email address, User IDs and Phone
  number (account management and app functionality; the name is shown publicly
  as "Scored by" and on the player profile, the number never is; numbers
  captains type or pick from contacts for other players are sent only as a
  SHA-256 hash to find or create their profile; the contact picker hands over
  one tapped contact, with no contacts permission, so Contacts stay "not
  collected"); App activity > Other
  user-generated content (published matches, tournaments, scheduled matches
  and the signed-in scorer's teams unless hidden from search, including
  player names and a team's town; grounds added to the Pavilion with their
  photos, and a booking WhatsApp number only when the owner ticks to show
  it; academies and box cricket or nets added to the Pavilion with their
  photos, and a WhatsApp number only when the owner ticks to show it;
  scorer and umpire listings in the Pavilion (name, profile photo,
  town, places, charge, note, matches an umpire hid, and a WhatsApp number
  only when they tick to show it); umpire names on published matches, with
  a listed umpire's account id; reports about listings; app functionality).
  Hat-trick gifts: Personal info > Address (and the Name and Phone number
  above) when a winner claims a gift: optional, user-initiated, seen only by
  BNP's admins, used only to send the gift (app functionality), deleted once
  it is sent or with the account; the winner's name, team and gift are shown
  publicly in the Hall of fame. Entry fee payments are
  not collected: they stay on the phone. Not collected: location, contacts, photos, files, crash logs
  or diagnostics (problem reports are sent by the user through the share sheet),
  device ids. Not shared with third parties; Firebase is a processor. No ads.

## Push (Firebase Functions)

Live updates (docs/ROADMAP.md "Notifications") are sent by Cloud Functions in
`cloud/functions` (TypeScript, Node 22, region `asia-south1`) when Firestore
changes. The app registers a signed-in phone in `pushDevices/{installId}`
(token, owner, platform, the kinds chosen in Settings > Reminders and alerts); no
token is made until a kind is turned on, and signing out deletes it first.
Android only until iOS has an APNs key (the paid Apple developer account,
uploaded under Firebase > Project settings > Cloud Messaging).

```sh
brew install firebase-cli && firebase login     # once, as the project owner
cd cloud/functions && npm ci && npx tsc --noEmit && npx vitest run
cd ../.. && firebase deploy --only functions     # needs the Blaze plan
firebase deploy --only firestore:indexes         # after firestore.indexes.json changes
```

The first deploy (2026-11-26) turned on the Google Cloud services Functions
need; the Eventarc permission takes a few minutes, so a first deploy can fail
once and pass on a retry. Old build images are deleted after a day
(`firebase functions:artifacts:setpolicy --location asia-south1`), so they
never build up a storage bill. `firebase login` stores the sign-in for the
Mac user; run it in Terminal, not through an agent.

- `pushTest` answers Settings > Reminders and alerts > Send me a test notification: the app sets
  `testRequestedAt` on its device document and the Function pushes back.
- `matchHighlight` sends a match's `highlight` (written by the scorer's app
  with the ball that made it: `momentOf` in the engine, worded by
  `matchHighlight` in `ui/format.dart`) once per `seq` to devices whose
  `follows` holds the match. It runs on every match write and stops at the
  first check when there is nothing new. A `result` in a tournament match
  also goes to both teams (kind `cup`), found through the cup's `matchIds`,
  leaving out phones that already heard it as followers.
- `matchStarted` tells the players picked for a newly published match
  "You're playing" and the rest of each published squad (with its captain)
  that their team is playing (kind `team`); the result then reaches the same
  people through `matchHighlight`. Rules in `src/playing.ts`: only a match
  made in the last six hours and not over (`startDue`), once per match and
  at most `startsPerDay` (20) a day per scorer (`claimStart`, kept in the
  server-only `matchNotices/{matchId}`), never to a player who took the
  match off their profile (`hiddenMatchIds` on `players/{id}`). A result is
  heard once per phone across followers, players and cup teams
  (`sendToAudiences` in `push.ts`).
- `teamJoinRequest` tells a team's captain (kind `team`) when someone asks
  to join; `teamPlayersAdded` tells players who claimed their profile that
  they are in, when a published team gains them (never on a team's first
  publish, so signing in does not tell a whole squad).
- `scheduleWritten` tells both squads of a friendly set for later
  (`schedules/{id}`) when it is set or moved to another time (kind `team`,
  a tap opens `schedule:<id>`), once per time it is set for, through the
  same `matchNotices` log and daily limit as `matchStarted`.
- `teamLeft` runs when a player leaves a team (`teams/{id}/leaves/{playerId}`,
  written by the player under the rules): it takes them off the published
  squad and tells the captain. The captain's phone owns the squad and writes
  the whole team on every save, so the record stays until that phone has
  dropped the player (`TeamSharing.applyLeaves`); until then
  `teamPlayersAdded` takes a leaver off again after a stale save
  (`withoutLeavers` in `src/activity.ts`). A team keeps two players.
- `cupFixtures` tells both teams' players and captains (kind `cup`) when a
  fixture's day or time is set or moved, in India time.
- The logic is in `src/push.ts` and `src/activity.ts`, tested with fakes;
  `src/adapters.ts` is the only Firestore and Cloud Messaging code.
- `push.ts` holds the sending rules (who wants which kind, batches of 500,
  removing devices whose token is gone), tested with fakes; `adapters.ts`
  connects them to Firestore and Cloud Messaging.
- The rules for `pushDevices` are in `firestore.rules`: paste them into the
  console as before (`firebase deploy --only firestore:rules` does the same,
  but replaces whatever is in the console).
- Play Data safety: Device or other IDs (the push token), collected for app
  functionality, optional, deleted when updates are turned off.
- **BNP Scorer news** (hat-trick heroes) needs no account: the app joins the
  FCM topic `announcements` (`PushRegistration.newsTopic`); on for phones
  that already allow notifications, offered once to the rest, a switch in
  Settings › Reminders and alerts. The token is kept while news is on, even
  after signing out or turning every other alert off. The awardWritten
  Function sends to the topic once, when an admin approves a gift.

## API server (Cloud Run)

`cloud/api` is a Dart server on Cloud Run (asia-south1). Firestore calls it
whenever a match is saved; it replays the match with `cricket_engine` and
stores ready-to-read copies: `matchCards/{id}` for lists,
`matchViews/{id}` for a match page and, once the match is finished,
`matchLines/{id}`, each player's line in it, which the app adds up into
careers (shapes: docs/ARCHITECTURE.md "Match views"). The website and the
API read the first two, never the balls. After a deploy that adds or
changes a copy, `sh cloud/api/rebuild.sh` stores it for every match
already published.

It is called for every save of a tournament too, and stores
`tournamentCards/{id}` for lists and `tournamentViews/{id}` for a
tournament's page: its fixtures, tables, bracket, prizes and stats, worked
out from the tournament and its published matches (shapes:
docs/ARCHITECTURE.md "Tournament views"). A match starting, ending or
changing its result brings its tournament's copies up to date; the balls
in between do not. `rebuild.sh` stores these again as well.

```sh
cd cloud/api && dart pub get && dart analyze && dart test
sh cloud/api/deploy.sh     # build in Cloud Build, deploy, make sure the trigger exists
sh cloud/api/rebuild.sh    # store every match again: after the first deploy,
                           # and after a change to what a view holds
```

Deploying needs the Google Cloud CLI (`brew install --cask gcloud-cli`,
then `gcloud auth login`) and the Firebase CLI. One image runs as two
services, chosen by `ROLE`:

- `bnp-api-projector` (`ROLE=projector`) is private: only the triggers
  `bnp-api-projector-matches` and `bnp-api-projector-tournaments` and the
  owner may call it. It runs as the
  service account `bnp-api`, which holds Firestore access and nothing else.
- `bnp-api` (`ROLE=api`) is the public, read-only API, at
  `https://bnp-api-482745302753.asia-south1.run.app`. It runs as
  `bnp-api-reader`, which can read Firestore and cannot write, so the
  internet never reaches anything that writes.

```
GET /v1/matches?state=live|stopped|finished&limit=20&before=<next>
    {"matches": [card, …], "next": cursor or null}   newest save first
GET /v1/matches/{id}
    the match's full view, or 404
GET /v1/tournaments?stage=upcoming|underway|finished&limit=20&before=<next>
    {"tournaments": [card, …], "next": cursor or null}   newest change first (kept 30 s)
GET /v1/tournaments/{id}
    the tournament's full view, or 404 (kept 30 s); a fixture marked "live"
    has its score at /v1/matches/{matchId}
GET /v1/hall-of-fame
    {"entries": [entry, …]}   approved hat-trick gifts, newest first (kept 60 s)
```

Every card and view carries `state`, worked out as it is sent: `live`,
`finished`, or `stopped` for a match that is not finished and has not been
saved for six hours (its scorer left without ending it; one more ball makes
it live again). `stage` still says where the scorer left it.

Any site may call it (CORS `*`). An answer is reused for 5 seconds (5
minutes for a finished match), in the server and by `Cache-Control`, so a
crowd on one match costs one Firestore read per 5 seconds. The `state`
filter needs the index in `firestore.indexes.json`, which `deploy.sh`
deploys. Paths and field names are a contract: add, never rename. The rules for the two collections (public read, no client writes) are
in `firestore.rules`; paste them before the website reads the copies.
Logs: `gcloud run services logs read bnp-api-projector --region asia-south1`.

**Hat-trick awards** (docs/ROADMAP.md "Hat-trick rewards"). The projector
also lists each match's hat-tricks in `awards/{id}` for BNP to review
before giving a gift: what happened, the scorer, and checks (finished,
overs, players per side, umpires, whether the player confirmed their
number). It is off until a start date is set; only matches created on or
after it count:

```sh
AWARDS_FROM=2026-12-15 sh cloud/api/deploy.sh   # midnight in India; later deploys keep it
gcloud run services update bnp-api-projector --region asia-south1 \
  --update-env-vars AWARDS_FROM=2026-12-15     # or set it without a build
sh cloud/api/rebuild.sh                          # then pick up matches already published
```

A bad value stops the service starting (its log says why). The server
creates an award as `pending` and never touches the review fields
(`status`, `gift`, `reviewedBy`, `reviewedAt`, `giftSent`, `note`) again;
an undo deletes an unreviewed award and marks a reviewed one `withdrawn`.
No app can read or write `awards` (the rules' closing catch-all); the
admin page (step 3) will open it to admins. Field names are a storage
format: add, never rename.

## Admin site (Cloudflare Worker behind Access)

`cloud/admin-worker` is BNP's private admin site, on **BitsNPixs's
Cloudflare account** (pinned by `account_id` in its `wrangler.jsonc`), at
`https://bnp-admin.bitsnpixs.workers.dev`. It is never linked from the public
site. Two locks, both needed:

1. **Cloudflare Access** answers first. Zero Trust team
   `empty-rain-da7b.cloudflareaccess.com`; login method **One-time PIN**
   (a code by email); the Worker's Access is set to **All traffic** (not
   "Previews only") with the reusable policy **BNP admins**: Include →
   **Emails** → each admin's exact address. ("Email domain" / "Emails
   ending in" take a domain; never put `gmail.com` there.)
2. **The Worker** verifies the token Access signs for each request
   (`Cf-Access-Jwt-Assertion`: Cloudflare's key, issuer `ACCESS_TEAM_DOMAIN`,
   audience `ACCESS_AUD`, not expired), then that the email is in the
   `ADMIN_EMAILS` secret. Anything else gets the same plain 404. Settings:
   `ACCESS_TEAM_DOMAIN` and `ACCESS_AUD` in `wrangler.jsonc` (not secrets;
   the AUD tag is under Zero Trust › Access controls › Applications ›
   bnp-admin); `ADMIN_EMAILS` with `npx wrangler secret put ADMIN_EMAILS`
   from `cloud/admin-worker` (comma separated; never in the repo).

**The console** (`static/`: `console.html`, `console.css`, `console.mjs`,
and `review.mjs`, its tested logic; bundled as text by the Worker's Text
rule) lists hat-trick awards in tabs (To review, Approved, Rejected,
Withdrawn) with their trust checks, and reviews them. After the door, an
admin signs in to Firebase with Google once per device; Firestore lets only
accounts with the **`admin` custom claim** read `awards` and their
`history`, and Approve / Reject / Gift sent go through the callable
Function **`reviewAward`** (`cloud/functions/src/review.ts`), which checks
the claim, that the match is finished (from `matchViews`), that the move is
allowed, and adds a history entry. No browser writes awards.

**Reports** (the console's second section) lists what players reported
from the Pavilion ("Something wrong? Report it"), one card per listing, in
tabs Open / Dismissed / Taken down, with the listing's details and photos.
Admins read `reports`; **Dismiss** (keeps the listing) and **Take down**
(deletes `grounds`, `scorers`, `umpires`, `academies` or `boxes`/{id}) go
through the callable Function **`reviewReport`**
(`cloud/functions/src/reports.ts`), which closes every open report on that
listing with who decided and an optional note. Nobody is told. A taken-down
listing's photos stay in the photos bucket, no longer linked.

Adding an admin, three places: their address in the **BNP admins** policy
and in `ADMIN_EMAILS`, and the claim:

```sh
cd cloud/functions
gcloud auth application-default login      # once, as a project owner
node scripts/admin.mjs grant someone@example.com   # or: revoke, list
```

They sign out and in on the admin site to pick it up. Deploy: `cd cloud/admin-worker && npm ci && npx tsc
--noEmit && npx vitest run && npx wrangler deploy` (wrangler signed in to
the BitsNPixs account). Deploys keep Access. The Firebase web app "BNP
Admin" and the site's address in Firebase Auth's authorized domains let
admins sign in to Firebase there. The refusal reason is in the Worker's log
only: `npx wrangler tail bnp-admin`.

## Photos (Cloudflare R2)

Player photos (and, next, team logos) live in the R2 bucket `bnp-photos`
behind the Worker in `cloud/photos-worker`, which checks each upload's
Firebase sign-in token. The app never holds R2 keys. Both are still on the
owner's personal Cloudflare account (`quikfly-api`), pinned there by
`account_id` so a deploy signed in to BitsNPixs's account fails instead of
creating a stray copy; moving them to BitsNPixs is planned.

1. In the Cloudflare dashboard, enable R2 (a payment method is asked for;
   the free tier is 10 GB with free downloads).
2. From `cloud/photos-worker`: `npm ci`, `npx wrangler login`, then
   `npx wrangler r2 bucket create bnp-photos` and `npx wrangler deploy`.
   Wrangler prints the Worker's address (`https://bnp-photos.<account>.workers.dev`).
3. The app's default address is the live Worker,
   `https://bnp-photos.quikfly-api.workers.dev` (deployed 2026-11-21 to the
   owner's Cloudflare account); `--dart-define=BNP_PHOTOS_URL=<address>`
   points a build elsewhere, and an empty value turns photos off. Paste the
   updated `firestore.rules` (it checks photo and logo addresses).
4. Later, a custom domain on Cloudflare in front of the Worker is better
   than `workers.dev` for real traffic.

Tests: `npx tsc --noEmit && npx vitest run`. On Windows run them from an
uppercase `D:` path (PowerShell `Set-Location D:\...`): with a lowercase
drive letter Vitest loads twice and fails before any test runs.

## Beta builds

Testers get the APK from the website's download button (a GitHub Release) or
directly over WhatsApp or Google Drive. It costs nothing,
and updates install over the top as long as every build is signed with the same
upload key ("Release signing").

1. Bump `version:` in `app/pubspec.yaml` and `app/lib/data/app_info.dart` together,
   e.g. `0.9.0-beta.7+8` after beta.6 (build 7). The number after `+` must always go up.
2. Build and copy it out, on the Mac (from `app/`; since beta.9 releases are
   built there, with the upload key in `~/.bnp/` and `key.properties` naming
   it by full path):

   ```sh
   flutter build apk --release
   mkdir -p ../dist && cp build/app/outputs/flutter-apk/app-release.apk ../dist/bnp-scorer-0.9.0-beta.9.apk
   ```

   On Windows the same in PowerShell: `Copy-Item` to `..\dist\`.
   No `BNP_DEMO`, so testers start empty. No `--obfuscate` either, so the stack
   traces in Settings > Something's not working? stay readable. `dist/` is gitignored.
3. Check it is signed with the upload key, not the debug key:
   `apksigner verify --print-certs ../dist/bnp-scorer-0.9.0-beta.9.apk`
   (in the Android SDK's `build-tools`) must show `CN=Aswin Blix, OU=Mobile,
   O=Bits N Pixs` and SHA-256 `58405b24…f512`, never `CN=Android Debug`.
   The build only reads `keyAlias` spelled exactly so (beta.9 lost a build
   to `KeyAlias`).
4. Publish it as a GitHub Release, which the website's "Download for Android"
   button serves. Upload the APK under the fixed name `bnp-scorer.apk` and mark
   the release as latest, **not** pre-release: the button links to
   `releases/latest/download/bnp-scorer.apk`, which skips pre-releases.

   ```sh
   cp ../dist/bnp-scorer-0.9.0-beta.9.apk "$TMPDIR/bnp-scorer.apk"
   gh release create v0.9.0-beta.9 "$TMPDIR/bnp-scorer.apk" --target <full commit hash> \
     --title "BNP Scorer 0.9.0-beta.9" --notes-file ../docs/releases/0.9.0-beta.9.md --latest
   ```

   The repo is public, so a release is public at once: only publish a build
   whose privacy policy is already live.
5. Or send the file with the tester message below. In WhatsApp, attach it as a
   **Document**, so it arrives as a file.

Tester message (edit the version):

> BNP Scorer beta 0.9.0-beta.6 is attached. New: paste a team list straight
> from WhatsApp, or import all your teams from an Excel or Google Sheets file
> (template under Teams > import). To install: tap the file, allow
> "install unknown apps" for WhatsApp (or Files) when asked, then Install. Updates
> come the same way and keep your matches. Please back up from Settings now and
> then. If anything goes wrong, use Settings > Something's not working? and send it to me.
> Privacy: https://bitsnpixs.github.io/bnp-scorer/privacy.html

Someone who has a debug-signed build (the owner's phone, or an early demo
install) must back up, uninstall and then install the beta once. Android refuses
an update signed with a different key, and uninstalling deletes the data.

## Website and privacy policy

`site/` is a two-page website: a home page and the privacy policy the Play
Store listing links to. `.github/workflows/pages.yml` publishes only that folder
to GitHub Pages (free for this public repo) whenever `site/` changes on `main`:

- home: https://bitsnpixs.github.io/bnp-scorer/
- privacy policy: https://bitsnpixs.github.io/bnp-scorer/privacy.html

The home page lists every feature in the app: add each new one there (and to
its FAQ when it answers a common question) in the same change. It also offers
`site/teams-template.csv`, the CSV template for importing teams. The app shares
the same text (`teamsTemplateCsv`); tests check the two are identical and that
the template imports, so change both together.

The home page shows real screens of the app. To refresh them after a visible
change (from `app/`):

```sh
flutter test tool/generate_screenshots_test.dart   # PNGs into build/screenshots/
python tool/build_site_assets.py                    # WebP screens, web fonts, link preview
```

The first renders the screens with the demo data and the bundled fonts; the
second (needs `pip install pillow fonttools brotli`) writes `site/img/` and
`site/fonts/`. The same PNGs can go on the Play Store listing. The site's
favicon and header mark (`site/img/icon-64.png`), touch icon (`icon-512.png`)
and the logo on the link preview (`logo.png`) are the app logo, drawn by
`flutter test tool/generate_app_icon_test.dart` together with the Android
icon.

Update the policy, and its effective date, **before** releasing anything that
changes what the app stores or sends: an internet permission, accounts, live
scores or crash reporting. The pages use system fonts, so a visit loads nothing
from another server.

### Match pages

`site/matches.html` and `site/match.html?id=<match id>` show published
matches from the public API (README "API server"), laid out by
`site/matches.js` and `site/matches.css`. They need no build step. While a
match can still change, its page also listens to `matchViews/{id}` in
Firestore for instant updates, with Google's Firebase web library served
from `site/vendor/firebase` (its README says how to update it). Test
their logic with `node --test site_tests`. To look at them with live,
finished and stopped matches, write sample answers with
`dart run tool/sample_views.dart <folder>` in `packages/match_view` and
serve them in place of the API.

`site/tournaments.html` and `site/tournament.html?id=<tournament id>` do
the same for published tournaments (`/v1/tournaments`), laid out by
`site/tournaments.js` with the match pages' pieces (`BnpMatches.ui`), so
`matches.js` loads first. A tournament's page asks again every 30 s while
one of its matches is being played (reading that match's score from
`/v1/matches/{id}`), every 2 minutes otherwise, and not at all once the
cup is finished. The sample tool writes three cups too (`tournaments.json`,
`cup1.json` to `cup3.json`). The app links to a match's page from its
share sheet (`matchPageLink` in `ui/format.dart`); the address is a
contract with links already sent, so keep `match.html?id=` working.

## Fonts and offline first launch

Inter and Barlow Condensed ship inside the app (`app/assets/google_fonts/`, with
their OFL licences, shown in Settings > Credits). `AppFonts.useBundledFonts()`
in `main()` turns off downloading, so the app never needs the internet, even on
first launch. The files are the ones `google_fonts` would download, checked
against its SHA-256 hashes. A new weight or style needs its file added there
(named like `Inter-SemiBold.ttf`) and its weight to the lists in `AppFonts`.
`main()` loads every font before the first frame, waiting at most 3 seconds.
