import 'dart:convert';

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
        expect(match?['status'], item.match == null ? null : matchStatus(item.match!), reason: item.fixture.label);
      }
      expect((view['champion'] as Json?)?['id'], progress.championId, reason: cup.name);
      expect((view['bracket']! as List<Object?>).length, cup.bracket.length, reason: cup.name);
      expect(jsonEncode(view), isNot(contains('"paid"')));
    }
  });
}
