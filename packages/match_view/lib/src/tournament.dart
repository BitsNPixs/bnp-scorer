import 'package:cricket_engine/cricket_engine.dart';

import 'view.dart';
import 'wording.dart';

/// The format of [tournamentCard] and [tournamentView]. Stored copies and
/// API responses carry it as `v`. Add fields freely; bump it only for a
/// change that would break a reader of the old shape, and never rename a
/// field.
const tournamentViewVersion = 1;

/// Where a tournament stands, for lists and filters. Stored by name.
enum TournamentStage {
  /// No match started yet.
  upcoming,
  underway,

  /// The title is decided.
  finished,
}

TournamentStage tournamentStageOf(TournamentProgress progress) => progress.isFinished
    ? TournamentStage.finished
    : progress.fixtures.any((f) => f.match != null)
        ? TournamentStage.underway
        : TournamentStage.upcoming;

/// A tournament in a few lines, for a list: what it is, how far along, and
/// who won. Never who has paid.
Json tournamentCard(TournamentProgress progress) {
  final t = progress.tournament;
  final dates = t.dateRange;
  final champion = progress.championId;
  return {
    'v': tournamentViewVersion,
    'id': t.id,
    'name': t.name,
    'format': t.format.name,
    'oversPerInnings': t.oversPerInnings,
    'venue': t.venue,
    'city': t.city,
    'logoUrl': t.logoUrl,
    'ballType': t.ballType?.name,
    'ballTypeLabel': t.ballType?.label,
    'createdAt': t.createdAt.toUtc().toIso8601String(),
    'dates': dates == null
        ? null
        : {'first': dates.first.toUtc().toIso8601String(), 'last': dates.last.toUtc().toIso8601String()},
    'teamCount': t.teams.length,
    'stage': tournamentStageOf(progress).name,
    'finished': progress.finishedCount,
    'total': progress.totalCount,
    'champion': champion == null ? null : {'id': champion, 'name': t.teamById(champion).name},
  };
}

/// Everything a tournament's page shows: the card, the teams, every fixture
/// (a finished one with its match's card, one being played marked `live`),
/// the tables, the bracket, the prizes and the stats. Never who has paid.
/// It changes only when a match starts, ends or changes its result.
Json tournamentView(TournamentProgress progress) {
  final t = progress.tournament;
  final best = progress.playerOfTheTournament;
  return {
    ...tournamentCard(progress),
    'legs': t.legs,
    'teams': [
      for (final team in t.teams) {'id': team.id, 'name': team.name, 'logoUrl': team.logoUrl},
    ],
    'playerOfTheTournament':
        best == null ? null : {'id': best.playerId, 'name': best.name, 'teamName': best.teamName},
    'fixtures': [
      for (final item in progress.fixtures)
        {
          'id': item.fixture.id,
          'label': item.fixture.label,
          'teamAId': item.fixture.teamAId,
          'teamBId': item.fixture.teamBId,
          'knockout': item.fixture.knockout,
          'deciderOf': ?item.fixture.deciderOf,
          'scheduledAt': item.fixture.scheduledAt?.toUtc().toIso8601String(),
          'venue': item.fixture.venue,
          'matchId': item.fixture.matchId,
          // A Super Over that no longer decides anything.
          if (progress.unneededDeciders.contains(item.fixture.id)) 'unneeded': true,
          // Being played: its score changes with every ball, so it is read
          // from the match's own card, never kept here.
          if (item.match != null && !item.isFinished) 'live': true,
          // The finished match's card. Null until then, or when its match
          // is not published.
          'match': item.isFinished ? matchCard(item.match!) : null,
        },
    ],
    // A knockout cup has no table, and a league without knockouts no
    // bracket: an empty list means there is nothing to show.
    'tables': [
      if (!t.isKnockout)
        for (final table in progress.tables)
          {
            'name': table.name,
            'rows': [for (final team in table.teams) _teamJson(team)],
          },
    ],
    'bracket': [
      for (final game in t.bracket)
        {
          'id': game.id,
          'label': game.label,
          'round': game.round,
          for (final (key, side, teamId) in [
            ('a', game.a, progress.bracketTeams[game.id]?.$1),
            ('b', game.b, progress.bracketTeams[game.id]?.$2),
          ])
            key: _sideJson(
              t,
              side,
              teamId,
              // In a cup, a team drawn straight into a later round had a bye.
              bye: t.isKnockout && side is DrawnTeam && game.round != t.bracket.first.round,
            ),
          'winnerTeamId': progress.winners[game.id],
        },
    ],
    'prizes': [
      for (final prize in t.prizes) {'title': prize.title, 'reward': prize.reward},
    ],
    'entryFee': t.entryFee,
    'rules': t.rules,
    'stats': statsBookJson(progress.book),
  };
}

/// One side of a knockout game: the team once known, and what to call the
/// side either way ("Lions", "Winner of Semi-final 1").
Json _sideJson(Tournament t, BracketSide side, String? teamId, {required bool bye}) => {
      'teamId': teamId,
      'name': teamId == null ? t.sideName(side) : t.teamById(teamId).name,
      if (bye) 'bye': true,
    };

/// [book] as JSON, read back by [parseStatsBook]: every team's and player's
/// numbers, and the order of each leaderboard (`leaders`, player ids, best
/// first), so no reader sorts by its own rules. Numbers that follow from
/// others (averages, rates, points) are there for readers that only show.
Json statsBookJson(StatsBook book) => {
      'matches': book.matches,
      'teams': [for (final team in book.teams) _teamJson(team)],
      'players': [for (final player in book.players) _playerJson(player)],
      'leaders': {
        'batting': [for (final p in book.batters) p.playerId],
        'bowling': [for (final p in book.bowlers) p.playerId],
        'mvp': [for (final p in book.mvp) p.playerId],
        'boundaries': [for (final p in book.boundaryHitters) p.playerId],
      },
    };

Json _teamJson(TeamStats team) => {
      'teamId': team.teamId,
      'name': team.name,
      'played': team.played,
      'won': team.won,
      'lost': team.lost,
      'tied': team.tied,
      'noResults': team.noResults,
      'points': team.points,
      'runsFor': team.runsFor,
      'runsAgainst': team.runsAgainst,
      'oversFaced': team.oversFaced,
      'oversBowled': team.oversBowled,
      'highest': team.highest,
      'lowest': team.lowest,
      'netRunRate': team.netRunRate,
      'netRunRateText': signedDecimal(team.netRunRate),
      'form': [for (final outcome in team.form) outcome.name],
    };

Json _playerJson(PlayerStats player) {
  final bat = player.batting;
  final bowl = player.bowling;
  return {
    'id': player.playerId,
    'name': player.name,
    'teamId': player.teamId,
    'teamName': player.teamName,
    'matches': player.matches,
    'mvp': player.mvpPoints,
    'potm': player.playerOfMatchAwards,
    'hatTrickSixes': player.hatTrickSixes,
    'hatTrickWickets': player.hatTrickWickets,
    'bat': {
      'innings': bat.innings,
      'notOuts': bat.notOuts,
      'runs': bat.runs,
      'balls': bat.balls,
      'fours': bat.fours,
      'sixes': bat.sixes,
      'fifties': bat.fifties,
      'hundreds': bat.hundreds,
      'ducks': bat.ducks,
      'high': bat.high == null ? null : {'runs': bat.high!.runs, 'notOut': bat.high!.notOut},
      'highText': highScoreText(bat.high),
      'average': bat.average,
      'strikeRate': bat.strikeRate,
    },
    'bowl': {
      'innings': bowl.innings,
      'balls': bowl.legalBalls,
      'overs': bowl.oversText,
      'runs': bowl.runs,
      'wickets': bowl.wickets,
      'maidens': bowl.maidens,
      'dots': bowl.dots,
      'wides': bowl.wides,
      'noBalls': bowl.noBalls,
      'best': bowl.best == null ? null : {'wickets': bowl.best!.wickets, 'runs': bowl.best!.runs},
      'bestText': bestBowlingText(bowl.best),
      'economy': bowl.economy,
      'average': bowl.average,
      'strikeRate': bowl.strikeRate,
    },
    'field': {
      'catches': player.fielding.catches,
      'stumpings': player.fielding.stumpings,
      'runOuts': player.fielding.runOuts,
    },
  };
}

/// Reads [statsBookJson]. Throws on what cannot be read. A result this
/// version does not know in a team's form is left out, not an error.
StatsBook parseStatsBook(Json data) => StatsBook(
      matches: data['matches']! as int,
      teams: [for (final team in (data['teams']! as List<Object?>).cast<Json>()) parseTeamStats(team)],
      players: [for (final player in (data['players']! as List<Object?>).cast<Json>()) _playerOf(player)],
    );

/// Reads one team's row of a table or of [statsBookJson].
TeamStats parseTeamStats(Json data) => TeamStats(
      teamId: data['teamId']! as String,
      name: data['name']! as String,
      won: data['won']! as int,
      lost: data['lost']! as int,
      tied: data['tied'] as int? ?? 0,
      noResults: data['noResults'] as int? ?? 0,
      runsFor: data['runsFor'] as int? ?? 0,
      runsAgainst: data['runsAgainst'] as int? ?? 0,
      oversFaced: (data['oversFaced'] as num? ?? 0).toDouble(),
      oversBowled: (data['oversBowled'] as num? ?? 0).toDouble(),
      highest: data['highest'] as int? ?? 0,
      lowest: data['lowest'] as int? ?? 0,
      form: [
        for (final name in data['form'] as List<Object?>? ?? const [])
          ?MatchOutcome.values.where((o) => o.name == name).firstOrNull,
      ],
    );

PlayerStats _playerOf(Json data) {
  final bat = data['bat'] as Json? ?? const {};
  final bowl = data['bowl'] as Json? ?? const {};
  final field = data['field'] as Json? ?? const {};
  final high = bat['high'] as Json?;
  final best = bowl['best'] as Json?;
  int n(Json from, String key) => from[key] as int? ?? 0;
  return PlayerStats(
    playerId: data['id']! as String,
    name: data['name']! as String,
    teamId: data['teamId']! as String,
    teamName: data['teamName'] as String? ?? '',
    matches: n(data, 'matches'),
    mvpPoints: n(data, 'mvp'),
    playerOfMatchAwards: n(data, 'potm'),
    hatTrickSixes: n(data, 'hatTrickSixes'),
    hatTrickWickets: n(data, 'hatTrickWickets'),
    batting: BattingStats(
      innings: n(bat, 'innings'),
      notOuts: n(bat, 'notOuts'),
      runs: n(bat, 'runs'),
      balls: n(bat, 'balls'),
      fours: n(bat, 'fours'),
      sixes: n(bat, 'sixes'),
      fifties: n(bat, 'fifties'),
      hundreds: n(bat, 'hundreds'),
      ducks: n(bat, 'ducks'),
      high: high == null ? null : HighScore(runs: high['runs']! as int, notOut: high['notOut'] == true),
    ),
    bowling: BowlingStats(
      innings: n(bowl, 'innings'),
      legalBalls: n(bowl, 'balls'),
      runs: n(bowl, 'runs'),
      wickets: n(bowl, 'wickets'),
      maidens: n(bowl, 'maidens'),
      dots: n(bowl, 'dots'),
      wides: n(bowl, 'wides'),
      noBalls: n(bowl, 'noBalls'),
      best: best == null ? null : BestBowling(wickets: best['wickets']! as int, runs: best['runs']! as int),
    ),
    fielding: FieldingStats(
      catches: n(field, 'catches'),
      stumpings: n(field, 'stumpings'),
      runOuts: n(field, 'runOuts'),
    ),
  );
}
