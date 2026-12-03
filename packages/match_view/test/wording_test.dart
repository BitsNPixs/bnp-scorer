import 'package:cricket_engine/cricket_engine.dart';
import 'package:match_view/match_view.dart';
import 'package:test/test.dart';

/// Elevens, one over each: Lions make nothing, Tigers win off the first
/// ball without losing a wicket.
MatchState chaseWithoutLoss({required bool lastManStands}) {
  Team eleven(String id, String name) => Team(
        id: id,
        name: name,
        players: [for (var i = 1; i <= 11; i++) Player(id: '$id$i', name: '$name $i')],
      );
  final setup = MatchSetup(
    id: 'm',
    teamA: eleven('a', 'Lions'),
    teamB: eleven('b', 'Tigers'),
    rules: MatchRules(oversPerInnings: 1, lastManStands: lastManStands),
    tossWinnerId: 'a',
    tossDecision: TossDecision.bat,
  );
  final at = DateTime.utc(2026, 12, 3);
  final events = <MatchEvent>[
    OpenersSelected(id: 'o1', at: at, strikerId: 'a1', nonStrikerId: 'a2'),
    BowlerChanged(id: 'b1', at: at, bowlerId: 'b1'),
    for (var i = 0; i < 6; i++) BallBowled(id: 'd$i', at: at, runsOffBat: 0),
    OpenersSelected(id: 'o2', at: at, strikerId: 'b1', nonStrikerId: 'b2'),
    BowlerChanged(id: 'b2', at: at, bowlerId: 'a1'),
    BallBowled(id: 'w', at: at, runsOffBat: 1),
  ];
  return ScoringEngine.replay(setup, events);
}

void main() {
  test('a chase won without loss reads ten wickets, Last man stands too', () {
    final normal = chaseWithoutLoss(lastManStands: false);
    expect(normal.result!.margin, 10);
    expect(matchStatus(normal), 'Tigers won by 10 wickets (5 balls left)');

    final lms = chaseWithoutLoss(lastManStands: true);
    expect(lms.result!.margin, 11, reason: 'the wickets in hand stay true');
    expect(matchStatus(lms), 'Tigers won by 10 wickets (5 balls left)');
  });
}
