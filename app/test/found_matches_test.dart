import 'package:bnp_scorer/data/accounts.dart';
import 'package:bnp_scorer/data/cloud_matches.dart';
import 'package:bnp_scorer/data/demo_data.dart';
import 'package:bnp_scorer/data/match_record.dart';
import 'package:bnp_scorer/data/pavilion_people.dart';
import 'package:bnp_scorer/state/providers.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const _asha = Scorer(uid: 'u1', name: 'Asha Scorer');
const _ravi = Scorer(uid: 'ravi', name: 'Ravi');
final _start = DateTime.utc(2026, 1, 1);

/// A one-over match [hoursIn] hours into the year, Lions (a) v Tigers (b):
/// a four, then rain. At [ground], with [umpires], if given.
MatchRecord _played(String id, int hoursIn, {String? ground, List<Umpire> umpires = const []}) {
  final at = _start.add(Duration(hours: hoursIn));
  final record = sampleRecord(id: id, overs: 1, events: [
    OpenersSelected(id: 'o', at: at, strikerId: 'a1', nonStrikerId: 'a2'),
    BowlerChanged(id: 'b', at: at, bowlerId: 'b1'),
    BallBowled(id: 'r', at: at, runsOffBat: 4, boundary: true),
    MatchAbandoned(id: 'x', at: at, reason: 'Rain'),
  ]);
  final setup = MatchSetup.fromJson({
    ...record.setup.toJson(),
    'groundId': ?ground,
    if (umpires.isNotEmpty) 'umpires': [for (final u in umpires) u.toJson()],
  });
  return MatchRecord(setup: setup, events: record.events, createdAt: at, updatedAt: at, publishedBy: 'u1');
}

/// Every number of a team's record, to compare two ways of counting it.
List<Object?> _numbers(TeamStats t) => [
      t.teamId, t.name, t.won, t.lost, t.tied, t.noResults, t.runsFor, t.runsAgainst,
      t.oversFaced, t.oversBowled, t.highest, t.lowest, t.form.join(','),
    ];

void main() {
  late FakeCloudMatches cloud;
  late InMemoryMatchRepository local;

  setUp(() {
    cloud = FakeCloudMatches();
    local = InMemoryMatchRepository();
  });

  ProviderContainer container({bool withCloud = true}) {
    final c = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        matchRepositoryProvider.overrideWithValue(local),
        cloudMatchesProvider.overrideWithValue(withCloud ? cloud : null),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  group("a team's stats from the stored lines", () {
    test('are the numbers replaying every ball gives, for every team of the demo', () async {
      final demo = demoMatches(DateTime.utc(2026, 11, 6))..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      for (final record in demo) {
        await cloud.publish(record, _ravi);
      }
      final want = computeStats(demo.map((m) => ScoringEngine.replay(m.setup, m.events)));
      expect(want.teams.length, greaterThan(3));
      final c = container();
      for (final team in want.teams) {
        final provider = teamLinesProvider(team.teamId);
        c.listen(provider, (_, _) {});
        final found = await c.read(provider.future);
        expect(found.cloudMissed, isFalse);
        expect(found.matches.every((m) => !m.onPhone), isTrue);
        final got = statsOfLines(found.matches.map((m) => m.lines)).teams.firstWhere((t) => t.teamId == team.teamId);
        expect(_numbers(got), _numbers(team), reason: team.name);
      }
    });

    test('count a match on this phone once, as the phone has it, oldest first', () async {
      await local.save(_played('both', 1));
      await cloud.publish(_played('both', 1), _asha);
      await cloud.publish(_played('theirs', 2), _ravi);
      final c = container();
      c.listen(teamLinesProvider('a'), (_, _) {});
      final found = await c.read(teamLinesProvider('a').future);
      expect(found.matches.map((m) => (m.lines.matchId, m.onPhone)), [('both', true), ('theirs', false)]);
    });

    test("offline, only this phone's matches count, and it says so", () async {
      await local.save(_played('mine', 1));
      await cloud.publish(_played('theirs', 2), _ravi);
      cloud.failReads = true;
      final c = container();
      c.listen(teamLinesProvider('a'), (_, _) {});
      final found = await c.read(teamLinesProvider('a').future);
      expect(found.cloudMissed, isTrue);
      expect(found.matches.map((m) => m.lines.matchId), ['mine']);
    });
  });

  group('match lists from the stored cards', () {
    test("a team's matches: this phone's and everyone's, newest first, each once", () async {
      await local.save(_played('both', 1));
      await cloud.publish(_played('both', 1), _asha);
      await cloud.publish(_played('theirs', 3), _ravi);
      final c = container();
      c.listen(teamMatchesProvider('b'), (_, _) {});
      final found = await c.read(teamMatchesProvider('b').future);
      expect(found.matches.map((m) => (m.id, m.summary != null, m.card != null)), [
        ('theirs', false, true),
        ('both', true, false),
      ]);
      expect(cloud.cardQueries, [(MatchesOf.team, 'b')]);
    });

    test("a ground's matches are the ones played there", () async {
      await cloud.publish(_played('here', 1, ground: 'g1'), _ravi);
      await cloud.publish(_played('elsewhere', 2, ground: 'g2'), _ravi);
      await cloud.publish(_played('nowhere', 3), _ravi);
      final c = container();
      c.listen(groundMatchesProvider('g1'), (_, _) {});
      final found = await c.read(groundMatchesProvider('g1').future);
      expect(found.matches.map((m) => m.id), ['here']);
    });

    test('a scorer has the matches they published; an umpire those that name them', () async {
      const listed = Umpire(name: 'Ravi', uid: 'ravi');
      await cloud.publish(_played('by-asha', 1, umpires: [listed]), _asha);
      await cloud.publish(_played('by-ravi', 2), _ravi);
      await cloud.publish(_played('typed', 3, umpires: [const Umpire(name: 'Ravi')]), _asha);
      final c = container();
      for (final (key, want) in [
        ((PavilionRole.scorer, 'u1'), ['typed', 'by-asha']),
        ((PavilionRole.scorer, 'ravi'), ['by-ravi']),
        ((PavilionRole.umpire, 'ravi'), ['by-asha']),
      ]) {
        c.listen(personMatchesProvider(key), (_, _) {});
        c.listen(matchesDoneProvider(key), (_, _) {});
        expect((await c.read(personMatchesProvider(key).future)).matches.map((m) => m.id), want, reason: '$key');
        expect(await c.read(matchesDoneProvider(key).future), want.length, reason: '$key');
      }
    });

    test('a match on this phone is not listed for a Pavilion person until it is published', () async {
      await local.save(_played('only-here', 1));
      final c = container();
      const key = (PavilionRole.scorer, 'u1');
      c.listen(personMatchesProvider(key), (_, _) {});
      expect((await c.read(personMatchesProvider(key).future)).matches, isEmpty);
    });

    test('without the cloud, only this phone; when it cannot be read, it says so', () async {
      await local.save(_played('mine', 1, ground: 'g1'));
      await cloud.publish(_played('theirs', 2, ground: 'g1'), _ravi);
      final offline = container(withCloud: false);
      offline.listen(groundMatchesProvider('g1'), (_, _) {});
      final alone = await offline.read(groundMatchesProvider('g1').future);
      expect([alone.cloudMissed, alone.matches.map((m) => m.id).toList()], [false, ['mine']]);
      expect(await offline.read(matchesDoneProvider((PavilionRole.scorer, 'ravi')).future), isNull);

      cloud.failReads = true;
      final failing = container();
      failing.listen(groundMatchesProvider('g1'), (_, _) {});
      final missed = await failing.read(groundMatchesProvider('g1').future);
      expect([missed.cloudMissed, missed.matches.map((m) => m.id).toList()], [true, ['mine']]);
    });
  });

  test('a card counts the balls of an innings from its overs', () {
    final card = serverCardOf(PublishedMatch(record: _played('m', 1), ownerUid: 'u1', ownerName: 'Asha'))!;
    expect(card.ballsIn(card.innings.single), 1);
    CardInnings at(String overs) => (number: 1, battingTeamId: 'a', score: '0/0', overs: overs, runs: 0);
    expect([card.ballsIn(at('0')), card.ballsIn(at('7')), card.ballsIn(at('10.3'))], [0, 42, 63]);
  });
}
