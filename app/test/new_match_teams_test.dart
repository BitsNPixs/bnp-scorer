import 'package:bnp_scorer/data/accounts.dart';
import 'package:bnp_scorer/data/demo_data.dart';
import 'package:bnp_scorer/data/match_record.dart';
import 'package:bnp_scorer/screens/new_match_screen.dart';
import 'package:bnp_scorer/state/providers.dart';
import 'package:bnp_scorer/theme/app_theme.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';
import 'new_match_helpers.dart';

const _settle = Duration(milliseconds: 400);

Team _squad(String id, String name, int size) => Team(
      id: id,
      name: name,
      players: [
        for (var i = 1; i <= size; i++) Player(id: '$id-$i', name: '$name P$i'),
      ],
    );

/// A finished-or-not past match between [a] and [b], played on [day].
MatchRecord _played(Team a, Team b, DateTime day, {String id = 'm1'}) => MatchRecord(
      setup: MatchSetup(
        id: id,
        teamA: a,
        teamB: b,
        rules: MatchRules(oversPerInnings: 5),
        tossWinnerId: a.id,
        tossDecision: TossDecision.bat,
      ),
      events: const [],
      createdAt: day,
      updatedAt: day,
    );

Team _only(Team team, List<int> numbers) => Team(
      id: team.id,
      name: team.name,
      players: [for (final n in numbers) team.players[n - 1]],
    );

void main() {
  setUpAll(() => AppFonts.useGoogleFonts = false);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(_settle);
    }
  }

  late InMemoryMatchRepository matches;
  late InMemoryTeamRepository teams;

  setUp(() {
    matches = InMemoryMatchRepository();
    teams = InMemoryTeamRepository();
  });

  Future<void> pump(WidgetTester tester, {Accounts? accounts, Widget home = const NewMatchScreen()}) async {
    tester.view
      // 360 dp wide, and tall enough that lazy lists build every row.
      ..physicalSize = const Size(1080, 9000)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        matchRepositoryProvider.overrideWithValue(matches),
        teamRepositoryProvider.overrideWithValue(teams),
        tournamentRepositoryProvider.overrideWithValue(InMemoryTournamentRepository()),
        if (accounts != null) accountsProvider.overrideWithValue(accounts),
      ],
      child: MaterialApp(theme: AppTheme.light(), home: home),
    ));
    await tester.pump(_settle);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await settle(tester);
  }

  MatchSetup started() => matches.records.values.where((r) => !const {'m1', 'm2'}.contains(r.id)).single.setup;

  testWidgets('New match opens on two empty slots and cannot start yet', (tester) async {
    await pump(tester);

    expect(find.text('PICK HOME TEAM'), findsOneWidget);
    expect(find.text('PICK AWAY TEAM'), findsOneWidget);
    expect(find.text('Pick both teams'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Start match')).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with no saved teams the picker says how teams are saved', (tester) async {
    await pump(tester);
    await openSlot(tester, 'Home');

    expect(find.textContaining('No saved teams yet'), findsOneWidget);
  });

  testWidgets('a squad with no past match plays its first eleven and benches the rest', (tester) async {
    await teams.save(_squad('a', 'Alpha', 13));
    await pump(tester);

    await openSlot(tester, 'Home');
    await tap(tester, find.text('Alpha'));

    expect(find.text('of 13'), findsOneWidget);
    expect(find.text('Done · 11 players'), findsOneWidget);
    expect(tester.widget<Checkbox>(find.descendant(of: find.byKey(const ValueKey('playing:Alpha P12')), matching: find.byType(Checkbox))).value, isFalse);
    expect(find.text('Same as last match'), findsNothing, reason: 'no match on this phone yet');
    expect(tester.takeException(), isNull);

    await tapDone(tester);
    expect(find.text('ALPHA'), findsOneWidget);
    expect(find.text('11 playing'), findsOneWidget);
  });

  testWidgets("the last match's eleven comes ticked, with who sat out", (tester) async {
    final alpha = _squad('a', 'Alpha', 13);
    final bravo = _squad('b', 'Bravo', 11);
    await teams.save(alpha);
    await teams.save(bravo);
    matches.records['m1'] = _played(_only(alpha, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12]), bravo, DateTime(2026, 11, 28));
    await pump(tester);

    await openSlot(tester, 'Home');
    expect(find.text('Played 28 Nov'), findsWidgets);
    await tap(tester, find.text('Alpha'));

    expect(find.text('Done · 11 players'), findsOneWidget);
    expect(find.text('Sat out last match'), findsNWidgets(2));
    final chip = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Same as last match'));
    expect(chip.selected, isTrue);

    await tap(tester, find.widgetWithText(ChoiceChip, 'All'));
    expect(find.text('Done · 13 players'), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Same as last match'));
    await tapDone(tester);
    await pickSavedTeam(tester, 'Away', 'Bravo');
    await tapStart(tester);

    final names = started().teamA.players.map((p) => p.name);
    expect(names, contains('Alpha P12'));
    expect(names, isNot(contains('Alpha P11')));
  });

  testWidgets('captain and keeper are marked on the rows and go into the match', (tester) async {
    await teams.save(_squad('a', 'Alpha', 11));
    await teams.save(_squad('b', 'Bravo', 11));
    await pump(tester);

    await openSlot(tester, 'Home');
    await tap(tester, find.text('Alpha'));
    await tap(tester, find.byKey(const ValueKey('captain:Alpha P3')));
    await tap(tester, find.byKey(const ValueKey('keeper:Alpha P7')));
    await tapDone(tester);
    expect(find.text('C Alpha P3 · WK Alpha P7'), findsOneWidget);

    await pickSavedTeam(tester, 'Away', 'Bravo');
    await tapStart(tester);

    expect(started().teamA.captainId, 'a-3');
    expect(started().teamA.keeperId, 'a-7');
  });

  testWidgets('a captain left out of the eleven is no longer captain', (tester) async {
    await teams.save(Team(
      id: 'a',
      name: 'Alpha',
      players: [for (var i = 1; i <= 11; i++) Player(id: 'a-$i', name: 'Alpha P$i')],
      captainId: 'a-1',
    ));
    await pump(tester);

    await openSlot(tester, 'Home');
    await tap(tester, find.text('Alpha'));
    await tap(tester, find.byKey(const ValueKey('playing:Alpha P1')));
    await tapDone(tester);

    expect(find.textContaining('C Alpha P1'), findsNothing);
    expect(find.text('10 playing'), findsOneWidget);
  });

  testWidgets('the real squads fit at 360 dp, long names included', (tester) async {
    await seedDemoTeams(teams);
    await pump(tester);

    await openSlot(tester, 'Home');
    expect(tester.takeException(), isNull);
    await tap(tester, find.text('Team A'));
    expect(find.text('Punith Kumar Nayaka R'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tapDone(tester);
    await pickSavedTeam(tester, 'Away', 'Team D');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a match from two saved teams keeps their ids and full squads', (tester) async {
    await teams.save(_squad('a', 'Alpha', 13));
    await teams.save(_squad('b', 'Bravo', 11));
    await pump(tester);

    await pickSavedTeam(tester, 'Home', 'Alpha');
    await pickSavedTeam(tester, 'Away', 'Bravo');
    await tapStart(tester);

    expect(started().teamA.id, 'a');
    expect(started().teamA.players, hasLength(11));
    expect(started().teamA.players.first.id, 'a-1');
    expect(started().teamB.id, 'b');
    expect(teams.teams['a']!.players, hasLength(13), reason: 'nobody leaves the squad');
    expect(teams.teams, hasLength(2));
  });

  testWidgets("a signed-in scorer's new match is published", (tester) async {
    await teams.save(_squad('a', 'Alpha', 11));
    await teams.save(_squad('b', 'Bravo', 11));
    await pump(tester, accounts: FakeAccounts(signedIn: const Scorer(uid: 'u1', name: 'Asha Scorer')));
    await pickSavedTeam(tester, 'Home', 'Alpha');
    await pickSavedTeam(tester, 'Away', 'Bravo');
    await tapStart(tester);
    expect(matches.records.values.single.publishedBy, 'u1');
  });

  testWidgets('without signing in, a new match is not published', (tester) async {
    await teams.save(_squad('a', 'Alpha', 11));
    await teams.save(_squad('b', 'Bravo', 11));
    await pump(tester);
    await pickSavedTeam(tester, 'Home', 'Alpha');
    await pickSavedTeam(tester, 'Away', 'Bravo');
    await tapStart(tester);
    expect(matches.records.values.single.publishedBy, isNull);
  });

  testWidgets('a player can be swapped in from the bench, and the eleven reopened', (tester) async {
    await teams.save(_squad('a', 'Alpha', 12));
    await teams.save(_squad('b', 'Bravo', 2));
    await pump(tester);
    await pickSavedTeam(tester, 'Home', 'Alpha');
    await pickSavedTeam(tester, 'Away', 'Bravo');

    await openSlot(tester, 'Home'); // a picked side opens its eleven
    await tap(tester, find.byKey(const ValueKey('playing:Alpha P1')));
    await tap(tester, find.byKey(const ValueKey('playing:Alpha P12')));
    await tapDone(tester);
    await tapStart(tester);

    final names = started().teamA.players.map((p) => p.name);
    expect(names, contains('Alpha P12'));
    expect(names, isNot(contains('Alpha P1')));
    expect(teams.teams['a']!.players, hasLength(12));
  });

  testWidgets('backing out of the eleven keeps the side as it was', (tester) async {
    await teams.save(_squad('a', 'Alpha', 11));
    await pump(tester);
    await pickSavedTeam(tester, 'Home', 'Alpha');

    await openSlot(tester, 'Home');
    await tap(tester, find.byKey(const ValueKey('playing:Alpha P1')));
    await tester.pageBack();
    await settle(tester);

    expect(find.text('11 playing'), findsOneWidget);
  });

  testWidgets('Change picks a different team', (tester) async {
    await teams.save(_squad('a', 'Alpha', 11));
    await teams.save(_squad('c', 'Charlie', 11));
    await pump(tester);
    await pickSavedTeam(tester, 'Home', 'Alpha');

    await tap(tester, find.text('Change'));
    await tap(tester, find.text('Charlie'));
    await tapDone(tester);

    expect(find.text('CHARLIE'), findsOneWidget);
    expect(find.text('ALPHA'), findsNothing);
  });

  testWidgets('a repeated name in a saved team does not break the match', (tester) async {
    await teams.save(_squad('a', 'Alpha', 2));
    await teams.save(_squad('b', 'Bravo', 2));
    await pump(tester);
    await openSlot(tester, 'Home');
    await tap(tester, find.text('Alpha'));
    await typePlayer(tester, 'Alpha P1');
    await tapDone(tester);
    await pickSavedTeam(tester, 'Away', 'Bravo');
    await tapStart(tester);

    final ids = started().teamA.players.map((p) => p.id);
    expect(ids.toSet(), hasLength(3));
  });

  testWidgets('a new team is remembered, and stand-ins are not', (tester) async {
    await pump(tester);

    await typeTeam(tester, 'Home', 'Fresh', ['Asha', 'Bilal']);
    await startNewTeam(tester, 'Away', 'Others');
    await tap(tester, find.text('Fill to 11'));
    await tapDone(tester);
    await tapStart(tester);

    expect(matches.records, hasLength(1));
    expect(teams.teams.values.single.name, 'Fresh');
    expect(teams.teams.values.single.players.map((p) => p.name), ['Asha', 'Bilal']);
  });

  testWidgets('a player typed and then unticked stays out of the match and the squad', (tester) async {
    await pump(tester);
    await startNewTeam(tester, 'Home', 'Fresh');
    for (final p in ['Asha', 'Bilal', 'Chitra']) {
      await typePlayer(tester, p);
    }
    await tap(tester, find.byKey(const ValueKey('playing:Chitra')));
    await tapDone(tester);
    await typeTeam(tester, 'Away', 'Others', ['Dev', 'Esha']);
    await tapStart(tester);

    expect(started().teamA.players.map((p) => p.name), ['Asha', 'Bilal']);
    expect(teams.teams.values.firstWhere((t) => t.name == 'Fresh').players, hasLength(2));
  });

  testWidgets('typing a saved name on New picks that team, with its ids', (tester) async {
    await teams.save(_squad('a', 'Alpha', 3));
    await teams.save(_squad('b', 'Bravo', 2));
    await pump(tester);

    await startNewTeam(tester, 'Home', 'alpha');
    expect(find.text('Done · 3 players'), findsOneWidget);
    await typePlayer(tester, 'New Face');
    await tapDone(tester);
    await pickSavedTeam(tester, 'Away', 'Bravo');
    await tapStart(tester);

    final team = started().teamA;
    expect(team.id, 'a');
    expect(team.players.first.id, 'a-1');
    expect(teams.teams, hasLength(2), reason: 'no duplicate team');
    expect(teams.teams['a']!.players, hasLength(4));
  });

  testWidgets("New refuses the other side's name", (tester) async {
    await pump(tester);
    await typeTeam(tester, 'Home', 'Fresh', ['Asha', 'Bilal']);

    await startNewTeam(tester, 'Away', 'fresh');

    expect(find.textContaining('already the other team'), findsOneWidget);
    expect(find.text('Next: players'), findsOneWidget, reason: 'still on the picker');
  });

  testWidgets('a saved team cannot play itself', (tester) async {
    await teams.save(_squad('a', 'Alpha', 11));
    await pump(tester);
    await pickSavedTeam(tester, 'Home', 'Alpha');

    await openSlot(tester, 'Away');
    expect(find.text('Playing as the other team'), findsOneWidget);
    await tester.tap(find.text('Alpha'));
    await settle(tester);
    expect(find.textContaining('Done ·'), findsNothing, reason: 'the tile does nothing');
  });

  testWidgets('Opponents lists the teams the other side has played, newest first', (tester) async {
    final alpha = _squad('a', 'Alpha', 11);
    final bravo = _squad('b', 'Bravo', 11);
    final charlie = _squad('c', 'Charlie', 11);
    await teams.save(alpha);
    await teams.save(bravo);
    await teams.save(charlie);
    // Delta was deleted from the saved teams, but its match copy remains.
    final delta = _squad('d', 'Delta', 11);
    matches.records['m1'] = _played(alpha, bravo, DateTime(2026, 11, 1), id: 'm1');
    matches.records['m2'] = _played(delta, alpha, DateTime(2026, 11, 20), id: 'm2');
    await pump(tester);
    await pickSavedTeam(tester, 'Home', 'Alpha');

    await openSlot(tester, 'Away');
    await tap(tester, find.text('Opponents'));

    expect(find.text('Charlie'), findsNothing, reason: 'never played Alpha');
    final deltaY = tester.getTopLeft(find.text('Delta')).dy;
    final bravoY = tester.getTopLeft(find.text('Bravo')).dy;
    expect(deltaY, lessThan(bravoY));

    await tap(tester, find.text('Delta'));
    await tapDone(tester);
    await tapStart(tester);
    expect(started().teamB.id, 'd');
    expect(teams.teams.containsKey('d'), isTrue, reason: 'saved again once it plays');
  });

  testWidgets('Opponents asks for the other team first', (tester) async {
    await pump(tester);
    await openSlot(tester, 'Home');
    await tap(tester, find.text('Opponents'));
    expect(find.textContaining('Pick the other team first'), findsOneWidget);
  });

  testWidgets('search narrows the teams', (tester) async {
    await teams.save(_squad('a', 'Alpha', 11));
    await teams.save(_squad('b', 'Bravo', 11));
    await pump(tester);
    await openSlot(tester, 'Home');

    await tester.enterText(find.widgetWithText(TextField, 'Search teams'), 'bra');
    await tester.pump(_settle);

    expect(find.text('Bravo'), findsOneWidget);
    expect(find.text('Alpha'), findsNothing);
  });

  testWidgets('a failed team save does not stop the match', (tester) async {
    await teams.save(_squad('a', 'Alpha', 11));
    await teams.save(_squad('b', 'Bravo', 11));
    await pump(tester);
    await pickSavedTeam(tester, 'Home', 'Alpha');
    await pickSavedTeam(tester, 'Away', 'Bravo');

    teams.failSaves = true;
    await tapStart(tester);

    expect(matches.records, hasLength(1));
    expect(find.text('Start match'), findsNothing);
  });

  testWidgets('a pasted list adds names, brings back a benched player and skips repeats', (tester) async {
    await teams.save(_squad('a', 'Alpha', 13));
    await pump(tester);
    await openSlot(tester, 'Home');
    await tap(tester, find.text('Alpha'));

    await tap(tester, find.text('Paste a list'));
    await tester.enterText(find.byKey(const ValueKey('paste-list')), 'Alpha P12\nZed (c)\nalpha p1');
    await tester.pump(_settle);

    expect(find.text('ADDING · 2'), findsOneWidget);
    expect(find.text('Zed'), findsOneWidget, reason: 'New match takes names only, no marks');
    expect(find.text('1 name already in the team, left out.'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Add 2 players'));
    await settle(tester);
    expect(find.text('Done · 13 players'), findsOneWidget);
    expect(find.text('of 14'), findsOneWidget);
    expect(find.text('Zed'), findsOneWidget);
  });

  testWidgets("a fixture opens with each team's eleven from its last match", (tester) async {
    final alpha = _squad('a', 'Alpha', 12);
    final bravo = _squad('b', 'Bravo', 11);
    matches.records['m1'] = _played(_only(alpha, [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]), bravo, DateTime(2026, 11, 28));
    final tournament = Tournament(
      id: 't',
      name: 'Cup',
      teams: [alpha, bravo],
      oversPerInnings: 6,
      hasFinal: false,
      createdAt: DateTime(2026, 11, 1),
      fixtures: const [Fixture(id: 'f1', label: 'Match 1', teamAId: 'a', teamBId: 'b')],
    );
    await pump(
      tester,
      home: NewMatchScreen(
        fixture: FixtureMatch(tournament: tournament, fixture: tournament.fixtures.single, home: alpha, away: bravo),
      ),
    );
    await settle(tester);
    await tapStart(tester);

    final names = started().teamA.players.map((p) => p.name);
    expect(names, contains('Alpha P12'));
    expect(names, isNot(contains('Alpha P1')));
  });

  testWidgets('a fixture fixes the teams: no Change, and the slot opens the eleven', (tester) async {
    final alpha = _squad('a', 'Alpha', 12);
    final bravo = _squad('b', 'Bravo', 11);
    final tournament = Tournament(
      id: 't',
      name: 'Cup',
      teams: [alpha, bravo],
      oversPerInnings: 6,
      hasFinal: false,
      createdAt: DateTime(2026, 11, 1),
      fixtures: const [Fixture(id: 'f1', label: 'Match 1', teamAId: 'a', teamBId: 'b')],
    );
    await pump(
      tester,
      home: NewMatchScreen(
        fixture: FixtureMatch(tournament: tournament, fixture: tournament.fixtures.single, home: alpha, away: bravo),
      ),
    );

    expect(find.text('ALPHA'), findsOneWidget);
    expect(find.text('Change'), findsNothing);
    await openSlot(tester, 'Home');
    expect(find.text('of 12'), findsOneWidget);
  });
}
