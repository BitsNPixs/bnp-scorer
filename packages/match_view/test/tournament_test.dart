import 'dart:convert';

import 'package:cricket_engine/cricket_engine.dart';
import 'package:match_view/match_view.dart';
import 'package:test/test.dart';

Team _team(String id, String name) => Team(
      id: id,
      name: name,
      logoUrl: id == 'b' ? 'https://photos.example/$id.jpg' : null,
      players: [for (var i = 1; i <= 3; i++) Player(id: '$id$i', name: '$name $i')],
    );

final _teams = [_team('a', 'Lions'), _team('b', 'Tigers'), _team('c', 'Kings')];

/// A one-over league of three with a final, Lions part paid.
Tournament _cup() => _undated().withPaid('a', 500).withFixtureDate(_undated().fixtures.first.id, DateTime.utc(2026, 12, 5, 10));

Tournament _undated() => Tournament(
      id: 'cup',
      name: 'Night Cup',
      oversPerInnings: 1,
      hasFinal: true,
      teams: _teams,
      fixtures: roundRobinFixtures(_teams),
      createdAt: DateTime.utc(2026, 12, 1),
      venue: 'Marina Ground',
      city: 'Chennai',
      ballType: BallType.tennis,
      prizes: const [Prize(title: 'Winner', reward: '₹10,000')],
      entryFee: 2000,
      rules: 'Tennis ball',
    );

/// [fixture]'s match: each side bats an over, scoring [first] then [second]
/// off every ball until the match ends. Stops after [balls] balls if given.
MatchState _match(Tournament cup, Fixture fixture, int first, int second, {int? balls}) {
  final setup = MatchSetup(
    id: 'match-${fixture.id}',
    teamA: cup.teamById(fixture.teamAId),
    teamB: cup.teamById(fixture.teamBId),
    rules: MatchRules(oversPerInnings: 1),
    tossWinnerId: fixture.teamAId,
    tossDecision: TossDecision.bat,
  );
  final events = <MatchEvent>[];
  final at = DateTime.utc(2026, 12, 5, 10);
  var state = ScoringEngine.replay(setup, events);
  var bowled = 0;
  while (!state.isCompleted && (balls == null || bowled < balls)) {
    final innings = state.current;
    final MatchEvent next;
    switch (state.phase) {
      case MatchPhase.awaitingOpeners || MatchPhase.inningsBreak:
        final side = state.phase == MatchPhase.inningsBreak
            ? setup.opponentOf(innings.battingTeamId)
            : setup.teamById(innings.battingTeamId);
        next = OpenersSelected(
            id: 'e${events.length}', at: at, strikerId: side.players[0].id, nonStrikerId: side.players[1].id);
      case MatchPhase.awaitingBowler:
        next = BowlerChanged(id: 'e${events.length}', at: at, bowlerId: innings.eligibleBowlerIds.last);
      default:
        final runs = state.innings.length == 1 ? first : second;
        next = BallBowled(id: 'e${events.length}', at: at, runsOffBat: runs, boundary: runs >= 4);
        bowled++;
    }
    state = ScoringEngine.apply(setup, events, next);
    events.add(next);
  }
  return state;
}

/// The league played: Lions beat Tigers and Kings, Tigers beat Kings. With
/// [withFinal], Lions then beat Tigers in the final.
TournamentProgress _played({bool withFinal = false, int? ballsOfLast}) {
  var cup = _cup();
  final states = <String, MatchState>{};
  void play(Fixture fixture, int first, int second, {int? balls}) {
    final state = _match(cup, fixture, first, second, balls: balls);
    cup = cup.withMatch(fixture.id, state.setup.id);
    states[state.setup.id] = state;
  }

  final league = cup.fixtures.toList();
  // Home sides bat first: 4s against 1s is a home win, 1s against 4s an away win.
  for (final (i, fixture) in league.indexed) {
    final homeWins = (fixture.teamAId.compareTo(fixture.teamBId) < 0);
    play(fixture, homeWins ? 4 : 1, homeWins ? 1 : 4, balls: i == league.length - 1 ? ballsOfLast : null);
  }
  if (withFinal) {
    final next = progressOf(cup, states).nextRound.single;
    cup = cup.withFixtures([next]);
    play(cup.fixtures.last, next.teamAId == 'a' ? 6 : 1, next.teamAId == 'a' ? 1 : 6);
  }
  return progressOf(cup, states);
}

Json _json(Json view) => jsonDecode(jsonEncode(view)) as Json;
List<Json> _list(Object? value) => (value! as List<Object?>).cast<Json>();

void main() {
  group('a tournament card', () {
    test('says what the cup is and that nothing has started', () {
      final card = tournamentCard(progressOf(_cup(), const {}));
      expect(card, {
        'v': tournamentViewVersion,
        'id': 'cup',
        'name': 'Night Cup',
        'format': 'league',
        'oversPerInnings': 1,
        'venue': 'Marina Ground',
        'city': 'Chennai',
        'logoUrl': null,
        'ballType': 'tennis',
        'ballTypeLabel': 'Tennis ball',
        'createdAt': '2026-12-01T00:00:00.000Z',
        'dates': {'first': '2026-12-05T10:00:00.000Z', 'last': '2026-12-05T10:00:00.000Z'},
        'teamCount': 3,
        'stage': 'upcoming',
        'finished': 0,
        'total': 4,
        'champion': null,
      });
    });

    test('is underway from the first ball and finished with a champion', () {
      final during = tournamentCard(_played(ballsOfLast: 2));
      expect([during['stage'], during['finished'], during['champion']], ['underway', 2, null]);
      final after = tournamentCard(_played(withFinal: true));
      expect([after['stage'], after['finished'], after['total']], ['finished', 4, 4]);
      expect(after['champion'], {'id': 'a', 'name': 'Lions'});
    });
  });

  group('a tournament view', () {
    test('carries the card, the teams, the prizes, and never who has paid', () {
      final progress = _played(withFinal: true);
      final view = _json(tournamentView(progress));
      for (final MapEntry(:key, :value) in tournamentCard(progress).entries) {
        expect(view[key], value, reason: key);
      }
      expect(view['teams'], [
        {'id': 'a', 'name': 'Lions', 'logoUrl': null},
        {'id': 'b', 'name': 'Tigers', 'logoUrl': 'https://photos.example/b.jpg'},
        {'id': 'c', 'name': 'Kings', 'logoUrl': null},
      ]);
      expect(view['prizes'], [
        {'title': 'Winner', 'reward': '₹10,000'},
      ]);
      expect([view['entryFee'], view['rules'], view['legs']], [2000, 'Tennis ball', 1]);
      expect(progress.tournament.paidBy('a'), 500);
      expect(jsonEncode(view), isNot(contains('paid')));
    });

    test('a finished fixture has its match as the match card reads; one being played is only marked', () {
      final progress = _played(ballsOfLast: 2);
      final fixtures = _list(tournamentView(progress)['fixtures']);
      expect(fixtures.map((f) => f['label']), ['Match 1', 'Match 2', 'Match 3']);
      for (final (i, item) in progress.fixtures.indexed) {
        expect(fixtures[i]['matchId'], item.fixture.matchId);
        expect([fixtures[i]['teamAId'], fixtures[i]['teamBId']], [item.fixture.teamAId, item.fixture.teamBId]);
        expect(fixtures[i]['knockout'], isFalse);
      }
      for (final i in [0, 1]) {
        expect(fixtures[i]['match'], matchCard(progress.fixtures[i].match!));
        expect(fixtures[i].containsKey('live'), isFalse);
      }
      expect((fixtures[0]['match']! as Json)['status'], contains('won by'));
      // Its score would be out of date by the next ball.
      expect([fixtures[2]['live'], fixtures[2]['match']], [true, null]);
      expect(fixtures[0]['scheduledAt'], '2026-12-05T10:00:00.000Z');
      // Two balls further on, nothing in the view has changed.
      expect(jsonEncode(tournamentView(_played(ballsOfLast: 4))), jsonEncode(tournamentView(progress)));

      final fresh = _list(tournamentView(progressOf(_cup(), const {}))['fixtures']);
      expect(fresh.map((f) => f['match']), everyElement(isNull));
    });

    test('the table is in the order and with the numbers the engine gives', () {
      final progress = _played();
      final table = _list(tournamentView(progress)['tables']).single;
      expect(table['name'], isNull);
      final rows = _list(table['rows']);
      expect(rows.map((r) => r['name']), ['Lions', 'Tigers', 'Kings']);
      for (final (i, team) in progress.tables.single.teams.indexed) {
        expect(
          [rows[i]['played'], rows[i]['won'], rows[i]['lost'], rows[i]['points'], rows[i]['netRunRate']],
          [team.played, team.won, team.lost, team.points, team.netRunRate],
        );
        expect(rows[i]['netRunRateText'], signedDecimal(team.netRunRate));
      }
      expect(rows[0]['netRunRateText'], startsWith('+'));
      expect(rows[0]['form'], ['won', 'won']);
    });

    test('the bracket names a side before it is known, then the team, then the winner', () {
      Json finalOf(TournamentProgress progress) => _list(tournamentView(progress)['bracket']).single;
      final before = finalOf(progressOf(_cup(), const {}));
      expect(before, {
        'id': 'final',
        'label': 'Final',
        'round': 'Final',
        'a': {'teamId': null, 'name': '1st in the table'},
        'b': {'teamId': null, 'name': '2nd in the table'},
        'winnerTeamId': null,
      });
      final ready = finalOf(_played());
      expect([ready['a'], ready['b'], ready['winnerTeamId']], [
        {'teamId': 'a', 'name': 'Lions'},
        {'teamId': 'b', 'name': 'Tigers'},
        null,
      ]);
      expect(finalOf(_played(withFinal: true))['winnerTeamId'], 'a');
    });

    test('names the player of the tournament once the title is decided', () {
      expect(tournamentView(_played())['playerOfTheTournament'], isNull);
      final progress = _played(withFinal: true);
      final best = progress.playerOfTheTournament!;
      expect(tournamentView(progress)['playerOfTheTournament'],
          {'id': best.playerId, 'name': best.name, 'teamName': best.teamName});
    });

    test('a knockout cup has no table, and marks the side drawn straight into a later round', () {
      final cup = Tournament(
        id: 'ko',
        name: 'Knockout',
        oversPerInnings: 1,
        hasFinal: true,
        format: TournamentFormat.knockout,
        teams: _teams,
        fixtures: knockoutFixtures([for (final t in _teams) t.id]),
        createdAt: DateTime.utc(2026),
      );
      final view = tournamentView(progressOf(cup, const {}));
      expect(view['format'], 'knockout');
      expect(_list(view['bracket']).map((g) => g['id']), [for (final g in cup.bracket) g.id]);
      expect(view['tables'], isEmpty);
      // Three teams: one semi-final, and the third waits in the final.
      final byes = [
        for (final game in _list(view['bracket']))
          for (final side in ['a', 'b'])
            if ((game[side]! as Json)['bye'] == true) '${game['id']}: ${(game[side]! as Json)['name']}',
      ];
      expect(byes, hasLength(1));
      expect(byes.single, startsWith('$finalFixtureId: '));
    });
  });

  group('the stats of a tournament', () {
    test('read back from JSON are the same numbers, in the same leaderboard orders', () {
      final book = _played(withFinal: true).book;
      final stored = _json(statsBookJson(book));
      final back = parseStatsBook(stored);
      expect(jsonEncode(statsBookJson(back)), jsonEncode(stored));
      expect(back.matches, book.matches);
      final leaders = stored['leaders']! as Json;
      List<String> ids(List<PlayerStats> list) => [for (final p in list) p.playerId];
      expect(leaders['batting'], ids(book.batters));
      expect(leaders['bowling'], ids(book.bowlers));
      expect(leaders['mvp'], ids(book.mvp));
      expect(leaders['boundaries'], ids(book.boundaryHitters));
      expect([ids(back.batters), ids(back.bowlers), ids(back.mvp), ids(back.boundaryHitters)],
          [ids(book.batters), ids(book.bowlers), ids(book.mvp), ids(book.boundaryHitters)]);
      expect(ids(book.batters), isNotEmpty);
    });

    test('carry the words a page shows: best score, best bowling, overs', () {
      final book = _played(withFinal: true).book;
      final players = _list(statsBookJson(book)['players']);
      final top = players.firstWhere((p) => p['id'] == book.batters.first.playerId);
      final bat = top['bat']! as Json;
      expect(bat['highText'], highScoreText(book.batters.first.batting.high));
      expect(bat['runs'], book.batters.first.batting.runs);
      final bowler = players.firstWhere((p) => p['id'] == book.bowlers.first.playerId);
      final bowl = bowler['bowl']! as Json;
      expect([bowl['overs'], bowl['bestText']],
          [book.bowlers.first.bowling.oversText, bestBowlingText(book.bowlers.first.bowling.best)]);
    });

    test('an empty book, and rows stored without the optional numbers, still read', () {
      final empty = parseStatsBook(_json(statsBookJson(progressOf(_cup(), const {}).book)));
      expect([empty.isEmpty, empty.players, empty.teams.length], [true, isEmpty, 3]);
      final team = parseTeamStats({'teamId': 'a', 'name': 'Lions', 'won': 1, 'lost': 0, 'form': ['won', 'someday']});
      expect([team.played, team.points > 0, team.form], [1, true, [MatchOutcome.won]]);
    });
  });
}
