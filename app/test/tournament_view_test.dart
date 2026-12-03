import 'dart:convert';

import 'package:bnp_scorer/data/cup_page.dart';
import 'package:bnp_scorer/data/demo_data.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:match_view/match_view.dart';

import 'fakes.dart';

/// Every number of a player, to compare two ways of getting them.
List<Object?> _numbers(PlayerStats p) => [
      p.playerId, p.name, p.teamId, p.teamName, p.matches, p.mvpPoints, p.playerOfMatchAwards,
      p.hatTrickSixes, p.hatTrickWickets,
      p.batting.innings, p.batting.notOuts, p.batting.runs, p.batting.balls, p.batting.fours, p.batting.sixes,
      p.batting.fifties, p.batting.hundreds, p.batting.ducks, p.batting.high?.runs, p.batting.high?.notOut,
      p.bowling.innings, p.bowling.legalBalls, p.bowling.runs, p.bowling.wickets, p.bowling.maidens,
      p.bowling.dots, p.bowling.wides, p.bowling.noBalls, p.bowling.best?.wickets, p.bowling.best?.runs,
      p.fielding.catches, p.fielding.stumpings, p.fielding.runOuts,
    ];

List<Object?> _teamNumbers(TeamStats t) => [
      t.teamId, t.name, t.won, t.lost, t.tied, t.noResults, t.runsFor, t.runsAgainst,
      t.oversFaced, t.oversBowled, t.highest, t.lowest, t.points, t.netRunRate, t.form.join(','),
    ];

void main() {
  // The demo's cups are leagues of every shape: one table, two groups home
  // and away, semi-finals, a tied final. A knockout cup's view is tested in
  // packages/match_view.
  final now = DateTime.utc(2026, 12, 3);
  final states = {
    for (final m in demoMatches(now)) m.setup.id: ScoringEngine.replay(m.setup, m.events),
  };

  test("every demo cup's stored view gives back the numbers the phone works out", () {
    final cups = demoTournaments(now);
    expect(cups.length, greaterThan(3));
    expect(cups.any((c) => c.groups.length == 2 && c.bracket.length > 1), isTrue);
    for (final cup in cups) {
      final progress = progressOf(cup, states);
      final made = tournamentView(progress);
      checkStorable(made);
      final view = jsonDecode(jsonEncode(made)) as Json;

      final book = parseStatsBook(view['stats']! as Json);
      expect(book.matches, progress.book.matches, reason: cup.name);
      expect(book.players.map(_numbers), progress.book.players.map(_numbers), reason: cup.name);
      expect(book.teams.map(_teamNumbers), progress.book.teams.map(_teamNumbers), reason: cup.name);
      expect(book.batters.map((p) => p.playerId), progress.book.batters.map((p) => p.playerId), reason: cup.name);
      expect(book.bowlers.map((p) => p.playerId), progress.book.bowlers.map((p) => p.playerId), reason: cup.name);
      expect(book.mvp.map((p) => p.playerId), progress.book.mvp.map((p) => p.playerId), reason: cup.name);

      final tables = (view['tables']! as List<Object?>).cast<Json>();
      expect(tables.length, cup.isKnockout ? 0 : progress.tables.length, reason: cup.name);
      for (final (i, table) in tables.indexed) {
        expect(table['name'], progress.tables[i].name);
        expect(
          (table['rows']! as List<Object?>).cast<Json>().map(parseTeamStats).map(_teamNumbers),
          progress.tables[i].teams.map(_teamNumbers),
          reason: '${cup.name} ${table['name']}',
        );
      }

      final fixtures = (view['fixtures']! as List<Object?>).cast<Json>();
      expect(fixtures.length, progress.fixtures.length);
      for (final (i, item) in progress.fixtures.indexed) {
        final match = fixtures[i]['match'] as Json?;
        expect(match?['status'], item.isFinished ? matchStatus(item.match!) : null, reason: item.fixture.label);
      }
      expect((view['champion'] as Json?)?['id'], progress.championId, reason: cup.name);
      expect((view['bracket']! as List<Object?>).length, cup.bracket.length, reason: cup.name);
      expect(jsonEncode(view), isNot(contains('"paid"')));
    }
  });

  test("a cup's page says what the organiser's phone knows, made there or read from storage", () {
    for (final cup in demoTournaments(now)) {
      final progress = progressOf(cup, states);
      final made = tournamentView(progress);
      for (final page in [parseCupPage(made), parseCupPage(jsonDecode(jsonEncode(made)) as Json)]) {
        expect([page.id, page.name, page.city, page.logoUrl, page.ballLabel],
            [cup.id, cup.name, cup.city, cup.logoUrl, cup.ballType?.label]);
        expect(page.dates, cup.dateRange);
        expect(page.championName, progress.championId == null ? null : cup.teamById(progress.championId!).name);
        expect(page.bestPlayer, progress.playerOfTheTournament?.name);
        expect(
          [for (final f in page.fixtures) (f.id, f.label, f.teamA, f.teamB, f.scheduledAt, f.venue, f.matchId)],
          [
            for (final f in progress.fixtures.map((i) => i.fixture))
              (f.id, f.label, cup.teamById(f.teamAId).name, cup.teamById(f.teamBId).name, f.scheduledAt, f.venue, f.matchId),
          ],
          reason: cup.name,
        );
        expect(
          [for (final f in page.fixtures) (f.live, f.result, f.unneeded)],
          [
            for (final i in progress.fixtures)
              (
                i.match != null && !i.isFinished,
                i.isFinished ? matchStatus(i.match!) : null,
                progress.unneededDeciders.contains(i.fixture.id),
              ),
          ],
          reason: cup.name,
        );
        expect(page.tables.map((t) => t.name), progress.tables.map((t) => t.name));
        expect(
          [for (final g in page.bracket) (g.id, g.label, g.round, g.a.teamId, g.b.teamId, g.winnerTeamId)],
          [
            for (final g in cup.bracket)
              (g.id, g.label, g.round, progress.bracketTeams[g.id]?.$1, progress.bracketTeams[g.id]?.$2, progress.winners[g.id]),
          ],
          reason: cup.name,
        );
        expect([for (final p in page.prizes) (p.title, p.reward)], [for (final p in cup.prizes) (p.title, p.reward)]);
        expect([page.entryFee, page.rules], [cup.entryFee, cup.rules]);
        expect(page.book.matches, progress.book.matches);
      }
    }
  });

  test('a page from a newer version is refused, never half shown', () {
    final view = tournamentView(progressOf(demoTournaments(now).first, states));
    expect(() => parseCupPage({...view, 'v': tournamentViewVersion + 1}), throwsFormatException);
    expect(parseCupPage({...view, 'someNewField': 1}).id, view['id']);
  });
}
