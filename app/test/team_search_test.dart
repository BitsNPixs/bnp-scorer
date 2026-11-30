import 'package:bnp_scorer/data/accounts.dart';
import 'package:bnp_scorer/data/demo_data.dart';
import 'package:bnp_scorer/data/syncing_teams.dart';
import 'package:bnp_scorer/screens/new_match_screen.dart';
import 'package:bnp_scorer/screens/team_edit_screen.dart';
import 'package:bnp_scorer/screens/team_page_screen.dart';
import 'package:bnp_scorer/screens/teams_screen.dart';
import 'package:bnp_scorer/state/providers.dart';
import 'package:bnp_scorer/theme/app_theme.dart';
import 'package:bnp_scorer/widgets/match_card.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';
import 'new_match_helpers.dart';

const _settle = Duration(milliseconds: 400);
const _me = Scorer(uid: 'me', name: 'Asha Scorer');
const _ravi = Scorer(uid: 'ravi', name: 'Ravi');

Team _team(String id, String name, {String? city, int size = 3}) => Team(
      id: id,
      name: name,
      city: city,
      players: [for (var i = 1; i <= size; i++) Player(id: '$id$i', name: '$name P$i')],
    );

void main() {
  setUpAll(() => AppFonts.useGoogleFonts = false);

  late InMemoryTeamRepository local;
  late InMemoryMatchRepository matches;
  late FakeCloudTeams cloudTeams;
  late FakeCloudMatches cloudMatches;
  late FakeAccounts accounts;
  late SyncingTeamRepository repo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    local = InMemoryTeamRepository();
    matches = InMemoryMatchRepository();
    cloudTeams = FakeCloudTeams();
    cloudMatches = FakeCloudMatches();
    accounts = FakeAccounts(signedIn: _me);
    repo = SyncingTeamRepository(local, cloudTeams, accounts, await SharedPreferences.getInstance());
    // Someone else's team, listed in search.
    await cloudTeams.publishTeam(_team('strikers', 'Nagercoil Strikers', city: 'Nagercoil', size: 12), _ravi);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(_settle);
    }
  }

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view
      ..physicalSize = const Size(1080, 6000)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        teamRepositoryProvider.overrideWithValue(repo),
        teamSharingProvider.overrideWithValue(repo),
        cloudTeamsProvider.overrideWithValue(cloudTeams),
        cloudMatchesProvider.overrideWithValue(cloudMatches),
        accountsProvider.overrideWithValue(accounts),
        matchRepositoryProvider.overrideWithValue(matches),
        tournamentRepositoryProvider.overrideWithValue(InMemoryTournamentRepository()),
      ],
      child: MaterialApp(theme: AppTheme.light(), home: home),
    ));
    await settle(tester);
  }

  Future<void> search(WidgetTester tester, String hint, String query) async {
    await tester.enterText(find.widgetWithText(TextField, hint), query);
    await settle(tester); // past the pause before asking the cloud
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await settle(tester);
  }

  group('Teams tab', () {
    testWidgets("search finds this phone's teams and everyone's, by name or city", (tester) async {
      await local.save(_team('mine', 'Strikers XI'));
      await pump(tester, const TeamsScreen());

      await search(tester, "Search your teams and everyone's", 'strik');
      expect(find.text('Strikers XI'), findsOneWidget);
      expect(find.text('EVERYONE'), findsOneWidget);
      expect(find.text('Nagercoil Strikers'), findsOneWidget);
      expect(find.text('Nagercoil · by Ravi'), findsOneWidget);

      await search(tester, "Search your teams and everyone's", 'nager');
      expect(find.text('Strikers XI'), findsNothing);
      expect(find.text('Nagercoil Strikers'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a team hidden from search is not found', (tester) async {
      await cloudTeams.publishTeam(_team('quiet', 'Quiet Strikers'), _ravi, listed: false);
      await pump(tester, const TeamsScreen());
      await search(tester, "Search your teams and everyone's", 'strik');
      expect(find.text('Quiet Strikers'), findsNothing);
    });

    testWidgets('offline, search says so and still lists this phone\'s teams', (tester) async {
      await local.save(_team('mine', 'Strikers XI'));
      cloudTeams.offline = true;
      await pump(tester, const TeamsScreen());
      await search(tester, "Search your teams and everyone's", 'strik');
      expect(find.text('Strikers XI'), findsOneWidget);
      expect(find.textContaining('Could not search everyone'), findsOneWidget);
    });

    testWidgets('a found team opens its page and can be added as a linked copy', (tester) async {
      await pump(tester, const TeamsScreen());
      await search(tester, "Search your teams and everyone's", 'strikers');
      await tap(tester, find.text('Nagercoil Strikers'));

      expect(find.byType(TeamPageScreen), findsOneWidget);
      expect(find.text('NAGERCOIL STRIKERS'), findsOneWidget);
      expect(find.text('12 players · Nagercoil · by Ravi'), findsOneWidget);
      expect(find.text('Nagercoil Strikers P12'), findsOneWidget);

      await tap(tester, find.text('Add to my teams'));
      expect(local.teams['strikers']!.players.map((p) => p.id), contains('strikers12'));
      expect(repo.linkedOwnerOf('strikers'), 'Ravi');
      expect(find.text('Edit team'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('team page', () {
    testWidgets("a team's stats and matches come from everyone's published matches", (tester) async {
      final match = demoMatches(DateTime(2026, 11, 20)).first;
      await cloudMatches.publish(match, _ravi);
      final team = match.setup.teamA;
      await pump(tester, TeamPageScreen(team: team, ownerName: 'Ravi'));

      await tap(tester, find.text('Stats'));
      expect(find.text('ALL MATCHES'), findsOneWidget);
      await tap(tester, find.text('Matches'));
      expect(find.byType(MatchCard), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a team with no matches says so', (tester) async {
      await pump(tester, TeamPageScreen(team: _team('new', 'Newbies')));
      await tap(tester, find.text('Stats'));
      expect(find.text('No finished matches for this team yet.'), findsOneWidget);
      await tap(tester, find.text('Matches'));
      expect(find.text('No matches for this team yet.'), findsOneWidget);
    });
  });

  group('New match', () {
    testWidgets("a team found by search can play straight away, with its players' ids", (tester) async {
      await local.save(_team('mine', 'Home Side'));
      await pump(tester, const NewMatchScreen());
      await pickSavedTeam(tester, 'Home', 'Home Side');

      await openSlot(tester, 'Away');
      await search(tester, 'Search teams', 'nagercoil');
      await tap(tester, find.text('Nagercoil Strikers'));
      expect(find.text('Done · 11 players'), findsOneWidget);
      await tapDone(tester);
      await tapStart(tester);

      final setup = matches.records.values.single.setup;
      expect(setup.teamB.id, 'strikers');
      expect(setup.teamB.players.first.id, 'strikers1');
      expect(repo.linkedOwnerOf('strikers'), 'Ravi');
      expect(cloudTeams.teams['strikers']!.team.players, hasLength(12), reason: "the owner's team is untouched");
    });

    testWidgets('a new team takes a town or city', (tester) async {
      await pump(tester, const NewMatchScreen());
      await startNewTeam(tester, 'Home', 'Fresh');
      await tester.pageBack();
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Town or city (optional)'), 'Kottar');
      await tap(tester, find.text('Next: players'));
      await typePlayer(tester, 'Asha');
      await typePlayer(tester, 'Bilal');
      await tapDone(tester);
      await typeTeam(tester, 'Away', 'Others', ['Dev', 'Esha']);
      await tapStart(tester);

      expect(matches.records.values.single.setup.teamA.city, 'Kottar');
      expect(local.teams.values.firstWhere((t) => t.name == 'Fresh').city, 'Kottar');
    });
  });

  group('team page editing', () {
    testWidgets('the owner keeps a team out of search with one switch, and gives it a city', (tester) async {
      final alpha = _team('alpha', 'Alpha');
      await pump(tester, TeamEditScreen(team: alpha));
      await repo.save(alpha);
      await settle(tester);
      expect(cloudTeams.teams, contains('alpha'));

      expect(find.text('Show in search'), findsOneWidget);
      await tap(tester, find.text('Show in search'));
      expect(repo.isHidden('alpha'), isTrue);
      expect(cloudTeams.teams, isNot(contains('alpha')));

      await tester.enterText(find.widgetWithText(TextField, 'Town or city (optional)'), 'Kottar');
      await tap(tester, find.text('Save team'));
      expect(local.teams['alpha']!.city, 'Kottar');
    });

    testWidgets('a linked copy shows whose it is, can be refreshed, and cannot be shared', (tester) async {
      final copy = await repo.addTeam(cloudTeams.teams['strikers']!);
      await cloudTeams.publishTeam(_team('strikers', 'Nagercoil Strikers', city: 'Nagercoil', size: 13), _ravi);
      await pump(tester, TeamEditScreen(team: copy));

      expect(find.textContaining("A copy of Ravi's team"), findsOneWidget);
      expect(find.text('Show in search'), findsNothing);
      expect(find.byTooltip('Invite players'), findsNothing);
      await tap(tester, find.text('Refresh'));
      expect(local.teams['strikers']!.players, hasLength(13));
      expect(find.text('Squad · 13'.toUpperCase()), findsOneWidget);
    });

    testWidgets('signed out, there is no search switch', (tester) async {
      accounts = FakeAccounts();
      repo = SyncingTeamRepository(local, cloudTeams, accounts, await SharedPreferences.getInstance());
      final alpha = _team('alpha', 'Alpha');
      await local.save(alpha);
      await pump(tester, TeamEditScreen(team: alpha));
      expect(find.text('Show in search'), findsNothing);
    });
  });
}
