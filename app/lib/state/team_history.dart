import 'package:cricket_engine/cricket_engine.dart';

import '../data/match_record.dart';

/// One team's latest match on this phone, and every team it has played.
class TeamHistory {
  const TeamHistory({required this.lastPlayed, required this.lastXi, required this.opponents});

  final DateTime lastPlayed;

  /// Ids of the players who took the field in the latest match.
  final Set<String> lastXi;

  /// The teams played, newest first, as each was in its latest meeting.
  final List<Team> opponents;
}

/// Each team's history by team id, from the matches kept on this phone.
/// A match keeps its own copy of the teams, so this reads the copies.
Map<String, TeamHistory> teamHistories(Iterable<MatchRecord> records) {
  final newest = [...records]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  final latest = <String, ({DateTime when, Team team})>{};
  final opponents = <String, Map<String, Team>>{};
  for (final record in newest) {
    final setup = record.setup;
    for (final (team, other) in [(setup.teamA, setup.teamB), (setup.teamB, setup.teamA)]) {
      latest.putIfAbsent(team.id, () => (when: record.createdAt, team: team));
      // Newest first, so the first copy of an opponent is its latest.
      opponents.putIfAbsent(team.id, () => {}).putIfAbsent(other.id, () => other);
    }
  }
  return {
    for (final MapEntry(:key, :value) in latest.entries)
      key: TeamHistory(
        lastPlayed: value.when,
        lastXi: {for (final p in value.team.players) p.id},
        opponents: [...opponents[key]!.values],
      ),
  };
}
