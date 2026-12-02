import 'package:bnp_scorer/data/accounts.dart';
import 'package:bnp_scorer/data/demo_data.dart';
import 'package:bnp_scorer/data/match_record.dart';
import 'package:bnp_scorer/screens/player_profile_screen.dart';
import 'package:bnp_scorer/state/providers.dart';
import 'package:bnp_scorer/theme/app_theme.dart';
import 'package:bnp_scorer/widgets/match_card.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const _asha = Scorer(uid: 'u1', name: 'Asha Scorer');
final _now = DateTime.utc(2026, 11, 6);
final _start = DateTime.utc(2026, 1, 1);

/// A one-over match played [hoursIn] hours into the year: Asha (a1) hits
/// [runs], then rain. Finished unless [live].
MatchRecord _played(String id, int hoursIn, {int runs = 4, bool live = false}) {
  final at = _start.add(Duration(hours: hoursIn));
  final record = sampleRecord(id: id, overs: 1, events: [
    OpenersSelected(id: 'o', at: at, strikerId: 'a1', nonStrikerId: 'a2'),
    BowlerChanged(id: 'b', at: at, bowlerId: 'b1'),
    BallBowled(id: 'r', at: at, runsOffBat: runs, boundary: runs == 4 || runs == 6),
    if (!live) MatchAbandoned(id: 'x', at: at, reason: 'Rain'),
  ]);
  return MatchRecord(setup: record.setup, events: record.events, createdAt: at, updatedAt: at, publishedBy: 'u1');
}

/// Every number of a career, to compare two ways of counting it.
List<Object?> _numbers(PlayerStats s) => [
      s.name, s.teamId, s.teamName, s.matches,
      s.batting.innings, s.batting.notOuts, s.batting.runs, s.batting.balls, s.batting.fours, s.batting.sixes,
      s.batting.fifties, s.batting.hundreds, s.batting.ducks, s.batting.high?.runs, s.batting.high?.notOut,
      s.bowling.innings, s.bowling.legalBalls, s.bowling.runs, s.bowling.wickets, s.bowling.maidens, s.bowling.dots,
      s.bowling.wides, s.bowling.noBalls, s.bowling.best?.wickets, s.bowling.best?.runs,
      s.fielding.catches, s.fielding.stumpings, s.fielding.runOuts,
      s.mvpPoints, s.playerOfMatchAwards, s.hatTrickSixes, s.hatTrickWickets,
    ];

void main() {
  setUpAll(() => AppFonts.useGoogleFonts = false);

  late FakeCloudMatches cloud;
  late InMemoryMatchRepository local;

  setUp(() {
    cloud = FakeCloudMatches();
    local = InMemoryMatchRepository();
  });

  ProviderContainer container() {
    final c = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        matchRepositoryProvider.overrideWithValue(local),
        cloudMatchesProvider.overrideWithValue(cloud),
        playerDirectoryProvider.overrideWithValue(FakePlayerDirectory()),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<PlayerCareer> careerOfPlayer(ProviderContainer c, String playerId) async {
    c.listen(playerLinesProvider(playerId), (_, _) {});
    c.listen(playerCareerProvider(playerId), (_, _) {});
    await c.read(playerLinesProvider(playerId).future);
    return c.read(playerCareerProvider(playerId)).value!;
  }

  group('a career from the stored lines', () {
    test('is the career replaying every ball gives, for every player of the demo', () async {
      final demo = demoMatches(_now)..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      for (final record in demo) {
        await cloud.publish(record, _asha);
      }
      final book = computeStats(demo.map((m) => ScoringEngine.replay(m.setup, m.events)));
      expect(book.players.length, greaterThan(20));
      final c = container();
      for (final want in book.players) {
        final career = await careerOfPlayer(c, want.playerId);
        expect(career.matches.every((m) => !m.onPhone), isTrue);
        final got = careerOf(want.playerId, career.matches.map((m) => m.lines))!;
        expect(_numbers(got), _numbers(want), reason: want.name);
      }
    });

    test('counts a match on this phone once, as the phone has it', () async {
      await local.save(_played('both', 1));
      await cloud.publish(_played('both', 1), _asha);
      await cloud.publish(_played('theirs', 2), _asha);
      final career = await careerOfPlayer(container(), 'a1');
      expect(career.matches.map((m) => (m.lines.matchId, m.onPhone)), [('both', true), ('theirs', false)]);
      expect(career.hasOlder, isFalse);
    });

    test('leaves out a match still being played', () async {
      await cloud.publish(_played('done', 1), _asha);
      await cloud.publish(_played('live', 2, live: true), _asha);
      final career = await careerOfPlayer(container(), 'a1');
      expect(career.matches.map((m) => m.lines.matchId), ['done']);
    });
  });

  group('a long career', () {
    const more = 3;
    final total = PlayerLinesNotifier.pageSize + more;

    setUp(() async {
      for (var i = 0; i < total; i++) {
        await cloud.publish(_played('m$i', i), _asha);
      }
    });

    test('brings the latest matches first, and the older ones when asked', () async {
      final c = container();
      final first = await careerOfPlayer(c, 'a1');
      expect(first.matches, hasLength(PlayerLinesNotifier.pageSize));
      expect(first.matches.first.lines.matchId, 'm$more', reason: 'the three oldest are not here yet');
      expect(first.matches.last.lines.matchId, 'm${total - 1}');
      expect(first.hasOlder, isTrue);
      expect(cloud.linesReads, 1);

      expect(await c.read(playerLinesProvider('a1').notifier).loadOlder(), isNull);
      final all = c.read(playerCareerProvider('a1')).value!;
      expect(all.matches, hasLength(total));
      expect(all.matches.first.lines.matchId, 'm0');
      expect(all.hasOlder, isFalse);
      expect(careerOf('a1', all.matches.map((m) => m.lines))!.batting.runs, total * 4);

      // Nothing left to bring: asking again reads nothing.
      expect(await c.read(playerLinesProvider('a1').notifier).loadOlder(), isNull);
      expect(cloud.linesReads, 2);
    });

    test('keeps what is loaded and says so when the older ones cannot be read', () async {
      final c = container();
      await careerOfPlayer(c, 'a1');
      cloud.failReads = true;
      expect(await c.read(playerLinesProvider('a1').notifier).loadOlder(), contains('Could not load older matches'));
      final kept = c.read(playerCareerProvider('a1')).value!;
      expect(kept.matches, hasLength(PlayerLinesNotifier.pageSize));
      expect(kept.hasOlder, isTrue);
    });

    testWidgets('says how many are shown, and Load older matches adds the rest', (tester) async {
      tester.view
        ..physicalSize = const Size(1080, 2400)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          matchRepositoryProvider.overrideWithValue(local),
          tournamentRepositoryProvider.overrideWithValue(InMemoryTournamentRepository()),
          cloudMatchesProvider.overrideWithValue(cloud),
          playerDirectoryProvider.overrideWithValue(FakePlayerDirectory()),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const PlayerProfileScreen(playerId: 'a1')),
      ));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 400));
      }
      expect(find.text('Showing the latest 100 matches'), findsOneWidget);
      final button = find.byKey(const ValueKey('load-older-matches'));
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(button).width, lessThanOrEqualTo(360));

      await tester.ensureVisible(button);
      await tester.tap(button);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 400));
      }
      expect(find.text('Showing the latest 100 matches'), findsNothing);
      expect(button, findsNothing);
      expect(find.textContaining('$total matches'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group("a player's matches as a list", () {
    test('have those still being played, newest first, and none taken off the profile', () async {
      await cloud.publish(_played('done', 1), _asha);
      await cloud.publish(_played('live', 2, live: true), _asha);
      await local.save(_played('mine', 3));
      final c = container();
      c.listen(playerMatchCardsProvider('a1'), (_, _) {});
      final found = await c.read(playerMatchCardsProvider('a1').future);
      expect(found.matches.map((m) => (m.id, m.summary != null)), [('mine', true), ('live', false), ('done', false)]);
      expect(found.cloudMissed, isFalse);
      // The cards draw like the phone's own: the same data from both.
      final card = found.matches.last.card!;
      expect(MatchCardData.ofCard(card).status, card.status);
    });

    test('without the cloud, this phone only, and it says so', () async {
      await local.save(_played('mine', 3));
      cloud.failReads = true;
      final c = container();
      c.listen(playerMatchCardsProvider('a1'), (_, _) {});
      final found = await c.read(playerMatchCardsProvider('a1').future);
      expect(found.matches.map((m) => m.id), ['mine']);
      expect(found.cloudMissed, isTrue);
    });
  });
}
