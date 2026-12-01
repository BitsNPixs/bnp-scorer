/// Career numbers for players and teams, derived from finished matches. They
/// are never stored: replay the matches and call [computeStats] again.
library;

import 'hat_tricks.dart';
import 'models.dart';
import 'state.dart';

/// Stats are reported in six-ball overs, whatever a match was played with.
const _statBallsPerOver = 6;

const pointsForWin = 2;
const pointsForTie = 1;
const pointsForNoResult = 1;

const _pointsPerFour = 1;
const _pointsPerSix = 2;
const _pointsPerThirty = 5;
const _pointsPerFifty = 10;
const _pointsPerHundred = 20;
const _pointsPerWicket = 20;
const _pointsPerMaiden = 10;
const _pointsPerDismissalAssist = 8;

/// The winning side counts for more when choosing Player of the Match.
const _winningSideWeight = 1.25;

/// MVP points earned by each player in [match]: a run is a point, with bonuses
/// for boundaries and milestones, 20 a wicket, 10 a maiden, and 8 for a catch,
/// stumping or run out.
Map<String, int> matchPoints(MatchState match) {
  final points = <String, int>{};
  void add(String playerId, int value) =>
      points[playerId] = (points[playerId] ?? 0) + value;

  for (final innings in match.innings) {
    for (final b in innings.batters) {
      add(b.playerId, b.runs + b.fours * _pointsPerFour + b.sixes * _pointsPerSix);
      if (b.runs >= 100) {
        add(b.playerId, _pointsPerHundred);
      } else if (b.runs >= 50) {
        add(b.playerId, _pointsPerFifty);
      } else if (b.runs >= 30) {
        add(b.playerId, _pointsPerThirty);
      }
      final dismissal = b.dismissal;
      final fielder = dismissal?.fielderId;
      if (dismissal != null && fielder != null && dismissal.type.isFieldingAssist) {
        add(fielder, _pointsPerDismissalAssist);
      }
    }
    for (final figures in innings.bowlers) {
      add(figures.playerId, figures.wickets * _pointsPerWicket + figures.maidens * _pointsPerMaiden);
    }
  }
  return points;
}

/// The best performer of a finished match, or null for a Super Over, a match
/// with no result, or a match where nobody did anything.
String? playerOfTheMatch(MatchState match) {
  final result = match.result;
  if (result == null || result.kind == ResultKind.noResult || match.setup.rules.superOver) {
    return null;
  }
  final winner = result.winnerTeamId;
  double weighted(MapEntry<String, int> entry) {
    final onWinningSide = winner != null && match.setup.teamById(winner).hasPlayer(entry.key);
    return entry.value * (onWinningSide ? _winningSideWeight : 1);
  }

  final ranked = matchPoints(match).entries.where((e) => e.value > 0).toList();
  if (ranked.isEmpty) return null;
  return ranked.reduce((best, e) => weighted(e) > weighted(best) ? e : best).key;
}

class HighScore {
  const HighScore({required this.runs, required this.notOut});

  final int runs;
  final bool notOut;

  bool beats(HighScore other) =>
      runs > other.runs || (runs == other.runs && notOut && !other.notOut);
}

class BestBowling {
  const BestBowling({required this.wickets, required this.runs});

  final int wickets;
  final int runs;

  bool beats(BestBowling other) =>
      wickets > other.wickets || (wickets == other.wickets && runs < other.runs);
}

class BattingStats {
  const BattingStats({
    this.innings = 0,
    this.notOuts = 0,
    this.runs = 0,
    this.balls = 0,
    this.fours = 0,
    this.sixes = 0,
    this.fifties = 0,
    this.hundreds = 0,
    this.ducks = 0,
    this.high,
  });

  final int innings;
  final int notOuts;
  final int runs;
  final int balls;
  final int fours;
  final int sixes;

  /// Scores of 50 to 99. A hundred counts only as a hundred.
  final int fifties;
  final int hundreds;

  /// Out without scoring. Nought not out is not a duck.
  final int ducks;
  final HighScore? high;

  int get dismissals => innings - notOuts;

  /// Runs per dismissal. Null until the batter has been out.
  double? get average => dismissals == 0 ? null : runs / dismissals;

  double? get strikeRate => balls == 0 ? null : runs * 100 / balls;
}

class BowlingStats {
  const BowlingStats({
    this.innings = 0,
    this.legalBalls = 0,
    this.runs = 0,
    this.wickets = 0,
    this.maidens = 0,
    this.dots = 0,
    this.wides = 0,
    this.noBalls = 0,
    this.best,
  });

  final int innings;
  final int legalBalls;
  final int runs;
  final int wickets;
  final int maidens;
  final int dots;
  final int wides;
  final int noBalls;
  final BestBowling? best;

  String get oversText => formatOvers(legalBalls, _statBallsPerOver);

  /// Runs per over.
  double? get economy => legalBalls == 0 ? null : runs * _statBallsPerOver / legalBalls;

  /// Runs per wicket.
  double? get average => wickets == 0 ? null : runs / wickets;

  /// Balls per wicket.
  double? get strikeRate => wickets == 0 ? null : legalBalls / wickets;
}

class FieldingStats {
  const FieldingStats({this.catches = 0, this.stumpings = 0, this.runOuts = 0});

  final int catches;
  final int stumpings;
  final int runOuts;
}

class PlayerStats {
  const PlayerStats({
    required this.playerId,
    required this.name,
    required this.teamId,
    required this.teamName,
    required this.matches,
    required this.batting,
    required this.bowling,
    required this.fielding,
    required this.mvpPoints,
    required this.playerOfMatchAwards,
    this.hatTrickSixes = 0,
    this.hatTrickWickets = 0,
  });

  final String playerId;
  final String name;

  /// The side in the player's most recent match.
  final String teamId;
  final String teamName;
  final int matches;
  final BattingStats batting;
  final BowlingStats bowling;
  final FieldingStats fielding;
  final int mvpPoints;
  final int playerOfMatchAwards;

  /// Hat-tricks of sixes and of wickets ([hatTricksOf] has the rules).
  final int hatTrickSixes;
  final int hatTrickWickets;
}

enum MatchOutcome { won, lost, tied, noResult }

/// How long a match was, for career tables split by format. Decided by the
/// overs a side gets, whatever the balls per over.
enum MatchFormat {
  t10('T10'),
  t20('T20'),
  long('20+');

  const MatchFormat(this.label);

  final String label;
}

/// Up to ten overs is T10, up to twenty is T20, anything longer is 20+.
MatchFormat formatOf(MatchRules rules) => switch (rules.oversPerInnings) {
      <= 10 => MatchFormat.t10,
      <= 20 => MatchFormat.t20,
      _ => MatchFormat.long,
    };

/// One player's part in one finished match: enough for recent form, a debut
/// and a last match. [batting] and [bowling] are null when the player did not
/// bat or bowl. Dates are not here: the match log carries none, so the app
/// joins them by [matchId].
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
    required this.batting,
    required this.bowling,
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
  final BatterScore? batting;
  final BowlerFigures? bowling;
}

/// [playerId]'s line for every finished match they were picked in, in the
/// order of [matches]. The same matches are left out as in [computeStats]:
/// unfinished ones and Super Overs.
List<PlayerMatchLine> playerMatchLines(String playerId, Iterable<MatchState> matches) {
  final lines = <PlayerMatchLine>[];
  for (final match in matches) {
    final result = match.result;
    if (!_countsForStats(match, result)) continue;
    final setup = match.setup;
    final Team own;
    if (setup.teamA.hasPlayer(playerId)) {
      own = setup.teamA;
    } else if (setup.teamB.hasPlayer(playerId)) {
      own = setup.teamB;
    } else {
      continue;
    }
    final other = own.id == setup.teamA.id ? setup.teamB : setup.teamA;
    BatterScore? batting;
    BowlerFigures? bowling;
    for (final innings in match.innings) {
      batting ??= innings.batters.where((b) => b.playerId == playerId).firstOrNull;
      bowling ??= innings.bowlers.where((b) => b.playerId == playerId).firstOrNull;
    }
    lines.add(PlayerMatchLine(
      matchId: setup.id,
      teamId: own.id,
      teamName: own.name,
      opponentId: other.id,
      opponentName: other.name,
      venue: setup.venue,
      format: formatOf(setup.rules),
      outcome: _outcomeFor(own.id, result!),
      batting: batting,
      bowling: bowling,
    ));
  }
  return lines;
}

/// Finished, with a result, and not a Super Over.
bool _countsForStats(MatchState match, MatchResult? result) =>
    match.isCompleted && result != null && !match.setup.rules.superOver;

MatchOutcome _outcomeFor(String teamId, MatchResult result) => switch (result) {
      MatchResult(kind: ResultKind.noResult) => MatchOutcome.noResult,
      MatchResult(winnerTeamId: null) => MatchOutcome.tied,
      MatchResult(:final winnerTeamId) when winnerTeamId == teamId => MatchOutcome.won,
      _ => MatchOutcome.lost,
    };

class TeamStats {
  const TeamStats({
    required this.teamId,
    required this.name,
    required this.won,
    required this.lost,
    required this.tied,
    required this.noResults,
    required this.runsFor,
    required this.runsAgainst,
    required this.oversFaced,
    required this.oversBowled,
    required this.highest,
    required this.lowest,
    required this.form,
  });

  final String teamId;
  final String name;
  final int won;
  final int lost;
  final int tied;
  final int noResults;
  final int runsFor;
  final int runsAgainst;

  /// Decimal overs for run rates, so 10.3 overs is 10.5 here.
  final double oversFaced;
  final double oversBowled;
  final int highest;
  final int lowest;

  /// Results in the order they were played.
  final List<MatchOutcome> form;

  int get played => won + lost + tied + noResults;
  int get points => won * pointsForWin + tied * pointsForTie + noResults * pointsForNoResult;

  /// Net run rate: runs per over scored minus runs per over conceded. A side
  /// bowled out is charged its full quota of overs. Abandoned matches are left
  /// out, because the two sides did not face the same overs.
  double? get netRunRate {
    if (oversFaced == 0 || oversBowled == 0) return null;
    return runsFor / oversFaced - runsAgainst / oversBowled;
  }
}

class StatsBook {
  const StatsBook({required this.players, required this.teams, required this.matches});

  /// Finished matches counted.
  final int matches;

  /// Everyone who played, in no particular order.
  final List<PlayerStats> players;

  /// Most points first, then net run rate.
  final List<TeamStats> teams;

  bool get isEmpty => matches == 0;

  /// Players who batted: most runs first, then the faster scorer.
  List<PlayerStats> get batters {
    final list = [
      for (final p in players)
        if (p.batting.innings > 0) p,
    ];
    return list
      ..sort((a, b) {
        final runs = b.batting.runs.compareTo(a.batting.runs);
        if (runs != 0) return runs;
        final rate = (b.batting.strikeRate ?? 0).compareTo(a.batting.strikeRate ?? 0);
        return rate != 0 ? rate : a.name.compareTo(b.name);
      });
  }

  /// Everyone with MVP points, best first.
  List<PlayerStats> get mvp {
    final list = players.where((p) => p.mvpPoints > 0).toList();
    return list
      ..sort((a, b) {
        final points = b.mvpPoints.compareTo(a.mvpPoints);
        return points != 0 ? points : a.name.compareTo(b.name);
      });
  }

  /// Players who hit a boundary: most fours and sixes first, then most sixes.
  List<PlayerStats> get boundaryHitters {
    int boundaries(PlayerStats p) => p.batting.fours + p.batting.sixes;
    final list = players.where((p) => boundaries(p) > 0).toList();
    return list
      ..sort((a, b) {
        final total = boundaries(b).compareTo(boundaries(a));
        if (total != 0) return total;
        final sixes = b.batting.sixes.compareTo(a.batting.sixes);
        return sixes != 0 ? sixes : a.name.compareTo(b.name);
      });
  }

  /// Players who bowled: most wickets first, then the cheaper bowler.
  List<PlayerStats> get bowlers {
    final list = [
      for (final p in players)
        if (p.bowling.innings > 0) p,
    ];
    return list
      ..sort((a, b) {
        final wickets = b.bowling.wickets.compareTo(a.bowling.wickets);
        if (wickets != 0) return wickets;
        final economy = (a.bowling.economy ?? 0).compareTo(b.bowling.economy ?? 0);
        return economy != 0 ? economy : a.name.compareTo(b.name);
      });
  }
}

/// Builds the book from [matches], oldest first. Unfinished matches are left
/// out, so a live match joins the numbers once it has a result, and so are
/// Super Overs, which decide a tie but are not part of the record. [entrants] are
/// listed even if they have not played yet.
StatsBook computeStats(Iterable<MatchState> matches, {Iterable<Team> entrants = const []}) {
  final players = <String, _PlayerBuilder>{};
  final teams = <String, _TeamBuilder>{
    for (final team in entrants) team.id: _TeamBuilder()..name = team.name,
  };
  var counted = 0;

  for (final match in matches) {
    final result = match.result;
    if (!_countsForStats(match, result)) continue;
    result!;
    counted++;
    final setup = match.setup;

    for (final team in [setup.teamA, setup.teamB]) {
      final record = teams.putIfAbsent(team.id, _TeamBuilder.new)..name = team.name;
      record.form.add(_outcomeFor(team.id, result));
      for (final player in team.players) {
        players.putIfAbsent(player.id, _PlayerBuilder.new)
          ..matches += 1
          ..name = player.name
          ..teamId = team.id
          ..teamName = team.name;
      }
    }

    matchPoints(match).forEach((id, points) => players[id]?.mvpPoints += points);
    players[playerOfTheMatch(match)]?.playerOfMatchAwards += 1;
    for (final hatTrick in hatTricksIn(match)) {
      final player = players[hatTrick.playerId];
      if (player == null) continue;
      if (hatTrick.kind == HatTrickKind.sixes) {
        player.hatTrickSixes++;
      } else {
        player.hatTrickWickets++;
      }
    }

    for (final innings in match.innings) {
      final batting = setup.teamById(innings.battingTeamId);
      if (result.kind != ResultKind.noResult) {
        final overs = _oversForRunRate(innings, batting, setup.rules);
        teams[innings.battingTeamId]!.addInningsBatted(innings.runs, overs);
        teams[innings.bowlingTeamId]!.addInningsBowled(innings.runs, overs);
      }

      for (final score in innings.batters) {
        players[score.playerId]!.addInnings(score);
        final dismissal = score.dismissal;
        final fielder = players[dismissal?.fielderId];
        if (dismissal != null && fielder != null) fielder.addDismissal(dismissal.type);
      }
      for (final figures in innings.bowlers) {
        players[figures.playerId]!.addSpell(figures);
      }
    }
  }

  final book = [for (final team in teams.entries) team.value.build(team.key)];
  book.sort((a, b) {
    final points = b.points.compareTo(a.points);
    if (points != 0) return points;
    final rate = (b.netRunRate ?? 0).compareTo(a.netRunRate ?? 0);
    return rate != 0 ? rate : a.name.compareTo(b.name);
  });
  return StatsBook(
    matches: counted,
    players: [for (final player in players.entries) player.value.build(player.key)],
    teams: List.unmodifiable(book),
  );
}

double _oversForRunRate(InningsState innings, Team batting, MatchRules rules) {
  final allOut = innings.wickets >= rules.maxWicketsFor(batting.players.length);
  final balls = allOut ? innings.maxBalls : innings.legalBalls;
  return balls / innings.ballsPerOver;
}

class _PlayerBuilder {
  int matches = 0;
  String name = '';
  String teamId = '';
  String teamName = '';

  int innings = 0;
  int notOuts = 0;
  int runs = 0;
  int balls = 0;
  int fours = 0;
  int sixes = 0;
  int fifties = 0;
  int hundreds = 0;
  int ducks = 0;
  HighScore? high;

  int spells = 0;
  int legalBalls = 0;
  int runsConceded = 0;
  int wickets = 0;
  int maidens = 0;
  int dots = 0;
  int wides = 0;
  int noBalls = 0;
  BestBowling? best;

  int catches = 0;
  int stumpings = 0;
  int runOuts = 0;

  int mvpPoints = 0;
  int playerOfMatchAwards = 0;
  int hatTrickSixes = 0;
  int hatTrickWickets = 0;

  void addInnings(BatterScore score) {
    innings++;
    if (!score.isOut) notOuts++;
    runs += score.runs;
    balls += score.balls;
    fours += score.fours;
    sixes += score.sixes;
    if (score.runs >= 100) {
      hundreds++;
    } else if (score.runs >= 50) {
      fifties++;
    }
    if (score.runs == 0 && score.isOut) ducks++;
    final scored = HighScore(runs: score.runs, notOut: !score.isOut);
    final top = high;
    if (top == null || scored.beats(top)) high = scored;
  }

  void addSpell(BowlerFigures figures) {
    spells++;
    legalBalls += figures.legalBalls;
    runsConceded += figures.runs;
    wickets += figures.wickets;
    maidens += figures.maidens;
    dots += figures.dots;
    wides += figures.wides;
    noBalls += figures.noBalls;
    final spell = BestBowling(wickets: figures.wickets, runs: figures.runs);
    final top = best;
    if (top == null || spell.beats(top)) best = spell;
  }

  void addDismissal(DismissalType type) {
    switch (type) {
      case DismissalType.caught:
        catches++;
      case DismissalType.stumped:
        stumpings++;
      case DismissalType.runOut:
        runOuts++;
      default:
        break;
    }
  }

  PlayerStats build(String id) => PlayerStats(
        playerId: id,
        name: name,
        teamId: teamId,
        teamName: teamName,
        matches: matches,
        batting: BattingStats(
          innings: innings,
          notOuts: notOuts,
          runs: runs,
          balls: balls,
          fours: fours,
          sixes: sixes,
          fifties: fifties,
          hundreds: hundreds,
          ducks: ducks,
          high: high,
        ),
        bowling: BowlingStats(
          innings: spells,
          legalBalls: legalBalls,
          runs: runsConceded,
          wickets: wickets,
          maidens: maidens,
          dots: dots,
          wides: wides,
          noBalls: noBalls,
          best: best,
        ),
        fielding: FieldingStats(catches: catches, stumpings: stumpings, runOuts: runOuts),
        mvpPoints: mvpPoints,
        playerOfMatchAwards: playerOfMatchAwards,
        hatTrickSixes: hatTrickSixes,
        hatTrickWickets: hatTrickWickets,
      );
}

class _TeamBuilder {
  String name = '';
  final form = <MatchOutcome>[];
  int runsFor = 0;
  int runsAgainst = 0;
  double oversFaced = 0;
  double oversBowled = 0;
  int? highest;
  int? lowest;

  void addInningsBatted(int runs, double overs) {
    runsFor += runs;
    oversFaced += overs;
    final top = highest;
    final bottom = lowest;
    if (top == null || runs > top) highest = runs;
    if (bottom == null || runs < bottom) lowest = runs;
  }

  void addInningsBowled(int runs, double overs) {
    runsAgainst += runs;
    oversBowled += overs;
  }

  TeamStats build(String id) => TeamStats(
        teamId: id,
        name: name,
        won: form.where((o) => o == MatchOutcome.won).length,
        lost: form.where((o) => o == MatchOutcome.lost).length,
        tied: form.where((o) => o == MatchOutcome.tied).length,
        noResults: form.where((o) => o == MatchOutcome.noResult).length,
        runsFor: runsFor,
        runsAgainst: runsAgainst,
        oversFaced: oversFaced,
        oversBowled: oversBowled,
        highest: highest ?? 0,
        lowest: lowest ?? 0,
        form: List.unmodifiable(form),
      );
}
