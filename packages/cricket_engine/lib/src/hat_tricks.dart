/// Hat-tricks: three sixes in a row by one batter, or three wickets in a
/// row by one bowler. Found from the balls already recorded, so a match
/// scored before this existed shows its hat-tricks too.
///
/// The Laws of Cricket define neither. The rules here follow how a bowling
/// hat-trick is counted everywhere (BNP's call, 2026-12-01):
///
/// * **Wickets:** the bowler's wickets (Law 21.18 makes one impossible off a
///   No ball) on that bowler's consecutive deliveries, across overs. A wide
///   or no-ball that takes no wicket of the bowler's is skipped; a stumping
///   or hit wicket off a wide is the bowler's wicket and counts. A legal
///   ball without a wicket of the bowler's, a run out included, breaks it.
/// * **Sixes:** runs off the bat of six on the batter's own consecutive
///   balls faced (hit over the boundary), across overs. The other batter's balls do not break it,
///   as the other bowler's over does not break a bowling hat-trick. A wide
///   is not faced (Law 22.4: it cannot be hit) and is skipped; a six off a
///   no-ball counts (Law 21.16), and a no-ball not hit for six breaks it.
///
/// Three in a row is one hat-trick and starts the count again, so six in a
/// row is two.
library;

import 'state.dart';

enum HatTrickKind { sixes, wickets }

/// Where a ball is in an innings: [over] and [ball] count from 0 and index
/// [InningsState.overs] and [OverSummary.balls], extras included.
typedef BallAt = ({int over, int ball});

class HatTrick {
  const HatTrick({
    required this.kind,
    required this.playerId,
    required this.inningsNumber,
    required this.balls,
    this.againstId,
  });

  final HatTrickKind kind;

  /// The batter who hit the sixes or the bowler who took the wickets.
  final String playerId;
  final int inningsNumber;

  /// The three balls, in order.
  final List<BallAt> balls;

  /// For sixes, the bowler of the third six (the sixes may span bowlers).
  final String? againstId;

  /// The over the hat-trick was completed in, counting from 1.
  int get overNumber => balls.last.over + 1;

  @override
  bool operator ==(Object other) =>
      other is HatTrick &&
      other.kind == kind &&
      other.playerId == playerId &&
      other.inningsNumber == inningsNumber &&
      other.againstId == againstId &&
      other.balls.length == balls.length &&
      [for (var i = 0; i < balls.length; i++) other.balls[i] == balls[i]].every((same) => same);

  @override
  int get hashCode => Object.hash(kind, playerId, inningsNumber, againstId, Object.hashAll(balls));

  @override
  String toString() => 'HatTrick($kind, $playerId, innings $inningsNumber, over $overNumber)';
}

/// The hat-tricks in [innings], in the order they were completed (ball by
/// ball, so no sorting is needed).
List<HatTrick> hatTricksOf(InningsState innings) {
  final found = <HatTrick>[];
  final sixes = <String, List<BallAt>>{};
  final wickets = <String, List<BallAt>>{};
  final overs = innings.overs;
  for (var o = 0; o < overs.length; o++) {
    final balls = overs[o].balls;
    for (var i = 0; i < balls.length; i++) {
      final ball = balls[i];
      final at = (over: o, ball: i);
      final batter = ball.batterId;
      if (batter != null && !ball.isWide) {
        final run = sixes.putIfAbsent(batter, () => []);
        if (ball.kind == BallKind.six) {
          run.add(at);
          if (run.length == 3) {
            found.add(HatTrick(
              kind: HatTrickKind.sixes,
              playerId: batter,
              inningsNumber: innings.number,
              balls: List.unmodifiable(run),
              againstId: ball.bowlerId,
            ));
            run.clear();
          }
        } else {
          run.clear();
        }
      }

      final bowler = ball.bowlerId;
      if (bowler != null) {
        final run = wickets.putIfAbsent(bowler, () => []);
        if (ball.bowlerWicket) {
          run.add(at);
          if (run.length == 3) {
            found.add(HatTrick(
              kind: HatTrickKind.wickets,
              playerId: bowler,
              inningsNumber: innings.number,
              balls: List.unmodifiable(run),
            ));
            run.clear();
          }
        } else if (ball.isLegal) {
          run.clear();
        }
      }
    }
  }
  return found;
}

/// Every hat-trick in [state], first innings first.
List<HatTrick> hatTricksIn(MatchState state) => [for (final innings in state.innings) ...hatTricksOf(innings)];

/// The balls of [innings] that are part of a hat-trick, for marking them.
Set<BallAt> hatTrickBalls(InningsState innings) => {for (final h in hatTricksOf(innings)) ...h.balls};
