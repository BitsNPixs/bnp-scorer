/// Each player's part in one finished match, small enough to keep and add
/// up later without the match's balls. Careers are built from these
/// ([careerOf], [playerLinesIn]), and so is [computeStats], so a career
/// counted from stored lines and one counted from replayed matches cannot
/// differ.
library;

import 'hat_tricks.dart';
import 'models.dart';
import 'state.dart';
import 'stats.dart';

/// What a batter made in a match.
class BattingLine {
  const BattingLine({
    required this.runs,
    required this.balls,
    required this.fours,
    required this.sixes,
    required this.isOut,
  });

  final int runs;
  final int balls;
  final int fours;
  final int sixes;

  /// Retired hurt is not out.
  final bool isOut;
}

/// What a bowler's spell cost in a match.
class BowlingLine {
  const BowlingLine({
    required this.legalBalls,
    required this.runs,
    required this.wickets,
    required this.maidens,
    required this.dots,
    required this.wides,
    required this.noBalls,
  });

  final int legalBalls;
  final int runs;
  final int wickets;
  final int maidens;
  final int dots;
  final int wides;
  final int noBalls;
}

/// A hat-trick in a match, enough to list it: [HatTrick] without its balls.
class HatTrickLine {
  const HatTrickLine({required this.kind, required this.inningsNumber, required this.overNumber});

  final HatTrickKind kind;
  final int inningsNumber;

  /// The over it was completed in, counting from 1.
  final int overNumber;
}

/// One innings of a match, as a team's record needs it: the score, and the
/// balls its run rate counts.
class InningsLine {
  const InningsLine({
    required this.battingTeamId,
    required this.bowlingTeamId,
    required this.runs,
    required this.wickets,
    required this.legalBalls,
    required this.rateBalls,
  });

  final String battingTeamId;
  final String bowlingTeamId;
  final int runs;
  final int wickets;
  final int legalBalls;

  /// The balls net run rate divides by: [legalBalls], or the full quota for
  /// a side bowled out.
  final int rateBalls;
}

/// One player's part in one match.
class PlayerLine {
  const PlayerLine({
    required this.playerId,
    required this.name,
    required this.teamId,
    this.role,
    this.batting,
    this.bowling,
    this.catches = 0,
    this.stumpings = 0,
    this.runOuts = 0,
    this.mvpPoints = 0,
    this.playerOfTheMatch = false,
    this.hatTricks = const [],
  });

  final String playerId;
  final String name;
  final String teamId;

  /// The role set for the match. Null when nobody set one.
  final PlayerRole? role;

  /// Null when the player did not bat.
  final BattingLine? batting;

  /// Null when the player did not bowl.
  final BowlingLine? bowling;
  final int catches;
  final int stumpings;
  final int runOuts;
  final int mvpPoints;
  final bool playerOfTheMatch;

  /// In the order they happened.
  final List<HatTrickLine> hatTricks;
}

/// A side of a match, as [MatchLines] names it.
typedef LineTeam = ({String id, String name, String? logoUrl});

/// Everyone's part in one match that counts for stats: finished, with a
/// result, and not a Super Over.
class MatchLines {
  const MatchLines({
    required this.matchId,
    required this.teams,
    required this.oversPerInnings,
    required this.ballsPerOver,
    required this.resultKind,
    required this.players,
    this.innings = const [],
    this.venue,
    this.winnerTeamId,
  });

  final String matchId;

  /// The two sides, home first.
  final List<LineTeam> teams;
  final String? venue;
  final int oversPerInnings;
  final int ballsPerOver;
  final ResultKind resultKind;

  /// Null for a tie or a match with no result.
  final String? winnerTeamId;

  /// Everyone picked, home side first, in squad order.
  final List<PlayerLine> players;

  /// Every innings, in order. Empty in lines stored before innings were
  /// kept: those count for results but not for runs or run rates.
  final List<InningsLine> innings;

  MatchFormat get format => formatOfOvers(oversPerInnings);

  PlayerLine? lineOf(String playerId) => players.where((p) => p.playerId == playerId).firstOrNull;

  LineTeam teamById(String id) => teams.firstWhere((t) => t.id == id);

  /// The result from [teamId]'s side.
  MatchOutcome outcomeFor(String teamId) => switch (resultKind) {
        ResultKind.noResult => MatchOutcome.noResult,
        _ when winnerTeamId == null => MatchOutcome.tied,
        _ when winnerTeamId == teamId => MatchOutcome.won,
        _ => MatchOutcome.lost,
      };
}

/// The lines of [match], or null when it does not count for stats: not
/// finished, or a Super Over.
MatchLines? matchLinesOf(MatchState match) {
  final result = match.result;
  if (!match.isCompleted || result == null || match.setup.rules.superOver) return null;
  final setup = match.setup;
  final points = matchPoints(match);
  final best = playerOfTheMatch(match);
  final hatTricks = hatTricksIn(match);

  final batting = <String, BattingLine>{};
  final bowling = <String, BowlingLine>{};
  final assists = <String, List<DismissalType>>{};
  for (final innings in match.innings) {
    for (final score in innings.batters) {
      batting.putIfAbsent(
        score.playerId,
        () => BattingLine(
          runs: score.runs,
          balls: score.balls,
          fours: score.fours,
          sixes: score.sixes,
          isOut: score.isOut,
        ),
      );
      final dismissal = score.dismissal;
      final fielder = dismissal?.fielderId;
      if (dismissal != null && fielder != null) (assists[fielder] ??= []).add(dismissal.type);
    }
    for (final figures in innings.bowlers) {
      bowling.putIfAbsent(
        figures.playerId,
        () => BowlingLine(
          legalBalls: figures.legalBalls,
          runs: figures.runs,
          wickets: figures.wickets,
          maidens: figures.maidens,
          dots: figures.dots,
          wides: figures.wides,
          noBalls: figures.noBalls,
        ),
      );
    }
  }

  int assisted(String playerId, DismissalType type) => (assists[playerId] ?? const []).where((t) => t == type).length;

  return MatchLines(
    matchId: setup.id,
    teams: [
      for (final team in [setup.teamA, setup.teamB]) (id: team.id, name: team.name, logoUrl: team.logoUrl),
    ],
    venue: setup.venue,
    oversPerInnings: setup.rules.oversPerInnings,
    ballsPerOver: setup.rules.ballsPerOver,
    resultKind: result.kind,
    winnerTeamId: result.winnerTeamId,
    innings: [
      for (final innings in match.innings)
        InningsLine(
          battingTeamId: innings.battingTeamId,
          bowlingTeamId: innings.bowlingTeamId,
          runs: innings.runs,
          wickets: innings.wickets,
          legalBalls: innings.legalBalls,
          rateBalls: _allOut(setup, innings) ? innings.maxBalls : innings.legalBalls,
        ),
    ],
    players: [
      for (final team in [setup.teamA, setup.teamB])
        for (final player in team.players)
          PlayerLine(
            playerId: player.id,
            name: player.name,
            teamId: team.id,
            role: player.role,
            batting: batting[player.id],
            bowling: bowling[player.id],
            catches: assisted(player.id, DismissalType.caught),
            stumpings: assisted(player.id, DismissalType.stumped),
            runOuts: assisted(player.id, DismissalType.runOut),
            mvpPoints: points[player.id] ?? 0,
            playerOfTheMatch: best == player.id,
            hatTricks: [
              for (final h in hatTricks)
                if (h.playerId == player.id)
                  HatTrickLine(kind: h.kind, inningsNumber: h.inningsNumber, overNumber: h.overNumber),
            ],
          ),
    ],
  );
}

bool _allOut(MatchSetup setup, InningsState innings) =>
    innings.wickets >= setup.rules.maxWicketsFor(setup.teamById(innings.battingTeamId).players.length);

/// One player's part in one finished match, with the match around it:
/// enough for recent form, a debut and a last match. Dates are not here:
/// the match log carries none, so the app joins them by [matchId].
class PlayerMatchLine {
  const PlayerMatchLine({
    required this.matchId,
    required this.teamId,
    required this.teamName,
    required this.opponentId,
    required this.opponentName,
    required this.venue,
    required this.format,
    required this.outcome,
    required this.line,
  });

  final String matchId;
  final String teamId;
  final String teamName;
  final String opponentId;
  final String opponentName;
  final String? venue;
  final MatchFormat format;

  /// The result from the player's side.
  final MatchOutcome outcome;

  /// What the player did.
  final PlayerLine line;

  BattingLine? get batting => line.batting;
  BowlingLine? get bowling => line.bowling;
}

/// [playerId]'s line for each of [matches] they were picked in, in the
/// order given.
List<PlayerMatchLine> playerLinesIn(String playerId, Iterable<MatchLines> matches) {
  final lines = <PlayerMatchLine>[];
  for (final match in matches) {
    final line = match.lineOf(playerId);
    if (line == null) continue;
    final own = match.teamById(line.teamId);
    final other = match.teams.firstWhere((t) => t.id != own.id);
    lines.add(PlayerMatchLine(
      matchId: match.matchId,
      teamId: own.id,
      teamName: own.name,
      opponentId: other.id,
      opponentName: other.name,
      venue: match.venue,
      format: match.format,
      outcome: match.outcomeFor(own.id),
      line: line,
    ));
  }
  return lines;
}

/// [playerId]'s line for every finished match they were picked in, in the
/// order of [matches]. The same matches are left out as in [computeStats]:
/// unfinished ones and Super Overs.
List<PlayerMatchLine> playerMatchLines(String playerId, Iterable<MatchState> matches) =>
    playerLinesIn(playerId, matches.map(matchLinesOf).nonNulls);

/// [playerId]'s career over [matches], oldest first, or null when they were
/// picked in none. The same numbers [computeStats] gives for those matches.
PlayerStats? careerOf(String playerId, Iterable<MatchLines> matches) {
  final career = PlayerCareerBuilder();
  for (final match in matches) {
    final line = match.lineOf(playerId);
    if (line != null) career.add(line, match.teamById(line.teamId).name);
  }
  return career.matches == 0 ? null : career.build(playerId);
}

/// Adds a player's lines up into [PlayerStats].
class PlayerCareerBuilder {
  int matches = 0;
  String _name = '';
  String _teamId = '';
  String _teamName = '';

  int _innings = 0;
  int _notOuts = 0;
  int _runs = 0;
  int _balls = 0;
  int _fours = 0;
  int _sixes = 0;
  int _fifties = 0;
  int _hundreds = 0;
  int _ducks = 0;
  HighScore? _high;

  int _spells = 0;
  int _legalBalls = 0;
  int _runsConceded = 0;
  int _wickets = 0;
  int _maidens = 0;
  int _dots = 0;
  int _wides = 0;
  int _noBalls = 0;
  BestBowling? _best;

  int _catches = 0;
  int _stumpings = 0;
  int _runOuts = 0;

  int _mvpPoints = 0;
  int _playerOfMatchAwards = 0;
  int _hatTrickSixes = 0;
  int _hatTrickWickets = 0;

  /// One more match, played for the side called [teamName].
  void add(PlayerLine line, String teamName) {
    matches++;
    _name = line.name;
    _teamId = line.teamId;
    _teamName = teamName;
    if (line.batting case final score?) _addInnings(score);
    if (line.bowling case final figures?) _addSpell(figures);
    _catches += line.catches;
    _stumpings += line.stumpings;
    _runOuts += line.runOuts;
    _mvpPoints += line.mvpPoints;
    if (line.playerOfTheMatch) _playerOfMatchAwards++;
    for (final hatTrick in line.hatTricks) {
      if (hatTrick.kind == HatTrickKind.sixes) {
        _hatTrickSixes++;
      } else {
        _hatTrickWickets++;
      }
    }
  }

  void _addInnings(BattingLine score) {
    _innings++;
    if (!score.isOut) _notOuts++;
    _runs += score.runs;
    _balls += score.balls;
    _fours += score.fours;
    _sixes += score.sixes;
    if (score.runs >= 100) {
      _hundreds++;
    } else if (score.runs >= 50) {
      _fifties++;
    }
    if (score.runs == 0 && score.isOut) _ducks++;
    final scored = HighScore(runs: score.runs, notOut: !score.isOut);
    final top = _high;
    if (top == null || scored.beats(top)) _high = scored;
  }

  void _addSpell(BowlingLine figures) {
    _spells++;
    _legalBalls += figures.legalBalls;
    _runsConceded += figures.runs;
    _wickets += figures.wickets;
    _maidens += figures.maidens;
    _dots += figures.dots;
    _wides += figures.wides;
    _noBalls += figures.noBalls;
    final spell = BestBowling(wickets: figures.wickets, runs: figures.runs);
    final top = _best;
    if (top == null || spell.beats(top)) _best = spell;
  }

  PlayerStats build(String id) => PlayerStats(
        playerId: id,
        name: _name,
        teamId: _teamId,
        teamName: _teamName,
        matches: matches,
        batting: BattingStats(
          innings: _innings,
          notOuts: _notOuts,
          runs: _runs,
          balls: _balls,
          fours: _fours,
          sixes: _sixes,
          fifties: _fifties,
          hundreds: _hundreds,
          ducks: _ducks,
          high: _high,
        ),
        bowling: BowlingStats(
          innings: _spells,
          legalBalls: _legalBalls,
          runs: _runsConceded,
          wickets: _wickets,
          maidens: _maidens,
          dots: _dots,
          wides: _wides,
          noBalls: _noBalls,
          best: _best,
        ),
        fielding: FieldingStats(catches: _catches, stumpings: _stumpings, runOuts: _runOuts),
        mvpPoints: _mvpPoints,
        playerOfMatchAwards: _playerOfMatchAwards,
        hatTrickSixes: _hatTrickSixes,
        hatTrickWickets: _hatTrickWickets,
      );
}
