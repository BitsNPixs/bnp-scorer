import 'package:bnp_scorer/data/accounts.dart';
import 'package:bnp_scorer/data/app_settings.dart';
import 'package:bnp_scorer/data/cloud_cups.dart';
import 'package:bnp_scorer/data/pavilion_organisers.dart';
import 'package:bnp_scorer/screens/organisers_screen.dart';
import 'package:bnp_scorer/screens/settings_screen.dart';
import 'package:bnp_scorer/screens/watch_tournament_screen.dart';
import 'package:bnp_scorer/state/providers.dart';
import 'package:bnp_scorer/theme/app_theme.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

const _settle = Duration(milliseconds: 400);
const _asha = Scorer(uid: 'asha', name: 'Asha Organiser');
const _ravi = Scorer(uid: 'ravi', name: 'Ravi Kumar');

Team _team(String id) =>
    Team(id: id, name: 'Team $id', players: [Player(id: '$id-1', name: '$id One'), Player(id: '$id-2', name: '$id Two')]);

/// A three-team league, made on [made], its first game on [firstGame] if set.
Tournament _cup(String id, String name, {required DateTime made, DateTime? firstGame, String? city, int teams = 3}) {
  final list = [for (var i = 0; i < teams; i++) _team('$id$i')];
  var t = Tournament(
    id: id,
    name: name,
    oversPerInnings: 6,
    hasFinal: false,
    teams: list,
    fixtures: roundRobinFixtures(list),
    createdAt: made,
    city: city,
  );
  if (firstGame != null) t = t.withFixtureDate(t.fixtures.first.id, firstGame);
  return t;
}

PublishedTournament _published(Tournament t, Scorer owner) =>
    PublishedTournament(tournament: t, ownerUid: owner.uid, ownerName: owner.name);

void main() {
  setUpAll(() => AppFonts.useGoogleFonts = false);

  group('organisers from cups', () {
    final nightCup = _cup('n', 'Night Cup', made: DateTime(2026, 11, 1), firstGame: DateTime(2026, 12, 10), city: 'Marthandam');
    final dayCup = _cup('d', 'Day Cup', made: DateTime(2026, 10, 1), city: 'Nagercoil', teams: 4);
    final rainCup = _cup('r', 'Rain Cup', made: DateTime(2026, 9, 1), city: 'Marthandam');
    final raviCup = _cup('v', 'Ravi Trophy', made: DateTime(2026, 11, 20));

    test('one per organiser, the most recently active first, cups newest first', () {
      final organisers = organisersOf([
        _published(dayCup, _asha),
        _published(raviCup, _ravi),
        _published(nightCup, _asha),
        _published(rainCup, _asha),
      ]);
      expect(organisers.map((o) => o.uid), ['asha', 'ravi'], reason: 'the Night Cup plays on 10 Dec, after Ravi made his');
      final asha = organisers.first;
      expect(asha.cups.map((c) => c.tournament.name), ['Night Cup', 'Day Cup', 'Rain Cup']);
      expect(asha.towns, ['Marthandam', 'Nagercoil'], reason: 'the town with most cups first');
      expect(asha.teams, 10);
      expect(asha.lastActive, DateTime(2026, 12, 10));
      expect(organisers.last.towns, isEmpty);
      expect(organiserTowns(organisers.last), 'Town not given');
    });

    test('a deleted account\'s cups are left out, and the latest name is used', () {
      final organisers = organisersOf([
        PublishedTournament(tournament: dayCup, ownerUid: deletedOwnerUid, ownerName: 'An organiser'),
        PublishedTournament(tournament: rainCup, ownerUid: 'asha', ownerName: 'Asha'),
        _published(nightCup, _asha),
      ]);
      expect(organisers, hasLength(1));
      expect(organisers.single.name, 'Asha Organiser');
      expect(organisersOf(const []), isEmpty);
    });

    test('the latest cup is on now, soon, or some time ago', () {
      final running = organisersOf([_published(nightCup, _asha)]).single;
      final ten = DateTime(2026, 12, 10);
      final later = nightCup.withFixtureDate(nightCup.fixtures[1].id, DateTime(2026, 12, 14));
      final spread = organisersOf([_published(later, _asha)]).single;
      expect(latestCupText(spread, DateTime(2026, 12, 12)), 'On now');
      expect(latestCupText(spread, DateTime(2026, 12, 1)), 'Soon');
      expect(latestCupText(running, ten.add(const Duration(days: 21))), '3w');
      final undated = organisersOf([_published(raviCup, _ravi)]).single;
      expect(latestCupText(undated, DateTime(2026, 11, 20, 12)), 'Today');
    });

    test('search by the start of a name or a town', () {
      final organisers = organisersOf([_published(nightCup, _asha), _published(raviCup, _ravi)]);
      expect(searchOrganisers(organisers, '').length, 2);
      expect(searchOrganisers(organisers, 'mart').map((o) => o.uid), ['asha']);
      expect(searchOrganisers(organisers, 'rav').map((o) => o.uid), ['ravi']);
      expect(searchOrganisers(organisers, 'kochi'), isEmpty);
    });
  });

  group('on screen', () {
    late FakeCloudCups cups;

    setUp(() => cups = FakeCloudCups());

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
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appSettingsProvider.overrideWithValue(AppSettings(prefs)),
          cloudCupsProvider.overrideWithValue(cups),
          cloudGroundsProvider.overrideWithValue(FakeCloudGrounds()),
          clockProvider.overrideWithValue(() => DateTime(2026, 12, 12)),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: home),
      ));
      await settle(tester);
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await settle(tester);
    }

    testWidgets('the Pavilion lists organisers, searches them and opens one with their cups', (tester) async {
      await cups.publishTournament(
          _cup('n', 'Night Cup', made: DateTime(2026, 11, 1), firstGame: DateTime(2026, 12, 10), city: 'Marthandam'), _asha);
      await cups.publishTournament(_cup('d', 'Day Cup', made: DateTime(2026, 10, 1), teams: 4), _asha);
      await cups.publishTournament(_cup('v', 'Ravi Trophy', made: DateTime(2026, 11, 20)), _ravi);
      await pump(tester, const SettingsScreen());

      await tap(tester, find.text('Organisers'));
      expect(find.byType(OrganisersScreen), findsOneWidget);
      expect(find.text('Asha Organiser'), findsOneWidget);
      expect(find.text('Ravi Kumar'), findsOneWidget);
      expect(find.text('Latest: Night Cup'), findsOneWidget);
      final ashaCard = find.byKey(const ValueKey('organiser:asha'));
      expect(find.descendant(of: ashaCard, matching: find.text('2')), findsOneWidget);
      expect(find.descendant(of: ashaCard, matching: find.text('cups')), findsOneWidget);
      expect(tester.getSize(ashaCard).height, lessThan(110), reason: 'a compact card');

      await tester.enterText(find.byType(TextField), 'marth');
      await settle(tester);
      expect(find.text('Ravi Kumar'), findsNothing);
      expect(find.text('Asha Organiser'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'nobody here');
      await settle(tester);
      expect(find.text('No organiser matches. Try another name or town.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '');
      await settle(tester);

      await tap(tester, ashaCard);
      expect(find.byType(OrganiserPageScreen), findsOneWidget);
      expect(find.text('Organiser · Marthandam'), findsOneWidget);
      expect(find.text('Cups run'), findsOneWidget);
      expect(find.text('7'), findsOneWidget, reason: '3 + 4 teams entered');
      expect(find.text('CUPS · 2'), findsOneWidget);
      expect(find.text('Night Cup'), findsOneWidget);
      expect(find.text('3 teams · 0 of 3 played'), findsOneWidget);
      expect(find.text('Marthandam · 10 Dec'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tap(tester, find.byKey(const ValueKey('cup:n')));
      expect(find.byType(WatchTournamentScreen), findsOneWidget);
    });

    testWidgets('with no cups yet, it says how to be listed', (tester) async {
      await pump(tester, const OrganisersScreen());
      expect(find.text('No cups published yet. Run one from + › New tournament, signed in.'), findsOneWidget);
    });

    testWidgets('an organiser\'s page reads all their cups, beyond the list\'s window', (tester) async {
      final old = _cup('o', 'Old Cup', made: DateTime(2025, 1, 1));
      await cups.publishTournament(old, _asha);
      await cups.publishTournament(_cup('n', 'Night Cup', made: DateTime(2026, 11, 1)), _asha);
      final fromList = Organiser(uid: 'asha', name: 'Asha Organiser', cups: [
        _published(_cup('n', 'Night Cup', made: DateTime(2026, 11, 1)), _asha),
      ]);
      await pump(tester, OrganiserPageScreen(organiser: fromList));
      expect(find.text('CUPS · 2'), findsOneWidget);
      expect(find.text('Old Cup'), findsOneWidget);
      expect(find.text('Night Cup'), findsOneWidget);
    });
  });
}
