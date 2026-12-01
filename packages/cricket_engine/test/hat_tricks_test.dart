import 'package:cricket_engine/cricket_engine.dart';
import 'package:test/test.dart';

import 'engine_test.dart' show Scorer, setup, team;
import 'moments_test.dart' show ball, last;

List<HatTrick> found(Scorer s) => hatTricksOf(s.inn);

void main() {
  group('hat-trick of sixes', () {
    test('three sixes in a row by one batter', () {
      final s = Scorer(setup(overs: 2))
        ..start()
        ..runs(1) // a2 on strike
        ..six()
        ..six();
      expect(found(s), isEmpty);
      s.six();
      expect(found(s), [
        const HatTrick(
          kind: HatTrickKind.sixes,
          playerId: 'a2',
          inningsNumber: 1,
          balls: [(over: 0, ball: 1), (over: 0, ball: 2), (over: 0, ball: 3)],
          againstId: 'b1',
        ),
      ]);
      expect(found(s).single.overNumber, 1);
    });

    test('carries into the next over; the partner\'s balls do not break it', () {
      final s = Scorer(setup(overs: 3))
        ..start()
        ..dots(4)
        ..six()
        ..six(); // a1: 6, 6 to end b1's over; a2 now on strike
      ball(s, () => s.runs(1)); // a2 takes a single off b2
      expect(s.inn.strikerId, 'a1');
      s.six();
      final h = found(s).single;
      expect(h.playerId, 'a1');
      expect(h.balls, [(over: 0, ball: 4), (over: 0, ball: 5), (over: 1, ball: 1)]);
      expect(h.againstId, 'b2', reason: 'the bowler of the third six');
      expect(h.overNumber, 2);
    });

    test('a wide is not faced and does not break it', () {
      final s = Scorer(setup())
        ..start()
        ..six()
        ..wide()
        ..six()
        ..wide(2) // even runs: a1 keeps strike
        ..six();
      expect(found(s).single.playerId, 'a1');
    });

    test('a six off a no-ball counts', () {
      final s = Scorer(setup())
        ..start()
        ..six()
        ..noBall(bat: 6, boundary: true)
        ..six();
      expect(found(s).single.balls, [(over: 0, ball: 0), (over: 0, ball: 1), (over: 0, ball: 2)]);
    });

    test('a no-ball not hit for six breaks it, as any ball faced does', () {
      final s = Scorer(setup())
        ..start()
        ..six()
        ..six()
        ..noBall()
        ..six();
      expect(found(s), isEmpty);
    });

    test('a dot, a four or a bye between them breaks it', () {
      for (final between in <void Function(Scorer)>[
        (s) => s.runs(0),
        (s) => s.four(),
        (s) => s.bye(2),
        (s) => s.legBye(2),
      ]) {
        final s = Scorer(setup())
          ..start()
          ..six()
          ..six();
        between(s);
        s.six();
        expect(found(s), isEmpty);
      }
    });

    test('six run between the wickets is not a six', () {
      final s = Scorer(setup())
        ..start()
        ..six()
        ..six()
        ..runs(6);
      expect(found(s), isEmpty);
    });

    test('six sixes in a row are two hat-tricks', () {
      final s = Scorer(setup())..start();
      for (var i = 0; i < 6; i++) {
        s.six();
      }
      expect(found(s).map((h) => h.balls.last), [(over: 0, ball: 2), (over: 0, ball: 5)]);
    });

    test('each batter keeps their own count', () {
      final s = Scorer(setup())
        ..start()
        ..six()
        ..six()
        ..runs(1) // a1 breaks their own run; a2 on strike
        ..six()
        ..runs(1) // a2's run broken too; a1 back on strike
        ..six();
      expect(found(s), isEmpty, reason: 'a1 has one six since the single, a2 none');
    });
  });

  group('hat-trick of wickets', () {
    test('three of the bowler\'s wickets in three balls', () {
      final s = Scorer(setup(overs: 5))..start();
      s.out(DismissalType.bowled);
      s.newBatter('a3');
      s.out(DismissalType.caught, fielder: 'b5');
      s.newBatter('a4');
      expect(found(s), isEmpty);
      s.out(DismissalType.lbw);
      expect(found(s), [
        const HatTrick(
          kind: HatTrickKind.wickets,
          playerId: 'b1',
          inningsNumber: 1,
          balls: [(over: 0, ball: 0), (over: 0, ball: 1), (over: 0, ball: 2)],
        ),
      ]);
    });

    test('spans the other bowler\'s over', () {
      final s = Scorer(setup(overs: 5))
        ..start()
        ..dots(5);
      s.out(DismissalType.bowled); // b1's last ball
      s.newBatter('a3');
      for (var i = 0; i < 6; i++) {
        ball(s, () => s.runs(0)); // b2's over
      }
      ball(s, () => s.out(DismissalType.bowled));
      s.newBatter('a4');
      s.out(DismissalType.stumped, fielder: 'b5');
      final h = found(s).single;
      expect(h.playerId, 'b1');
      expect(h.balls, [(over: 0, ball: 5), (over: 2, ball: 0), (over: 2, ball: 1)]);
    });

    test('a wide or no-ball between them is skipped', () {
      // Without free hits: on a free hit only a run out is possible.
      final s = Scorer(MatchSetup(
        id: 'm1',
        teamA: team('a', 11),
        teamB: team('b', 11),
        rules: MatchRules(oversPerInnings: 5, freeHitOnNoBall: false),
        tossWinnerId: 'a',
        tossDecision: TossDecision.bat,
      ))
        ..start();
      s.out(DismissalType.bowled);
      s.newBatter('a3');
      s.wide();
      s.out(DismissalType.bowled);
      s.newBatter('a4');
      s.noBall();
      s.out(DismissalType.bowled);
      expect(found(s).single.playerId, 'b1');
    });

    test('a stumping off a wide is the bowler\'s wicket and counts', () {
      final s = Scorer(setup(overs: 5))..start();
      s.out(DismissalType.bowled);
      s.newBatter('a3');
      s.out(DismissalType.stumped, extra: ExtraType.wide, fielder: 'b5');
      s.newBatter('a4');
      s.out(DismissalType.bowled);
      expect(found(s).single.balls, [(over: 0, ball: 0), (over: 0, ball: 1), (over: 0, ball: 2)]);
    });

    test('a run out is not the bowler\'s, and breaks it', () {
      final s = Scorer(setup(overs: 5))..start();
      s.out(DismissalType.bowled);
      s.newBatter('a3');
      s.out(DismissalType.runOut, fielder: 'b5');
      s.newBatter('a4');
      s.out(DismissalType.bowled);
      s.newBatter('a5');
      s.out(DismissalType.bowled);
      expect(found(s), isEmpty, reason: 'W, run out, W, W');
      s.newBatter('a6');
      s.out(DismissalType.bowled);
      expect(found(s).single.balls.first, (over: 0, ball: 2));
    });

    test('a ball without a wicket breaks it', () {
      final s = Scorer(setup(overs: 5))..start();
      s.out(DismissalType.bowled);
      s.newBatter('a3');
      s.out(DismissalType.bowled);
      s.newBatter('a4');
      s.runs(0);
      s.out(DismissalType.bowled);
      expect(found(s), isEmpty);
    });

    test('hatTricksIn lists both innings', () {
      final s = Scorer(setup(overs: 1))
        ..start()
        ..six()
        ..six()
        ..six()
        ..dots(3);
      s.openers('b1', 'b2');
      s.bowler('a1');
      s.out(DismissalType.bowled);
      s.newBatter('b3');
      s.out(DismissalType.bowled);
      s.newBatter('b4');
      s.out(DismissalType.bowled);
      expect(hatTricksIn(s.state).map((h) => (h.kind, h.playerId, h.inningsNumber)), [
        (HatTrickKind.sixes, 'a1', 1),
        (HatTrickKind.wickets, 'a1', 2),
      ]);
      expect(hatTrickBalls(s.inn), {(over: 0, ball: 0), (over: 0, ball: 1), (over: 0, ball: 2)});
    });
  });

  test('player stats count them, finished matches only', () {
    final s = Scorer(setup(overs: 1))
      ..start()
      ..six()
      ..six()
      ..six()
      ..dots(3);
    s.openers('b1', 'b2');
    s.bowler('a1');
    s.out(DismissalType.bowled);
    s.newBatter('b3');
    s.out(DismissalType.bowled);
    s.newBatter('b4');
    s.out(DismissalType.bowled);
    s.newBatter('b5');
    expect(computeStats([s.state]).players, isEmpty, reason: 'not finished yet');
    s.dots(3);
    expect(s.state.isCompleted, isTrue);
    final a1 = computeStats([s.state]).players.firstWhere((p) => p.playerId == 'a1');
    expect((a1.hatTrickSixes, a1.hatTrickWickets), (1, 1));
    final b1 = computeStats([s.state]).players.firstWhere((p) => p.playerId == 'b1');
    expect((b1.hatTrickSixes, b1.hatTrickWickets), (0, 0));
  });

  group('moments', () {
    test('the third six is a hat-trick moment; the first two are not', () {
      final s = Scorer(setup())
        ..start()
        ..six();
      expect(last(s), const MatchMoment(MomentKind.started));
      s.six();
      expect(last(s), isNull);
      s.six();
      expect(last(s), const MatchMoment(MomentKind.hatTrickSixes, playerId: 'a1'));
    });

    test('the third wicket is told as the hat-trick, not a wicket', () {
      final s = Scorer(setup(overs: 5))..start();
      s.out(DismissalType.bowled);
      s.newBatter('a3');
      s.out(DismissalType.bowled);
      expect(last(s), const MatchMoment(MomentKind.wicket, playerId: 'a3'));
      s.newBatter('a4');
      s.out(DismissalType.bowled);
      expect(last(s), const MatchMoment(MomentKind.hatTrickWickets, playerId: 'b1'));
    });

    test('a hat-trick that ends the first innings is told over the break', () {
      final s = Scorer(setup(overs: 5, sizeA: 4))..start();
      s.out(DismissalType.bowled);
      s.newBatter('a3');
      s.out(DismissalType.bowled);
      s.newBatter('a4');
      // With four players the third wicket is all out.
      s.out(DismissalType.bowled);
      expect(s.inn.isComplete, isTrue);
      expect(last(s), const MatchMoment(MomentKind.hatTrickWickets, playerId: 'b1'));
    });

    test('a hat-trick that wins the match is told as the result', () {
      final s = Scorer(setup(overs: 1))..start();
      for (var i = 0; i < 6; i++) {
        s.runs(2); // 12 off the over
      }
      s.openers('b1', 'b2');
      s.bowler('a1');
      s.six();
      s.six();
      expect(s.state.isCompleted, isFalse, reason: '12 of the 13 needed');
      s.six();
      expect(s.state.isCompleted, isTrue);
      expect(hatTricksIn(s.state).single.playerId, 'b1');
      expect(last(s), const MatchMoment(MomentKind.result));
    });
  });
}
