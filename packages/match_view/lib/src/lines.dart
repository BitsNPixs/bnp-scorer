import 'package:cricket_engine/cricket_engine.dart';

/// The format of [matchLinesJson]. Stored copies carry it as `v`. Add fields
/// freely; bump it only for a change that would break a reader of the old
/// shape, and never rename a field.
const matchLinesVersion = 1;

/// Everyone's part in a finished match as JSON (`matchLines/{id}` on the
/// server), for adding careers up without the match's balls. Null when the
/// match does not count for stats ([matchLinesOf]).
Json? matchLines(MatchState state) {
  final lines = matchLinesOf(state);
  return lines == null ? null : matchLinesJson(lines);
}

/// [lines] as JSON, read back by [parseMatchLines]. What a player did not
/// do is left out: no `bat` for someone who did not bat, no `catches` for
/// someone who took none.
Json matchLinesJson(MatchLines lines) => {
      'v': matchLinesVersion,
      'id': lines.matchId,
      'teams': [
        for (final team in lines.teams) {'id': team.id, 'name': team.name, 'logoUrl': team.logoUrl},
      ],
      'venue': lines.venue,
      'oversPerInnings': lines.oversPerInnings,
      'ballsPerOver': lines.ballsPerOver,
      'result': {'kind': lines.resultKind.name, 'winnerTeamId': lines.winnerTeamId},
      'players': [for (final player in lines.players) _playerJson(player)],
      // Each innings' score, for a team's record: `rateBalls` are the balls
      // its net run rate divides by.
      'innings': [
        for (final i in lines.innings)
          {
            'battingTeamId': i.battingTeamId,
            'bowlingTeamId': i.bowlingTeamId,
            'runs': i.runs,
            'wickets': i.wickets,
            'balls': i.legalBalls,
            'rateBalls': i.rateBalls,
          },
      ],
    };

Json _playerJson(PlayerLine line) {
  final bat = line.batting;
  final bowl = line.bowling;
  return {
    'id': line.playerId,
    'name': line.name,
    'teamId': line.teamId,
    'role': ?line.role?.name,
    if (bat != null)
      'bat': {'runs': bat.runs, 'balls': bat.balls, 'fours': bat.fours, 'sixes': bat.sixes, 'out': bat.isOut},
    if (bowl != null)
      'bowl': {
        'balls': bowl.legalBalls,
        'runs': bowl.runs,
        'wickets': bowl.wickets,
        'maidens': bowl.maidens,
        'dots': bowl.dots,
        'wides': bowl.wides,
        'noBalls': bowl.noBalls,
      },
    if (line.catches > 0) 'catches': line.catches,
    if (line.stumpings > 0) 'stumpings': line.stumpings,
    if (line.runOuts > 0) 'runOuts': line.runOuts,
    if (line.mvpPoints != 0) 'mvp': line.mvpPoints,
    if (line.playerOfTheMatch) 'potm': true,
    if (line.hatTricks.isNotEmpty)
      'hatTricks': [
        for (final h in line.hatTricks) {'kind': h.kind.name, 'innings': h.inningsNumber, 'over': h.overNumber},
      ],
  };
}

/// Reads [matchLinesJson]. Throws on what cannot be read: a newer format,
/// or missing what a career needs. A role or a hat-trick kind this version
/// does not know is left out, not an error.
MatchLines parseMatchLines(Json data) {
  final version = data['v'];
  if (version is int && version > matchLinesVersion) {
    throw const FormatException('These lines were stored by a newer version of BNP Scorer.');
  }
  final result = data['result']! as Json;
  return MatchLines(
    matchId: data['id']! as String,
    teams: [
      for (final team in (data['teams']! as List<Object?>).cast<Json>())
        (id: team['id']! as String, name: team['name']! as String, logoUrl: team['logoUrl'] as String?),
    ],
    venue: data['venue'] as String?,
    oversPerInnings: data['oversPerInnings']! as int,
    ballsPerOver: data['ballsPerOver'] as int? ?? 6,
    resultKind: ResultKind.values.byName(result['kind']! as String),
    winnerTeamId: result['winnerTeamId'] as String?,
    players: [for (final player in (data['players']! as List<Object?>).cast<Json>()) _playerOf(player)],
    // Missing in lines stored before innings were kept.
    innings: [
      for (final i in (data['innings'] as List<Object?>? ?? const []).cast<Json>())
        InningsLine(
          battingTeamId: i['battingTeamId']! as String,
          bowlingTeamId: i['bowlingTeamId']! as String,
          runs: i['runs']! as int,
          wickets: i['wickets'] as int? ?? 0,
          legalBalls: i['balls']! as int,
          rateBalls: i['rateBalls'] as int? ?? i['balls']! as int,
        ),
    ],
  );
}

PlayerLine _playerOf(Json data) {
  final bat = data['bat'] as Json?;
  final bowl = data['bowl'] as Json?;
  return PlayerLine(
    playerId: data['id']! as String,
    name: data['name']! as String,
    teamId: data['teamId']! as String,
    role: PlayerRole.values.where((r) => r.name == data['role']).firstOrNull,
    batting: bat == null
        ? null
        : BattingLine(
            runs: bat['runs']! as int,
            balls: bat['balls']! as int,
            fours: bat['fours'] as int? ?? 0,
            sixes: bat['sixes'] as int? ?? 0,
            isOut: bat['out'] == true,
          ),
    bowling: bowl == null
        ? null
        : BowlingLine(
            legalBalls: bowl['balls']! as int,
            runs: bowl['runs']! as int,
            wickets: bowl['wickets']! as int,
            maidens: bowl['maidens'] as int? ?? 0,
            dots: bowl['dots'] as int? ?? 0,
            wides: bowl['wides'] as int? ?? 0,
            noBalls: bowl['noBalls'] as int? ?? 0,
          ),
    catches: data['catches'] as int? ?? 0,
    stumpings: data['stumpings'] as int? ?? 0,
    runOuts: data['runOuts'] as int? ?? 0,
    mvpPoints: data['mvp'] as int? ?? 0,
    playerOfTheMatch: data['potm'] == true,
    hatTricks: [
      for (final h in (data['hatTricks'] as List<Object?>? ?? const []).cast<Json>())
        if (HatTrickKind.values.where((k) => k.name == h['kind']).firstOrNull case final kind?)
          HatTrickLine(kind: kind, inningsNumber: h['innings']! as int, overNumber: h['over']! as int),
    ],
  );
}
