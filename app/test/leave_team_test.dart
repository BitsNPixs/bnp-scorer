import 'package:bnp_scorer/data/accounts.dart';
import 'package:bnp_scorer/data/cloud_teams.dart';
import 'package:bnp_scorer/data/player_directory.dart';
import 'package:bnp_scorer/data/syncing_teams.dart';
import 'package:bnp_scorer/data/team_repository.dart';
import 'package:bnp_scorer/screens/player_profile_screen.dart';
import 'package:bnp_scorer/screens/team_page_screen.dart';
import 'package:bnp_scorer/screens/teams_screen.dart';
import 'package:bnp_scorer/state/providers.dart';
import 'package:bnp_scorer/theme/app_theme.dart';
import 'package:bnp_scorer/widgets/leave_team_sheet.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

const _step = Duration(milliseconds: 400);
const _captain = Scorer(uid: 'c1', name: 'Vignesh');
// A made-up number: never put a real player's number in a test.
const _phone = '+919876543210';

/// Arun, signed in with his number, who owns the profile of player p2.
const _arun = Scorer(uid: 'me', name: 'Arun', phone: _phone, hasGoogle: false);

Team _strikers({int players = 4}) => Team(
      id: 'strikers',
      name: 'Royal Strikers',
      players: [
        for (final (i, name) in ['Vignesh', 'Arun', 'Suresh', 'Jerin'].take(players).indexed)
          Player(id: 'p${i + 1}', name: name),
      ],
      captainId: 'p1',
      viceCaptainId: 'p2',
    );

void main() {
  setUpAll(() => AppFonts.useGoogleFonts = false);

  late FakeCloudTeams cloud;
  late FakePlayerDirectory directory;
  late InMemoryTeamRepository local;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    cloud = FakeCloudTeams();
    local = InMemoryTeamRepository();
    directory = FakePlayerDirectory()
      ..players['p2'] = const PlayerProfile(id: 'p2', name: 'Arun', ownerUid: 'me')
      ..phones[_phone] = 'p2';
    await cloud.publishTeam(_strikers(), _captain);
  });

  group('a squad without the players who left', () {
    test('drops them, and any role they held', () {
      final kept = withoutPlayers(_strikers(), {'p2'});
      expect(kept.players.map((p) => p.id), ['p1', 'p3', 'p4']);
      expect(kept.captainId, 'p1');
      expect(kept.viceCaptainId, isNull);
    });

    test('is the same team when nobody named is in it, or it would have one player', () {
      final team = _strikers();
      expect(identical(withoutPlayers(team, {'zz'}), team), isTrue);
      final two = _strikers(players: 2);
      expect(identical(withoutPlayers(two, {'p2'}), two), isTrue);
    });
  });

  group("the captain's phone", () {
    SyncingTeamRepository repo(Scorer? scorer) =>
        SyncingTeamRepository(local, cloud, FakeAccounts(signedIn: scorer), prefs);

    test('drops a player who left from its squad, clears the record and notes the name', () async {
      await local.save(_strikers());
      await cloud.leave('strikers', playerId: 'p2', name: 'Arun');
      final sharing = repo(_captain);

      expect(await sharing.applyLeaves(), isTrue);
      expect(local.teams['strikers']!.players.map((p) => p.id), ['p1', 'p3', 'p4']);
      expect(local.teams['strikers']!.viceCaptainId, isNull);
      expect(cloud.teams['strikers']!.team.hasPlayer('p2'), isFalse);
      expect(cloud.left['strikers'], isEmpty);
      expect(sharing.leftNotes('strikers'), ['Arun']);

      expect(await sharing.applyLeaves(), isFalse, reason: 'nothing more to do');
      await sharing.clearLeftNotes('strikers');
      expect(sharing.leftNotes('strikers'), isEmpty);
    });

    test('a stale save cannot bring a leaver back for good', () async {
      await local.save(_strikers());
      await cloud.leave('strikers', playerId: 'p2', name: 'Arun');
      final sharing = repo(_captain);
      // Saved from the copy that still has them, before hearing they left.
      await sharing.save(_strikers());
      await Future<void>.delayed(Duration.zero);
      expect(cloud.left['strikers'], isNotEmpty, reason: 'the record stays, so the server takes them off again');
      await sharing.applyLeaves();
      expect(local.teams['strikers']!.hasPlayer('p2'), isFalse);
      expect(cloud.teams['strikers']!.team.hasPlayer('p2'), isFalse);
    });

    test('with no signal nothing changes, and it works the next time', () async {
      await local.save(_strikers());
      await cloud.leave('strikers', playerId: 'p2', name: 'Arun');
      final sharing = repo(_captain);
      cloud.offline = true;
      expect(await sharing.applyLeaves(), isFalse);
      expect(local.teams['strikers']!.hasPlayer('p2'), isTrue);
      cloud.offline = false;
      expect(await sharing.applyLeaves(), isTrue);
    });

    test('touches only its own published teams, and nothing when signed out', () async {
      await local.save(_strikers());
      await cloud.leave('strikers', playerId: 'p2', name: 'Arun');
      expect(await repo(null).applyLeaves(), isFalse);
      // A copy of another scorer's team is theirs to change.
      final copier = repo(const Scorer(uid: 'x', name: 'Other'));
      await copier.addTeam(PublishedTeam(team: _strikers(), ownerUid: 'c1', ownerName: 'Vignesh'));
      expect(await copier.applyLeaves(), isFalse);
      expect(local.teams['strikers']!.hasPlayer('p2'), isTrue);
    });

    test('asking to join again clears the record of leaving', () async {
      await cloud.leave('strikers', playerId: 'p2', name: 'Arun');
      await cloud.requestJoin('strikers', playerId: 'p2', name: 'Arun');
      expect(cloud.left['strikers'], isEmpty);
    });

    test('who left reads well for one, two and many', () {
      expect(leftText(['Arun']), 'Arun left the team');
      expect(leftText(['Arun', 'Bala']), 'Arun and Bala left the team');
      expect(leftText(['Arun', 'Bala', 'Dev']), 'Arun and 2 others left the team');
    });
  });

  group('on screen', () {
    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(_step);
      }
    }

    Future<void> pump(WidgetTester tester, Widget home, {Scorer? as = _arun}) async {
      tester.view
        ..physicalSize = const Size(1080, 2400)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final accounts = FakeAccounts(signedIn: as);
      final sharing = SyncingTeamRepository(local, cloud, accounts, prefs);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          matchRepositoryProvider.overrideWithValue(InMemoryMatchRepository()),
          tournamentRepositoryProvider.overrideWithValue(InMemoryTournamentRepository()),
          teamRepositoryProvider.overrideWithValue(sharing),
          teamSharingProvider.overrideWithValue(sharing),
          cloudTeamsProvider.overrideWithValue(cloud),
          cloudMatchesProvider.overrideWithValue(FakeCloudMatches()),
          playerDirectoryProvider.overrideWithValue(directory),
          accountsProvider.overrideWithValue(accounts),
        ],
        child: MaterialApp(theme: AppTheme.dark(), home: home),
      ));
      await settle(tester);
    }

    final page = TeamPageScreen(team: _strikers(), ownerName: 'Vignesh');

    testWidgets('a player on the squad sees they are in the team, at a size to tap', (tester) async {
      await pump(tester, page);
      expect(find.text("You're in this team"), findsOneWidget);
      expect(find.text('You · Vice-captain'), findsOneWidget, reason: 'their own row in the squad');
      final leave = tester.getSize(find.widgetWithText(TextButton, 'Leave team'));
      expect(leave.height, greaterThanOrEqualTo(44));
      expect(tester.takeException(), isNull);
    });

    testWidgets('leaving takes them off the squad at once and says so', (tester) async {
      await pump(tester, page);
      await tester.tap(find.widgetWithText(TextButton, 'Leave team'));
      await settle(tester);
      expect(find.text('Leave Royal Strikers?'), findsOneWidget);
      expect(find.textContaining('Vignesh, who keeps the team, is told.'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Leave team'));
      await settle(tester);

      expect(cloud.left['strikers']!.keys, ['p2']);
      expect(find.text('You left Royal Strikers.'), findsOneWidget);
      expect(find.text("You're in this team"), findsNothing);
      expect(find.text('Arun'), findsNothing, reason: 'off the squad on this screen');
      expect(find.textContaining('3 players'), findsOneWidget);
    });

    testWidgets('Stay in the team changes nothing', (tester) async {
      await pump(tester, page);
      await tester.tap(find.widgetWithText(TextButton, 'Leave team'));
      await settle(tester);
      await tester.tap(find.text('Stay in the team'));
      await settle(tester);
      expect(cloud.left, isEmpty);
      expect(find.text("You're in this team"), findsOneWidget);
    });

    testWidgets('with no signal it says so and they stay', (tester) async {
      await pump(tester, page);
      await tester.tap(find.widgetWithText(TextButton, 'Leave team'));
      await settle(tester);
      cloud.offline = true;
      await tester.tap(find.widgetWithText(FilledButton, 'Leave team'));
      await settle(tester);
      expect(find.textContaining('Could not leave the team'), findsOneWidget);
      expect(find.text("You're in this team"), findsOneWidget);
    });

    testWidgets('nobody leaves a team of two', (tester) async {
      await cloud.publishTeam(_strikers(players: 2), _captain);
      await pump(tester, TeamPageScreen(team: _strikers(players: 2), ownerName: 'Vignesh'));
      await tester.tap(find.widgetWithText(TextButton, 'Leave team'));
      await settle(tester);
      expect(find.textContaining('A team needs two players. Ask Vignesh'), findsOneWidget);
      expect(find.text('Leave Royal Strikers?'), findsNothing);
      expect(cloud.left, isEmpty);
    });

    testWidgets('not offered to someone not on the squad, signed out, or to its captain', (tester) async {
      directory.players['zz'] = const PlayerProfile(id: 'zz', name: 'Zoya', ownerUid: 'z');
      directory.phones['+919000000001'] = 'zz';
      await pump(tester, page, as: const Scorer(uid: 'z', name: 'Zoya', phone: '+919000000001', hasGoogle: false));
      expect(find.text("You're in this team"), findsNothing);
      await pump(tester, page, as: null);
      expect(find.text("You're in this team"), findsNothing);
      // The captain, whose own profile is on the squad.
      directory.players['p1'] = const PlayerProfile(id: 'p1', name: 'Vignesh', ownerUid: 'c1');
      directory.phones['+919000000002'] = 'p1';
      await pump(tester, page, as: const Scorer(uid: 'c1', name: 'Vignesh', phone: '+919000000002', hasGoogle: false));
      expect(find.text("You're in this team"), findsNothing);
    });

    testWidgets("the captain's Teams tab says who left until OK is tapped", (tester) async {
      await local.save(_strikers());
      await cloud.leave('strikers', playerId: 'p2', name: 'Arun');
      await SyncingTeamRepository(local, cloud, FakeAccounts(signedIn: _captain), prefs).applyLeaves();
      await pump(tester, const Scaffold(body: TeamsScreen()), as: _captain);

      final note = find.byKey(const ValueKey('left:strikers'));
      expect(find.descendant(of: note, matching: find.text('Arun left the team')), findsOneWidget);
      expect(find.textContaining('3 players'), findsOneWidget);
      expect(tester.getSize(note).width, greaterThan(280), reason: 'a full row under the team, not a sliver');
      await tester.tap(find.descendant(of: note, matching: find.text('OK')));
      await settle(tester);
      expect(note, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets("a squad on the player's profile opens the team's page", (tester) async {
      await pump(tester, const PlayerProfileScreen(playerId: 'p2'));
      final chip = find.widgetWithText(ActionChip, 'Royal Strikers', skipOffstage: false);
      await tester.ensureVisible(chip);
      await settle(tester);
      await tester.tap(chip);
      await settle(tester);
      expect(find.byType(TeamPageScreen), findsOneWidget);
      expect(find.text("You're in this team"), findsOneWidget);
    });
  });
}
