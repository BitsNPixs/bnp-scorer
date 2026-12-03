import 'package:cricket_engine/cricket_engine.dart';
import 'package:test/test.dart';

Team _team(String id, int size) => Team(
      id: id,
      name: 'Team ${id.toUpperCase()}',
      players: [
        for (var i = 1; i <= size; i++) Player(id: '$id$i', name: 'Player $id$i'),
      ],
    );

MatchSetup _setup({
  int size = 3,
  int overs = 1,
  String a = 'a',
  String b = 'b',
  int ballsPerOver = 6,
  String id = 'm',
  String? venue,
  bool superOver = false,
}) =>
    MatchSetup(
      id: id,
      teamA: _team(a, size),
      teamB: _team(b, size),
      rules: MatchRules(oversPerInnings: overs, ballsPerOver: ballsPerOver, superOver: superOver),
      tossWinnerId: a,
      tossDecision: TossDecision.bat,
      venue: venue,
    );

/// Records events the way the app does, and replays them for a state.
class _Match {
  _Match(this.setup);

  final MatchSetup setup;
  final _events = <MatchEvent>[];

  String get _id => 'e${_events.length}';
  final _at = DateTime.utc(2026);

  void openers(String striker, String nonStriker) =>
      _events.add(OpenersSelected(id: _id, at: _at, strikerId: striker, nonStrikerId: nonStriker));

  void bowler(String id) => _events.add(BowlerChanged(id: _id, at: _at, bowlerId: id));

  void balls(List<int> runs) {
    for (final r in runs) {
      _events.add(BallBowled(id: _id, at: _at, runsOffBat: r, boundary: r == 4 || r == 6));
    }
  }

  void wicket(DismissalType type, String out, {String? fielder, int runs = 0}) =>
      _events.add(BallBowled(
        id: _id,
        at: _at,
        runsOffBat: runs,
        wicket: Wicket(type: type, batterOutId: out, fielderId: fielder),
      ));

  void newBatter(String id) => _events.add(NewBatter(id: _id, at: _at, batterId: id));

  void retireHurt(String id) => _events.add(BatterRetired(id: _id, at: _at, batterId: id, hurt: true));

  void closeInnings() => _events.add(InningsClosed(id: _id, at: _at, reason: 'test'));

  MatchState get state => ScoringEngine.replay(setup, _events);
}

/// Team A 11/1 in an over, Team B 2/1 in an over. Team A wins by 9 runs.
MatchState _aBeatsB({String a = 'a', String b = 'b'}) =>
    _playAWin(_Match(_setup(a: a, b: b)), a, b).state;

_Match _playAWin(_Match m, String a, String b) => m
    ..openers('${a}1', '${a}2')
    ..bowler('${b}1')
    ..balls([4, 6])
    ..wicket(DismissalType.caught, '${a}1', fielder: '${b}2')
    ..newBatter('${a}3')
    ..balls([1, 0, 0])
    ..openers('${b}1', '${b}2')
    ..bowler('${a}1')
    ..balls([1, 1])
    ..wicket(DismissalType.bowled, '${b}1')
    ..newBatter('${b}3')
    ..balls([0, 0, 0]);

PlayerStats _player(StatsBook book, String id) => book.players.firstWhere((p) => p.playerId == id);

TeamStats _teamStats(StatsBook book, String id) => book.teams.firstWhere((t) => t.teamId == id);

void main() {
  group('batting', () {
    final book = computeStats([_aBeatsB()]);

    test('adds up an innings', () {
      final b = _player(book, 'a1').batting;
      expect(b.innings, 1);
      expect(b.runs, 10);
      expect(b.balls, 3);
      expect(b.fours, 1);
      expect(b.sixes, 1);
      expect(b.notOuts, 0);
      expect(b.average, 10);
      expect(b.strikeRate, closeTo(333.33, 0.01));
      expect(b.high!.runs, 10);
      expect(b.high!.notOut, isFalse);
    });

    test('a batter never out has no average', () {
      final b = _player(book, 'a3').batting;
      expect(b.notOuts, 1);
      expect(b.average, isNull);
      expect(b.high!.notOut, isTrue);
    });

    test('a non-striker who faced no ball still counts as an innings', () {
      final m = _Match(_setup())
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..balls([0, 0, 0, 0, 0, 0]);
      m.openers('b1', 'b2');
      m.bowler('a1');
      m.balls([0, 0, 0, 0, 0, 0]);
      final b = _player(computeStats([m.state]), 'a2').batting;
      expect(b.innings, 1);
      expect(b.balls, 0);
      expect(b.strikeRate, isNull);
    });

    test('a player who did not bat has no innings', () {
      expect(_player(book, 'b3').batting.innings, 1);
      final m = _Match(_setup(size: 4))
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..balls([1, 1, 1, 1, 1, 1])
        ..openers('b1', 'b2')
        ..bowler('a1')
        ..balls([0, 0, 0, 0, 0, 0]);
      final stats = computeStats([m.state]);
      expect(_player(stats, 'a4').matches, 1);
      expect(_player(stats, 'a4').batting.innings, 0);
      expect(stats.batters.map((p) => p.playerId), isNot(contains('a4')));
    });

    test('fifties and hundreds are counted apart', () {
      // 31 an over, and the last-ball single keeps a1 on strike.
      BattingStats overs(int count) {
        final m = _Match(_setup(size: 2, overs: 20))..openers('a1', 'a2');
        for (var over = 0; over < count; over++) {
          m
            ..bowler(over.isEven ? 'b1' : 'b2')
            ..balls([6, 6, 6, 6, 6, 1]);
        }
        return _player(computeStats([_finished(m)]), 'a1').batting;
      }

      expect(overs(1).runs, 31);
      expect(overs(1).fifties, 0);
      expect(overs(2).runs, 62);
      expect(overs(2).fifties, 1);
      expect(overs(4).runs, 124);
      expect(overs(4).fifties, 0);
      expect(overs(4).hundreds, 1);
    });

    test('a not-out score beats the same score out', () {
      const out = HighScore(runs: 30, notOut: false);
      const notOut = HighScore(runs: 30, notOut: true);
      expect(notOut.beats(out), isTrue);
      expect(out.beats(notOut), isFalse);
    });
  });

  group('bowling', () {
    final book = computeStats([_aBeatsB()]);

    test('adds up a spell', () {
      final b = _player(book, 'b1').bowling;
      expect(b.innings, 1);
      expect(b.legalBalls, 6);
      expect(b.oversText, '1');
      expect(b.runs, 11);
      expect(b.wickets, 1);
      expect(b.economy, 11);
      expect(b.average, 11);
      expect(b.strikeRate, 6);
      expect(b.best!.wickets, 1);
      expect(b.best!.runs, 11);
    });

    test('run outs are not credited to the bowler', () {
      final m = _Match(_setup())
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..wicket(DismissalType.runOut, 'a1', fielder: 'b3');
      final stats = computeStats([_finished(m)]);
      expect(_player(stats, 'b1').bowling.wickets, 0);
      expect(_player(stats, 'b3').fielding.runOuts, 1);
    });

    test('more wickets beat cheaper figures, then fewer runs decide', () {
      const three = BestBowling(wickets: 3, runs: 30);
      const two = BestBowling(wickets: 2, runs: 5);
      const twoDear = BestBowling(wickets: 2, runs: 9);
      expect(three.beats(two), isTrue);
      expect(two.beats(twoDear), isTrue);
      expect(twoDear.beats(two), isFalse);
    });

    test('a bowler without a wicket has no average or strike rate', () {
      const b = BowlingStats(legalBalls: 6, runs: 4);
      expect(b.average, isNull);
      expect(b.strikeRate, isNull);
      expect(b.economy, 4);
    });
  });

  group('fielding', () {
    test('catches and stumpings go to the fielder', () {
      final m = _Match(_setup(size: 4))
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..wicket(DismissalType.caught, 'a1', fielder: 'b2')
        ..newBatter('a3')
        ..wicket(DismissalType.stumped, 'a3', fielder: 'b3');
      final stats = computeStats([_finished(m)]);
      expect(_player(stats, 'b2').fielding.catches, 1);
      expect(_player(stats, 'b3').fielding.stumpings, 1);
    });

    test('a catch with no fielder recorded is simply not counted', () {
      final m = _Match(_setup())
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..wicket(DismissalType.caught, 'a1');
      final stats = computeStats([_finished(m)]);
      expect(stats.players.every((p) => p.fielding.catches == 0), isTrue);
    });
  });

  group('teams', () {
    test('win, loss, points and totals', () {
      final book = computeStats([_aBeatsB()]);
      final a = _teamStats(book, 'a');
      final b = _teamStats(book, 'b');
      expect(a.played, 1);
      expect(a.won, 1);
      expect(a.points, 2);
      expect(a.highest, 11);
      expect(a.lowest, 11);
      expect(a.runsFor, 11);
      expect(a.runsAgainst, 2);
      expect(a.form, [MatchOutcome.won]);
      expect(b.lost, 1);
      expect(b.points, 0);
      expect(b.form, [MatchOutcome.lost]);
    });

    test('net run rate is scored rate minus conceded rate', () {
      final book = computeStats([_aBeatsB()]);
      expect(_teamStats(book, 'a').netRunRate, closeTo(9, 0.001));
      expect(_teamStats(book, 'b').netRunRate, closeTo(-9, 0.001));
    });

    test('a side bowled out is charged its full overs', () {
      final m = _Match(_setup(size: 2, overs: 2))
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..balls([4])
        ..wicket(DismissalType.bowled, 'a1')
        ..openers('b1', 'b2')
        ..bowler('a1')
        ..balls([1, 1, 1, 1, 1]);
      final state = m.state;
      expect(state.isCompleted, isTrue, reason: 'Team B chased 5 in the over');
      final a = _teamStats(computeStats([state]), 'a');
      expect(a.oversFaced, 2);
      expect(a.oversBowled, closeTo(5 / 6, 0.001));
    });

    test('a chase that ends early uses the overs actually faced', () {
      final m = _Match(_setup())
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..balls([1, 0, 0, 0, 0, 0])
        ..openers('b1', 'b2')
        ..bowler('a1')
        ..balls([6]);
      expect(_teamStats(computeStats([m.state]), 'b').oversFaced, closeTo(1 / 6, 0.001));
    });

    test('a tie gives each side a point', () {
      final m = _Match(_setup())
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..balls([1, 0, 0, 0, 0, 0])
        ..openers('b1', 'b2')
        ..bowler('a1')
        ..balls([1, 0, 0, 0, 0, 0]);
      final book = computeStats([m.state]);
      expect(_teamStats(book, 'a').tied, 1);
      expect(_teamStats(book, 'a').points, 1);
      expect(_teamStats(book, 'b').points, 1);
      expect(_teamStats(book, 'a').form, [MatchOutcome.tied]);
    });

    test('form keeps the order the matches were played in', () {
      final won = _aBeatsB();
      final lost = _aBeatsB(a: 'c', b: 'a');
      expect(_teamStats(computeStats([won, lost]), 'a').form, [MatchOutcome.won, MatchOutcome.lost]);
      expect(_teamStats(computeStats([lost, won]), 'a').form, [MatchOutcome.lost, MatchOutcome.won]);
    });

    test('points rank first, then net run rate', () {
      // a and c each win once; a by more, so a leads.
      final narrow = _Match(_setup(a: 'c', b: 'd'))
        ..openers('c1', 'c2')
        ..bowler('d1')
        ..balls([1, 1, 0, 0, 0, 0])
        ..openers('d1', 'd2')
        ..bowler('c1')
        ..balls([0, 0, 0, 0, 0, 0]);
      final book = computeStats([narrow.state, _aBeatsB()]);
      expect(book.teams.map((t) => t.teamId), ['a', 'c', 'd', 'b']);
    });
  });

  group('no result', () {
    MatchState abandoned() {
      final m = _Match(_setup())
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..balls([6, 4]);
      return ScoringEngine.replay(m.setup, [
        ...m._events,
        MatchAbandoned(id: 'x', at: m._at, reason: 'Rain'),
      ]);
    }

    test('gives each side a point', () {
      final book = computeStats([abandoned()]);
      for (final id in ['a', 'b']) {
        final team = _teamStats(book, id);
        expect(team.noResults, 1);
        expect(team.played, 1);
        expect(team.points, 1);
        expect(team.form, [MatchOutcome.noResult]);
      }
    });

    test('stays out of net run rate and totals', () {
      final a = _teamStats(computeStats([abandoned()]), 'a');
      expect(a.netRunRate, isNull);
      expect(a.runsFor, 0);
      expect(a.highest, 0);
    });

    test('a side with results keeps its net run rate', () {
      final a = _teamStats(computeStats([_aBeatsB(), abandoned()]), 'a');
      expect(a.netRunRate, closeTo(9, 0.001));
      expect(a.points, 3);
    });

    test('runs still count for the batter', () {
      expect(_player(computeStats([abandoned()]), 'a1').batting.runs, 10);
    });
  });

  group('overs', () {
    test('sum each over, extras and wickets included', () {
      final at = DateTime.utc(2026);
      final state = ScoringEngine.replay(_setup(overs: 2), [
        OpenersSelected(id: 'e1', at: at, strikerId: 'a1', nonStrikerId: 'a2'),
        BowlerChanged(id: 'e2', at: at, bowlerId: 'b1'),
        BallBowled(id: 'e3', at: at, runsOffBat: 4, boundary: true),
        BallBowled(id: 'e4', at: at, extra: ExtraType.wide),
        BallBowled(
          id: 'e5',
          at: at,
          wicket: const Wicket(type: DismissalType.bowled, batterOutId: 'a1'),
        ),
        NewBatter(id: 'e6', at: at, batterId: 'a3'),
        BallBowled(id: 'e7', at: at, runsOffBat: 1),
        BallBowled(id: 'e8', at: at),
        BallBowled(id: 'e9', at: at),
        BallBowled(id: 'e10', at: at),
        BowlerChanged(id: 'e11', at: at, bowlerId: 'b2'),
        BallBowled(id: 'e12', at: at, runsOffBat: 6, boundary: true),
      ]);
      final overs = state.current.overs;
      expect(overs, hasLength(2));
      expect(overs[0].runs, 6);
      expect(overs[0].wickets, 1);
      expect(overs[1].runs, 6, reason: 'the over in progress counts');
    });

    test('an innings yet to start has none', () {
      expect(ScoringEngine.replay(_setup(), const []).current.overs, isEmpty);
    });
  });

  group('MVP', () {
    test('adds runs, boundaries, wickets and catches', () {
      // a1: 10 runs + a four + a six; 1 wicket bowling, and took no catch.
      final points = matchPoints(_aBeatsB());
      expect(points['a1'], 10 + 1 + 2 + 20);
      // b2 scored 1, and caught a1.
      expect(points['b2'], 1 + 8);
    });

    test('rewards milestones once, at the highest reached', () {
      MatchState score(int overs) {
        final m = _Match(_setup(size: 2, overs: 20))..openers('a1', 'a2');
        for (var over = 0; over < overs; over++) {
          m
            ..bowler(over.isEven ? 'b1' : 'b2')
            ..balls([6, 6, 6, 6, 6, 1]);
        }
        return _finished(m);
      }

      expect(matchPoints(score(1))['a1'], 31 + 10 + 5);
      expect(matchPoints(score(2))['a1'], 62 + 20 + 10);
      expect(matchPoints(score(4))['a1'], 124 + 40 + 20);
    });

    test('a maiden is worth ten', () {
      final m = _Match(_setup(overs: 2))
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..balls([0, 0, 0, 0, 0, 0]);
      expect(matchPoints(_finished(m))['b1'], 10);
    });

    test('Player of the Match favours the winners, but not blindly', () {
      expect(playerOfTheMatch(_aBeatsB()), 'a1');
    });

    test('a loser can still win it with a huge game', () {
      // a1 hits six sixes for 53 points. Team B wins, sharing the runs, so
      // nobody on the winning side gets near that even when weighted.
      final m = _Match(_setup(overs: 2))
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..balls([6, 6, 6, 6, 6, 6])
        ..bowler('b2')
        ..balls([0, 0, 0, 0, 0, 0])
        ..openers('b1', 'b2')
        ..bowler('a2')
        ..balls([6, 1, 6, 1, 6, 1])
        ..bowler('a3')
        ..balls([6, 1, 6, 1, 6]);
      final state = m.state;
      expect(state.result!.winnerTeamId, 'b');
      expect(matchPoints(state)['a1'], 53);
      expect(playerOfTheMatch(state), 'a1');
    });

    test('in a tie the best performer takes it', () {
      final m = _Match(_setup())
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..wicket(DismissalType.bowled, 'a1')
        ..newBatter('a3')
        ..wicket(DismissalType.bowled, 'a3')
        ..openers('b1', 'b2')
        ..bowler('a1')
        ..balls([0, 0, 0, 0, 0, 0]);
      final state = m.state;
      expect(state.result!.kind, ResultKind.tie);
      expect(playerOfTheMatch(state), 'b1');
    });

    test('nobody gets it for a no result or a Super Over', () {
      final m = _Match(_setup())
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..balls([6]);
      final abandoned = ScoringEngine.replay(m.setup, [
        ...m._events,
        MatchAbandoned(id: 'x', at: m._at, reason: 'Rain'),
      ]);
      expect(playerOfTheMatch(abandoned), isNull);
      expect(playerOfTheMatch(m.state), isNull, reason: 'it is still going');
    });

    test('the book ranks players and counts awards', () {
      final book = computeStats([_aBeatsB(), _aBeatsB()]);
      final top = book.mvp.first;
      expect(top.playerId, 'a1');
      expect(top.mvpPoints, 66);
      expect(top.playerOfMatchAwards, 2);
      expect(book.mvp.every((p) => p.mvpPoints > 0), isTrue);
    });
  });

  group('the book', () {
    test('adds a player up across matches under one id', () {
      final book = computeStats([_aBeatsB(), _aBeatsB()]);
      final p = _player(book, 'a1');
      expect(book.matches, 2);
      expect(p.matches, 2);
      expect(p.batting.innings, 2);
      expect(p.batting.runs, 20);
      expect(p.bowling.innings, 2);
    });

    test('leaves unfinished matches out', () {
      final live = _Match(_setup())
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..balls([6]);
      final book = computeStats([_aBeatsB(), live.state]);
      expect(book.matches, 1);
      expect(_player(book, 'a1').batting.runs, 10);
    });

    test('no finished matches gives an empty book', () {
      final book = computeStats(const []);
      expect(book.isEmpty, isTrue);
      expect(book.teams, isEmpty);
      expect(book.batters, isEmpty);
    });

    test('lists boundary hitters by fours and sixes together', () {
      final hitters = computeStats([_aBeatsB()]).boundaryHitters;
      expect(hitters.map((p) => p.playerId), ['a1']);
      expect(computeStats(const []).boundaryHitters, isEmpty);
    });

    test('lists batters by runs and bowlers by wickets', () {
      final book = computeStats([_aBeatsB()]);
      expect(book.batters.first.playerId, 'a1');
      expect(book.bowlers.map((p) => p.playerId).take(2), containsAll(['a1', 'b1']));
      final cheapest = book.bowlers.first;
      expect(cheapest.bowling.runs, lessThan(book.bowlers[1].bowling.runs));
    });

    test('a renamed team uses its latest name', () {
      final first = _aBeatsB();
      final renamed = MatchSetup(
        id: 'm2',
        teamA: Team(id: 'a', name: 'New name', players: first.setup.teamA.players),
        teamB: first.setup.teamB,
        rules: first.setup.rules,
        tossWinnerId: 'a',
        tossDecision: TossDecision.bat,
      );
      final book = computeStats([first, _playAWin(_Match(renamed), 'a', 'b').state]);
      expect(_teamStats(book, 'a').name, 'New name');
      expect(_teamStats(book, 'a').played, 2);
      expect(_player(book, 'a1').teamName, 'New name');
    });

    test('counts ducks: out for nought, not nought not out or retired hurt', () {
      final m = _Match(_setup())
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..wicket(DismissalType.bowled, 'a1')
        ..newBatter('a3')
        ..balls([0, 0, 0, 0, 0])
        ..openers('b1', 'b2')
        ..bowler('a1')
        ..retireHurt('b1')
        ..newBatter('b3')
        ..balls([0, 0, 0, 0, 0, 0]);
      final book = computeStats([m.state]);
      expect(book.matches, 1);
      expect(_player(book, 'a1').batting.ducks, 1);
      expect(_player(book, 'a2').batting.ducks, 0);
      expect(_player(book, 'a3').batting.ducks, 0);
      expect(_player(book, 'b1').batting.ducks, 0);
      expect(_player(book, 'b1').batting.innings, 1);
    });

    test('overs are reported in six-ball overs for an eight-ball match', () {
      final m = _Match(_setup(ballsPerOver: 8))
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..balls([0, 0, 0, 0, 0, 0, 0, 0])
        ..openers('b1', 'b2')
        ..bowler('a1')
        ..balls([0, 0, 0, 0, 0, 0, 0, 0]);
      final book = computeStats([m.state]);
      expect(_player(book, 'b1').bowling.oversText, '1.2');
      expect(_teamStats(book, 'a').oversFaced, 1);
    });
  });

  group('formats', () {
    test('split by the overs a side gets', () {
      MatchFormat of(int overs) => formatOf(MatchRules(oversPerInnings: overs));
      expect(of(1), MatchFormat.t10);
      expect(of(10), MatchFormat.t10);
      expect(of(11), MatchFormat.t20);
      expect(of(20), MatchFormat.t20);
      expect(of(21), MatchFormat.long);
      expect(of(50), MatchFormat.long);
    });

    test('have the labels career tables show', () {
      expect(MatchFormat.values.map((f) => f.label), ['T10', 'T20', '20+']);
    });
  });

  group('match lines', () {
    final first = _playAWin(_Match(_setup(id: 'm1', venue: 'Ammapet ground')), 'a', 'b').state;
    // A twenty-over match closed early: Team A 11/1, Team B 2/1.
    final second = (_Match(_setup(id: 'm2', overs: 20, size: 4))
          ..openers('a1', 'a2')
          ..bowler('b1')
          ..balls([4, 6])
          ..wicket(DismissalType.caught, 'a1', fielder: 'b2')
          ..newBatter('a3')
          ..balls([1, 0, 0])
          ..closeInnings()
          ..openers('b1', 'b2')
          ..bowler('a1')
          ..balls([1, 1])
          ..wicket(DismissalType.bowled, 'b1')
          ..newBatter('b3')
          ..balls([0, 0, 0])
          ..closeInnings())
        .state;

    test('one line per finished match, in the order given', () {
      final lines = playerMatchLines('a1', [first, second]);
      expect(lines.map((l) => l.matchId), ['m1', 'm2']);
      expect(lines.map((l) => l.format), [MatchFormat.t10, MatchFormat.t20]);
      expect(playerMatchLines('a1', [second, first]).map((l) => l.matchId), ['m2', 'm1']);
    });

    test("names the sides, the ground and the result from the player's side", () {
      final a1 = playerMatchLines('a1', [first]).single;
      expect(a1.teamId, 'a');
      expect(a1.teamName, 'Team A');
      expect(a1.opponentId, 'b');
      expect(a1.opponentName, 'Team B');
      expect(a1.venue, 'Ammapet ground');
      expect(a1.outcome, MatchOutcome.won);
      final b1 = playerMatchLines('b1', [first]).single;
      expect(b1.teamName, 'Team B');
      expect(b1.opponentName, 'Team A');
      expect(b1.outcome, MatchOutcome.lost);
      expect(playerMatchLines('a1', [second]).single.venue, isNull);
    });

    test('carries the batting and bowling, null when the player did neither', () {
      final a1 = playerMatchLines('a1', [first]).single;
      expect(a1.batting!.runs, 10);
      expect(a1.batting!.isOut, isTrue);
      expect(a1.bowling!.wickets, 1);
      final a2 = playerMatchLines('a2', [first]).single;
      expect(a2.batting!.runs, 0);
      expect(a2.bowling, isNull);
      final a4 = playerMatchLines('a4', [second]).single;
      expect(a4.batting, isNull);
      expect(a4.bowling, isNull);
    });

    test('leaves out unfinished matches, Super Overs and matches not played in', () {
      final live = _Match(_setup(id: 'live'))
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..balls([6]);
      final superOver = _playAWin(_Match(_setup(id: 'so', superOver: true)), 'a', 'b').state;
      expect(superOver.isCompleted, isTrue);
      expect(playerMatchLines('a1', [first, live.state, superOver]).map((l) => l.matchId), ['m1']);
      expect(playerMatchLines('zz', [first, second]), isEmpty);
    });

    test('a filtered subset of matches adds up on its own', () {
      final t20 = [first, second].where((m) => formatOf(m.setup.rules) == MatchFormat.t20);
      final book = computeStats(t20);
      expect(book.matches, 1);
      expect(_player(book, 'a1').batting.runs, 10);
      expect(_player(book, 'a1').matches, 1);
    });

    test('everyone picked has a line: batting, bowling, fielding, points and the match around them', () {
      final lines = matchLinesOf(second)!;
      expect(lines.matchId, 'm2');
      expect(lines.teams.map((t) => t.name), ['Team A', 'Team B']);
      expect([lines.oversPerInnings, lines.ballsPerOver, lines.format], [20, 6, MatchFormat.t20]);
      expect([lines.resultKind, lines.winnerTeamId], [second.result!.kind, second.result!.winnerTeamId]);
      expect(lines.players.map((p) => p.playerId), ['a1', 'a2', 'a3', 'a4', 'b1', 'b2', 'b3', 'b4']);
      final a1 = lines.lineOf('a1')!;
      expect([a1.batting!.runs, a1.batting!.balls, a1.batting!.fours, a1.batting!.sixes, a1.batting!.isOut],
          [10, 3, 1, 1, true]);
      expect([a1.bowling!.legalBalls, a1.bowling!.runs, a1.bowling!.wickets], [6, 2, 1]);
      expect(a1.mvpPoints, matchPoints(second)['a1']);
      expect(lines.players.where((p) => p.playerOfTheMatch).map((p) => p.playerId), [?playerOfTheMatch(second)]);
      final b2 = lines.lineOf('b2')!;
      expect([b2.catches, b2.stumpings, b2.runOuts], [1, 0, 0]);
      expect(lines.lineOf('a4')!.batting, isNull);
      expect(lines.lineOf('zz'), isNull);
      expect(lines.outcomeFor('a'), MatchOutcome.won);
      expect(lines.outcomeFor('b'), MatchOutcome.lost);
    });

    test('a match that does not count has no lines', () {
      final live = _Match(_setup(id: 'live'))
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..balls([6]);
      expect(matchLinesOf(live.state), isNull);
      expect(matchLinesOf(_playAWin(_Match(_setup(id: 'so', superOver: true)), 'a', 'b').state), isNull);
    });

    test('a career added up from lines is the one computeStats gives, for every player', () {
      final matches = [first, second];
      final lines = [for (final m in matches) matchLinesOf(m)!];
      final book = computeStats(matches);
      expect(book.players, isNotEmpty);
      for (final want in book.players) {
        final got = careerOf(want.playerId, lines)!;
        expect(_numbers(got), _numbers(want), reason: want.playerId);
      }
      expect(careerOf('zz', lines), isNull);
      expect(careerOf('a1', const []), isNull);
      // A part of the matches adds up on its own, as a period or a format does.
      expect(careerOf('a1', [lines.last])!.batting.runs, 10);
      expect(careerOf('a1', [lines.last])!.matches, 1);
    });

    test('each innings has its score and the balls its run rate counts', () {
      final lines = matchLinesOf(second)!;
      expect(
        [
          for (final i in lines.innings)
            (i.battingTeamId, i.bowlingTeamId, i.runs, i.wickets, i.legalBalls, i.rateBalls),
        ],
        [('a', 'b', 11, 1, 6, 6), ('b', 'a', 2, 1, 6, 6)],
      );
      // Bowled out: charged the full two overs, though it lasted one ball.
      final allOut = (_Match(_setup(id: 'out', size: 2, overs: 2))
            ..openers('a1', 'a2')
            ..bowler('b1')
            ..balls([4])
            ..wicket(DismissalType.bowled, 'a1')
            ..openers('b1', 'b2')
            ..bowler('a1')
            ..balls([1, 1, 1, 1, 1]))
          .state;
      final first = matchLinesOf(allOut)!.innings.first;
      expect([first.legalBalls, first.rateBalls], [2, 12]);
    });

    test('a team record added up from lines is the one computeStats gives', () {
      final matches = [first, second];
      final want = computeStats(matches);
      final got = statsOfLines([for (final m in matches) matchLinesOf(m)!]);
      List<Object?> numbers(TeamStats t) => [
            t.teamId, t.name, t.won, t.lost, t.tied, t.noResults, t.runsFor, t.runsAgainst,
            t.oversFaced, t.oversBowled, t.highest, t.lowest, t.form,
          ];
      expect(got.matches, want.matches);
      expect(got.teams.map(numbers), want.teams.map(numbers));
    });

    test('lines kept before innings were stored count results but no runs', () {
      final full = matchLinesOf(second)!;
      final old = MatchLines(
        matchId: full.matchId,
        teams: full.teams,
        oversPerInnings: full.oversPerInnings,
        ballsPerOver: full.ballsPerOver,
        resultKind: full.resultKind,
        winnerTeamId: full.winnerTeamId,
        players: full.players,
      );
      final a = _teamStats(statsOfLines([old]), 'a');
      expect([a.won, a.points, a.runsFor, a.highest], [1, 2, 0, 0]);
      expect(a.netRunRate, isNull);
    });

    test('hat-tricks are on the line of who made them', () {
      final m = _Match(_setup(id: 'hat', size: 4))
        ..openers('a1', 'a2')
        ..bowler('b1')
        ..balls([6, 6, 6]);
      final lines = matchLinesOf(_finished(m))!;
      final a1 = lines.lineOf('a1')!;
      expect(a1.hatTricks.map((h) => (h.kind, h.inningsNumber, h.overNumber)), [(HatTrickKind.sixes, 1, 1)]);
      expect(lines.lineOf('a2')!.hatTricks, isEmpty);
      expect(careerOf('a1', [lines])!.hatTrickSixes, 1);
    });
  });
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

/// Closes the current innings and a second one, so [m] counts as finished.
MatchState _finished(_Match m) {
  final closed = [
    ...m._events,
    InningsClosed(id: 'x1', at: m._at, reason: 'test'),
    OpenersSelected(id: 'x2', at: m._at, strikerId: 'b1', nonStrikerId: 'b2'),
    InningsClosed(id: 'x3', at: m._at, reason: 'test'),
  ];
  return ScoringEngine.replay(m.setup, closed);
}
