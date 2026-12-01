import 'dart:typed_data';

import 'package:bnp_scorer/data/accounts.dart';
import 'package:bnp_scorer/data/photo_store.dart';
import 'package:bnp_scorer/screens/new_tournament_screen.dart';
import 'package:bnp_scorer/screens/tournament_screen.dart';
import 'package:bnp_scorer/screens/tournaments_screen.dart';
import 'package:bnp_scorer/state/providers.dart';
import 'package:bnp_scorer/theme/app_theme.dart';
import 'package:bnp_scorer/ui/format.dart';
import 'package:bnp_scorer/widgets/cup_details.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const _settle = Duration(milliseconds: 400);

Team _squad(String id, String name) => Team(
      id: id,
      name: name,
      players: [for (var i = 1; i <= 3; i++) Player(id: '$id-$i', name: '$name P$i')],
    );

Tournament _cup({String? city, BallType? ballType, String? logoUrl}) {
  final teams = [_squad('a', 'Alpha'), _squad('b', 'Bravo'), _squad('c', 'Charlie')];
  return Tournament(
    id: 't',
    name: 'Night Cup',
    oversPerInnings: 4,
    hasFinal: false,
    teams: teams,
    fixtures: roundRobinFixtures(teams),
    createdAt: DateTime.utc(2026, 12),
    city: city,
    ballType: ballType,
    logoUrl: logoUrl,
  );
}

void main() {
  setUpAll(() {
    AppFonts.useGoogleFonts = false;
    photosBaseForTesting = 'https://photos.example';
  });

  group('the words', () {
    test('a cup\'s dates, in one month, across months, and on one day', () {
      final day = DateTime(2026, 12, 10, 9);
      expect(cupDates((first: day, last: DateTime(2026, 12, 18, 17))), '10–18 Dec');
      expect(cupDates((first: DateTime(2026, 11, 28), last: DateTime(2026, 12, 3))), '28 Nov – 3 Dec');
      expect(cupDates((first: day, last: day.add(const Duration(hours: 3)))), '10 Dec');
    });

    test('what a cup is at a glance, leaving out what is not known', () {
      expect(cupFacts(_cup()), '');
      expect(cupFacts(_cup(city: 'Marthandam', ballType: BallType.tennis)), 'Marthandam · Tennis ball');
      final dated = _cup(ballType: BallType.leather);
      final withDate = dated.withFixtureDate(dated.fixtures.first.id, DateTime(2026, 12, 10, 9));
      expect(cupFacts(withDate), 'Leather ball · 10 Dec');
    });
  });

  group('on screen', () {
    late InMemoryTeamRepository teams;
    late InMemoryTournamentRepository tournaments;
    late FakePhotoStore photos;

    setUp(() {
      teams = InMemoryTeamRepository();
      tournaments = InMemoryTournamentRepository();
      photos = FakePhotoStore();
    });

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(_settle);
      }
    }

    Future<void> pump(WidgetTester tester, Widget home, {bool signedIn = false}) async {
      tester.view
        ..physicalSize = const Size(1080, 6000)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          matchRepositoryProvider.overrideWithValue(InMemoryMatchRepository()),
          teamRepositoryProvider.overrideWithValue(teams),
          tournamentRepositoryProvider.overrideWithValue(tournaments),
          if (signedIn) ...[
            accountsProvider.overrideWithValue(FakeAccounts(signedIn: const Scorer(uid: 'u1', name: 'Asha'))),
            photoStoreProvider.overrideWithValue(photos),
            devicePhotosProvider.overrideWithValue(FakeDevicePhotos(next: Uint8List.fromList([1, 2, 3]))),
          ],
        ],
        child: MaterialApp(theme: AppTheme.light(), home: home),
      ));
      await settle(tester);
    }

    testWidgets('New tournament saves the town and ball, and a second tap clears the ball', (tester) async {
      for (final (id, name) in [('a', 'Alpha'), ('b', 'Bravo'), ('c', 'Charlie')]) {
        await teams.save(_squad(id, name));
      }
      await pump(tester, const NewTournamentScreen());
      await tester.enterText(find.byType(TextField).first, 'Night Cup');
      await tester.enterText(find.byKey(const ValueKey('cup-city')), ' Marthandam ');
      await tester.tap(find.text('Leather ball'));
      await tester.pump();
      await tester.tap(find.text('Leather ball'));
      await tester.pump();
      await tester.tap(find.text('Tennis ball'));
      await tester.pump();
      expect(find.text('Add logo'), findsNothing, reason: 'a logo needs an account and the photos service');
      for (final name in ['Alpha', 'Bravo', 'Charlie']) {
        await tester.tap(find.text(name));
      }
      await tester.pump(_settle);
      await tester.tap(find.text('Create tournament'));
      await settle(tester);

      final saved = tournaments.tournaments.values.single;
      expect(saved.city, 'Marthandam');
      expect(saved.ballType, BallType.tennis);
      expect(saved.logoUrl, isNull);
      expect(find.byKey(const ValueKey('cup-facts')), findsOneWidget);
      expect(find.text('Marthandam · Tennis ball'), findsOneWidget, reason: 'the cup page says it under the name');
      expect(tester.takeException(), isNull);
    });

    testWidgets('signed in, a logo uploads under the cup\'s own id before it is saved', (tester) async {
      for (final (id, name) in [('a', 'Alpha'), ('b', 'Bravo'), ('c', 'Charlie')]) {
        await teams.save(_squad(id, name));
      }
      await pump(tester, const NewTournamentScreen(), signedIn: true);
      await tester.enterText(find.byType(TextField).first, 'Night Cup');
      await tester.tap(find.text('Add logo'));
      await settle(tester);
      expect(photos.logos, hasLength(1));
      expect(find.text('Change logo'), findsOneWidget);
      for (final name in ['Alpha', 'Bravo', 'Charlie']) {
        await tester.tap(find.text(name));
      }
      await tester.pump(_settle);
      await tester.tap(find.text('Create tournament'));
      await settle(tester);

      final saved = tournaments.tournaments.values.single;
      expect(photos.logos.keys.single, saved.id, reason: 'the logo is keyed by the cup that keeps it');
      expect(saved.logoUrl, 'https://photos.example/img/teams/me/${saved.id}.img?v=1');
      expect(saved.publishedBy, 'u1');
    });

    testWidgets('a failed logo upload says why and keeps the form', (tester) async {
      photos.failWith = 'That photo is too large.';
      await pump(tester, const NewTournamentScreen(), signedIn: true);
      await tester.tap(find.text('Add logo'));
      await settle(tester);
      expect(find.text('That photo is too large.'), findsOneWidget);
      expect(find.text('Add logo'), findsOneWidget);
    });

    testWidgets('Cup details changes the town, ball and logo of a cup already made', (tester) async {
      await tournaments.save(_cup(city: 'Nagercoil', ballType: BallType.tennis));
      await pump(tester, const TournamentScreen(tournamentId: 't'), signedIn: true);
      expect(find.text('Nagercoil · Tennis ball'), findsOneWidget);
      final prizes = find.text('Prizes');
      await tester.ensureVisible(prizes);
      await tester.tap(prizes);
      await settle(tester);
      await tester.tap(find.text('Add details'));
      await settle(tester);

      expect(find.text('Cup details'), findsOneWidget);
      expect(find.text('ABOUT THE CUP'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('cup-city')), 'Kuzhithurai');
      await tester.tap(find.text('Tennis ball'), warnIfMissed: false);
      await tester.pump();
      await tester.tap(find.text('Add logo'));
      await settle(tester);
      await tester.tap(find.text('Save'));
      await settle(tester);

      final saved = tournaments.tournaments['t']!;
      expect(saved.city, 'Kuzhithurai');
      expect(saved.ballType, isNull, reason: 'tapping the chosen ball again cleared it');
      expect(saved.logoUrl, 'https://photos.example/img/teams/me/t.img?v=1');
      expect(find.text('Kuzhithurai'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Tournaments list shows the logo at its size and the facts', (tester) async {
      await tournaments.save(_cup(city: 'Marthandam', ballType: BallType.tennis, logoUrl: 'https://photos.example/img/teams/me/t.img'));
      await tournaments.save(Tournament.fromJson({
        ..._cup().toJson(),
        'id': 't2',
        'name': 'Plain Cup',
        'logoUrl': 'https://elsewhere.example/img/teams/x.img',
      }));
      await pump(tester, const TournamentsScreen());

      expect(find.text('Marthandam · Tennis ball'), findsOneWidget);
      final logos = find.byType(CupLogo);
      expect(logos, findsNWidgets(2));
      expect(tester.getSize(logos.first), const Size(48, 48));
      expect(find.byType(Image), findsOneWidget, reason: 'a logo from anywhere but our photos service is not loaded');
      expect(find.byIcon(Icons.emoji_events_rounded), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
