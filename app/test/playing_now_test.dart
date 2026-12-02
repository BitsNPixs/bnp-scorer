import 'package:bnp_scorer/app.dart';
import 'package:bnp_scorer/data/accounts.dart';
import 'package:bnp_scorer/data/app_settings.dart';
import 'package:bnp_scorer/data/match_record.dart';
import 'package:bnp_scorer/data/pavilion_people.dart' show maxHiddenMatches;
import 'package:bnp_scorer/data/player_directory.dart';
import 'package:bnp_scorer/screens/new_match_screen.dart';
import 'package:bnp_scorer/screens/player_profile_screen.dart';
import 'package:bnp_scorer/screens/scoring_screen.dart';
import 'package:bnp_scorer/screens/watch_match_screen.dart';
import 'package:bnp_scorer/state/providers.dart';
import 'package:bnp_scorer/theme/app_theme.dart';
import 'package:bnp_scorer/ui/format.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';
import 'new_match_helpers.dart';

const _step = Duration(milliseconds: 400);
const _asha = Scorer(uid: 'u1', name: 'Asha Scorer');
const _phone = '+919876543210';

/// Arun, signed in with his number, who owns the profile of player a2.
const _arun = Scorer(uid: 'me', name: 'Arun', phone: _phone, hasGoogle: false);
final _at = DateTime.utc(2026, 12, 2, 10);

/// A match Asha scores that picked a2 (Arun) for Team a: [balls] off the
/// bat, saved just now unless [savedAgo] says how long ago.
MatchRecord _match({
  String id = 'pub1',
  List<int> balls = const [1, 4],
  Duration savedAgo = Duration.zero,
  bool finished = false,
}) {
  final record = sampleRecord(id: id, overs: 1, events: [
    OpenersSelected(id: 'o', at: _at, strikerId: 'a1', nonStrikerId: 'a2'),
    BowlerChanged(id: 'b', at: _at, bowlerId: 'b1'),
    for (final (i, runs) in balls.indexed)
      BallBowled(id: 'r$i', at: _at, runsOffBat: runs, boundary: runs == 4 || runs == 6),
    if (finished) MatchAbandoned(id: 'x', at: _at, reason: 'Rain'),
  ]);
  return MatchRecord(
    setup: record.setup,
    events: record.events,
    createdAt: _at,
    updatedAt: DateTime.now().subtract(savedAgo),
    publishedBy: 'u1',
  );
}

void main() {
  setUpAll(() => AppFonts.useGoogleFonts = false);

  late FakeCloudMatches cloud;
  late FakePlayerDirectory directory;
  late TextShares shares;
  late InMemoryMatchRepository local;
  late FakeCloudGrounds grounds;

  setUp(() {
    cloud = FakeCloudMatches();
    shares = TextShares();
    local = InMemoryMatchRepository();
    grounds = FakeCloudGrounds();
    directory = FakePlayerDirectory()
      ..players['a2'] = const PlayerProfile(id: 'a2', name: 'Arun', ownerUid: 'me')
      ..phones[_phone] = 'a2';
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.pump(_step);
    }
  }

  /// [home] at 360 dp (the whole app when null), signed in as [as].
  Future<void> pump(WidgetTester tester, {Widget? home, Scorer? as = _arun}) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appSettingsProvider.overrideWithValue(AppSettings(prefs)),
        matchRepositoryProvider.overrideWithValue(local),
        teamRepositoryProvider.overrideWithValue(InMemoryTeamRepository()),
        tournamentRepositoryProvider.overrideWithValue(InMemoryTournamentRepository()),
        cloudMatchesProvider.overrideWithValue(cloud),
        cloudGroundsProvider.overrideWithValue(grounds),
        playerDirectoryProvider.overrideWithValue(directory),
        accountsProvider.overrideWithValue(FakeAccounts(signedIn: as)),
        deviceFilesProvider.overrideWithValue(shares),
      ],
      child: home == null ? const BnpScorerApp() : MaterialApp(theme: AppTheme.dark(), home: home),
    ));
    await settle(tester);
  }

  final card = find.byKey(const ValueKey('playing:pub1'));

  group("the You're playing card on Matches", () {
    testWidgets('shows a live match that picked the signed-in player, at a size to read and tap', (tester) async {
      await cloud.publish(_match(), _asha);
      await pump(tester);
      expect(find.descendant(of: card, matching: find.text("YOU'RE PLAYING")), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('5/0')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('Yet to bat')), findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.textContaining("You're in the Ammapet Kings eleven · Asha Scorer is scoring")),
        findsOneWidget,
      );
      expect(tester.getSize(card).width, 360);
      final watch = tester.getSize(find.widgetWithText(FilledButton, 'Watch live'));
      final notMe = tester.getSize(find.widgetWithText(OutlinedButton, 'Not me'));
      expect(watch.height, greaterThanOrEqualTo(48));
      expect(notMe.height, greaterThanOrEqualTo(48));
      expect(watch.width, greaterThan(notMe.width), reason: 'watching is the main thing to do');
    });

    testWidgets('Watch live opens the match', (tester) async {
      await cloud.publish(_match(), _asha);
      await pump(tester);
      await tester.tap(find.text('Watch live'));
      await settle(tester);
      expect(find.byType(WatchMatchScreen), findsOneWidget);
    });

    testWidgets('appears when the match starts and goes when it ends', (tester) async {
      await pump(tester);
      expect(card, findsNothing);
      await cloud.publish(_match(), _asha);
      await settle(tester);
      expect(card, findsOneWidget);
      await cloud.publish(_match(finished: true), _asha);
      await settle(tester);
      expect(find.descendant(of: card, matching: find.text("YOU'RE PLAYING")), findsNothing);
    });

    testWidgets('not for a match left hours ago', (tester) async {
      await cloud.publish(_match(savedAgo: const Duration(hours: 7)), _asha);
      await pump(tester);
      expect(find.text("YOU'RE PLAYING"), findsNothing);
    });

    testWidgets('not for someone the match did not pick, or signed out', (tester) async {
      await cloud.publish(_match(), _asha);
      directory.players['zz'] = const PlayerProfile(id: 'zz', name: 'Zoya', ownerUid: 'z');
      directory.phones['+919000000001'] = 'zz';
      await pump(tester, as: const Scorer(uid: 'z', name: 'Zoya', phone: '+919000000001', hasGoogle: false));
      expect(find.text("YOU'RE PLAYING"), findsNothing);
      await pump(tester, as: null);
      expect(find.text("YOU'RE PLAYING"), findsNothing);
    });

    testWidgets('not for the match you are scoring yourself', (tester) async {
      await cloud.publish(_match(), _arun);
      await pump(tester);
      expect(find.text("YOU'RE PLAYING"), findsNothing);
    });
  });

  group('Not me', () {
    testWidgets('takes the match off the profile, and the card goes', (tester) async {
      await cloud.publish(_match(), _asha);
      await pump(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Not me'));
      await settle(tester);
      expect(find.text('Not you in this match?'), findsOneWidget);
      expect(find.textContaining('Asha Scorer picked you for Ammapet Kings.'), findsOneWidget);
      expect(find.text('The scorecard stays as the scorer wrote it'), findsOneWidget);
      await tester.tap(find.text('Take it off my profile'));
      await settle(tester);
      expect(directory.players['a2']!.hiddenMatchIds, ['pub1']);
      expect(find.text('Taken off your profile.'), findsOneWidget);
      expect(find.text("YOU'RE PLAYING"), findsNothing);
      expect(cloud.published['pub1']!.setup.teamA.players.map((p) => p.id), contains('a2'),
          reason: 'the scorecard is the scorer\'s');
    });

    testWidgets('"I\'m playing, keep it" changes nothing', (tester) async {
      await cloud.publish(_match(), _asha);
      await pump(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Not me'));
      await settle(tester);
      await tester.tap(find.text("I'm playing, keep it"));
      await settle(tester);
      expect(directory.players['a2']!.hiddenMatchIds, isEmpty);
      expect(card, findsOneWidget);
    });

    testWidgets('on the watched match: Not me for the player, then Put back', (tester) async {
      await cloud.publish(_match(), _asha);
      await pump(tester, home: const WatchMatchScreen(matchId: 'pub1'));
      await tester.tap(find.widgetWithText(TextButton, 'Not me'));
      await settle(tester);
      await tester.tap(find.text('Take it off my profile'));
      await settle(tester);
      expect(directory.players['a2']!.hiddenMatchIds, ['pub1']);
      await tester.tap(find.widgetWithText(TextButton, 'Put back'));
      await settle(tester);
      expect(directory.players['a2']!.hiddenMatchIds, isEmpty);
      expect(find.text('Back on your profile.'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Not me'), findsOneWidget);
    });

    testWidgets('nobody else sees it on a match', (tester) async {
      await cloud.publish(_match(), _asha);
      await pump(tester, home: const WatchMatchScreen(matchId: 'pub1'), as: _asha);
      expect(find.text('Not me'), findsNothing);
      await pump(tester, home: const WatchMatchScreen(matchId: 'pub1'), as: null);
      expect(find.text('Not me'), findsNothing);
    });

    testWidgets('a failure says why and hides nothing', (tester) async {
      await cloud.publish(_match(), _asha);
      await pump(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Not me'));
      await settle(tester);
      directory.offline = true;
      await tester.tap(find.text('Take it off my profile'));
      await settle(tester);
      expect(find.text(offlineMessage), findsOneWidget);
      expect(directory.players['a2']!.hiddenMatchIds, isEmpty);
    });

    testWidgets('stops at the limit the rules set', (tester) async {
      directory.players['a2'] = directory.players['a2']!.withHidden([for (var i = 0; i < maxHiddenMatches; i++) 'm$i']);
      await cloud.publish(_match(), _asha);
      await pump(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Not me'));
      await settle(tester);
      await tester.tap(find.text('Take it off my profile'));
      await settle(tester);
      expect(find.textContaining('Put one back first.'), findsOneWidget);
      expect(directory.players['a2']!.hiddenMatchIds, hasLength(maxHiddenMatches));
    });
  });

  group('reporting a match', () {
    testWidgets('anyone watching can report it, with a reason', (tester) async {
      await cloud.publish(_match(), _asha);
      await pump(tester, home: const WatchMatchScreen(matchId: 'pub1'), as: const Scorer(uid: 'z', name: 'Zoya'));
      await tester.tap(find.byTooltip('More'));
      await settle(tester);
      await tester.tap(find.text('Report this match'));
      await settle(tester);
      expect(find.text("What's wrong?"), findsOneWidget);
      await tester.tap(find.text('Made-up match'));
      await settle(tester);
      await tester.tap(find.text('Send report'));
      await settle(tester);
      expect(grounds.reports.single.kind, 'match');
      expect(grounds.reports.single.targetId, 'pub1');
      expect(grounds.reports.single.reason, startsWith('Made-up match'));
      expect(grounds.reports.single.uid, 'z');
      expect(find.text('Thanks. We will look at it.'), findsOneWidget);
    });

    testWidgets('signed out, it asks to sign in', (tester) async {
      await cloud.publish(_match(), _asha);
      await pump(tester, home: const WatchMatchScreen(matchId: 'pub1'), as: null);
      await tester.tap(find.byTooltip('More'));
      await settle(tester);
      await tester.tap(find.text('Report this match'));
      await settle(tester);
      expect(find.text('Sign in from Settings to report it.'), findsOneWidget);
      expect(grounds.reports, isEmpty);
    });

    testWidgets('nobody reports the match they score', (tester) async {
      await cloud.publish(_match(), _asha);
      await pump(tester, home: const WatchMatchScreen(matchId: 'pub1'), as: _asha);
      expect(find.byTooltip('More'), findsNothing);
    });

    testWidgets('the Not me sheet leads to it, without taking the match off', (tester) async {
      await cloud.publish(_match(), _asha);
      await pump(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Not me'));
      await settle(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Report this match'));
      await settle(tester);
      expect(find.text("What's wrong?"), findsOneWidget);
      await tester.tap(find.text('I was not in this match'));
      await settle(tester);
      await tester.tap(find.text('Send report'));
      await settle(tester);
      expect(grounds.reports.single.targetId, 'pub1');
      expect(directory.players['a2']!.hiddenMatchIds, isEmpty);
    });
  });

  group('a career', () {
    ProviderContainer container() {
      final c = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          matchRepositoryProvider.overrideWithValue(local),
          cloudMatchesProvider.overrideWithValue(cloud),
          playerDirectoryProvider.overrideWithValue(directory),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('leaves out the matches its player took off, for anyone looking', () async {
      await cloud.publish(_match(id: 'kept', finished: true), _asha);
      await cloud.publish(_match(id: 'wrong', finished: true), _asha);
      directory.players['a2'] = directory.players['a2']!.withHidden(['wrong']);
      final c = container();
      c.listen(playerProfileProvider('a2'), (_, _) {});
      await c.read(playerProfileProvider('a2').future);
      c.listen(playerLinesProvider('a2'), (_, _) {});
      c.listen(playerCareerProvider('a2'), (_, _) {});
      c.listen(hiddenMatchCardsProvider('a2'), (_, _) {});
      await c.read(playerLinesProvider('a2').future);
      expect(c.read(playerCareerProvider('a2')).value!.matches.map((m) => m.lines.matchId), ['kept']);
      expect((await c.read(hiddenMatchCardsProvider('a2').future)).map((m) => m.id), ['wrong']);
      // Another player of the same match still has it.
      c.listen(playerLinesProvider('a1'), (_, _) {});
      c.listen(playerCareerProvider('a1'), (_, _) {});
      await c.read(playerLinesProvider('a1').future);
      expect(c.read(playerCareerProvider('a1')).value!.matches, hasLength(2));
    });

    testWidgets('its owner sees Hidden matches on their profile and puts one back', (tester) async {
      await cloud.publish(_match(id: 'wrong', finished: true), _asha);
      directory.players['a2'] = directory.players['a2']!.withHidden(['wrong']);
      await pump(tester, home: const PlayerProfileScreen(playerId: 'a2'));
      final back = find.byKey(const ValueKey('unhide:wrong'), skipOffstage: false);
      await tester.ensureVisible(back);
      await settle(tester);
      expect(find.text('Hidden matches'), findsOneWidget);
      await tester.tap(back);
      await settle(tester);
      expect(directory.players['a2']!.hiddenMatchIds, isEmpty);
      expect(find.text('Hidden matches'), findsNothing);
    });

    testWidgets('nobody else sees Hidden matches there', (tester) async {
      await cloud.publish(_match(id: 'wrong', finished: true), _asha);
      directory.players['a2'] = directory.players['a2']!.withHidden(['wrong']);
      await pump(tester, home: const PlayerProfileScreen(playerId: 'a2'), as: _asha);
      expect(find.text('Hidden matches', skipOffstage: false), findsNothing);
    });
  });

  group('the profile', () {
    test('reads the matches taken off, and keeps them through a new photo', () {
      final read = parsePlayerProfile({'id': 'a2', 'name': 'Arun', 'ownerUid': 'me', 'hiddenMatchIds': ['m1', 7, 'm2']});
      expect(read.hiddenMatchIds, ['m1', 'm2']);
      expect(read.withPhoto('https://x/y').hiddenMatchIds, ['m1', 'm2']);
      expect(parsePlayerProfile({'id': 'a2', 'name': 'Arun'}).hiddenMatchIds, isEmpty, reason: 'older profiles');
    });
  });

  group('Tell the team', () {
    test('the message names the match and sends people to its page', () {
      final setup = sampleRecord(id: 'm 1', overs: 10).setup;
      expect(matchStartingText(setup, matchPageLink(setup.id)).split('\n'), [
        '\u{1F3CF} Ammapet Kings v Bazaar Strikers is starting now',
        '10 overs a side',
        'Follow it ball by ball: https://bitsnpixs.github.io/bnp-scorer/match.html?id=m+1',
      ]);
    });

    Future<void> startMatch(WidgetTester tester) async {
      await typeTeam(tester, 'Home', 'Alpha', ['Asha', 'Anil']);
      await typeTeam(tester, 'Away', 'Beta', ['Bilal', 'Bose']);
      await tapStart(tester);
    }

    testWidgets('comes up over the scoring screen when a signed-in scorer starts a match, and shares it', (tester) async {
      await pump(tester, home: const NewMatchScreen(), as: _asha);
      await startMatch(tester);
      expect(find.byType(ScoringScreen), findsOneWidget);
      expect(find.text('Tell the team'), findsOneWidget);
      final id = (await local.loadAll()).single.id;
      final message = tester.getSize(find.byKey(const ValueKey('tellTeam:message')));
      expect(message.width, 320, reason: 'the sheet\'s width inside its margins');
      expect(find.textContaining('Alpha v Beta is starting now'), findsOneWidget);

      await tester.tap(find.text('Share on WhatsApp or any app'));
      await settle(tester);
      expect(shares.text, contains('Alpha v Beta is starting now'));
      expect(shares.text, endsWith('Follow it ball by ball: ${matchPageLink(id)}'));
      expect(find.text('Tell the team'), findsNothing, reason: 'shared: back to scoring');
    });

    testWidgets('Not now goes straight to scoring', (tester) async {
      await pump(tester, home: const NewMatchScreen(), as: _asha);
      await startMatch(tester);
      await tester.tap(find.text('Not now'));
      await settle(tester);
      expect(find.text('Tell the team'), findsNothing);
      expect(find.byType(ScoringScreen), findsOneWidget);
      expect(shares.text, isNull);
    });

    testWidgets('a failed share says so and stays open to try again', (tester) async {
      shares.fail = true;
      await pump(tester, home: const NewMatchScreen(), as: _asha);
      await startMatch(tester);
      await tester.tap(find.text('Share on WhatsApp or any app'));
      await settle(tester);
      expect(find.textContaining('Could not open sharing'), findsOneWidget);
      expect(find.text('Tell the team'), findsOneWidget);
    });

    testWidgets('never for a match that stays on the phone', (tester) async {
      await pump(tester, home: const NewMatchScreen(), as: null);
      await startMatch(tester);
      expect(find.byType(ScoringScreen), findsOneWidget);
      expect(find.text('Tell the team'), findsNothing);
    });
  });
}
