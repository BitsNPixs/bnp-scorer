import 'package:cricket_engine/cricket_engine.dart';
import 'package:match_view/match_view.dart';

/// A tournament's page, read back from `tournamentView`
/// (`packages/match_view`): everything its tabs show, already worked out.
/// The organiser's phone makes the view itself; everyone else reads the copy
/// the server stores. Either way the screen only displays.
class CupPage {
  const CupPage({
    required this.id,
    required this.name,
    required this.fixtures,
    required this.tables,
    required this.bracket,
    required this.prizes,
    required this.book,
    this.logoUrl,
    this.city,
    this.ballLabel,
    this.dates,
    this.championName,
    this.bestPlayer,
    this.entryFee,
    this.rules,
  });

  final String id;
  final String name;
  final String? logoUrl;
  final String? city;

  /// "Tennis ball", when the organiser said.
  final String? ballLabel;

  /// The first and last dated game.
  final ({DateTime first, DateTime last})? dates;

  /// Null until the title is decided.
  final String? championName;

  /// The player of the tournament, once it is decided.
  final String? bestPlayer;
  final List<PageFixture> fixtures;

  /// Empty for a knockout cup.
  final List<GroupTable> tables;

  /// Empty for a league without knockouts.
  final List<PageGame> bracket;
  final List<Prize> prizes;
  final int? entryFee;
  final String? rules;
  final StatsBook book;
}

/// One scheduled game of a [CupPage].
class PageFixture {
  const PageFixture({
    required this.id,
    required this.label,
    required this.teamA,
    required this.teamB,
    this.scheduledAt,
    this.venue,
    this.matchId,
    this.unneeded = false,
    this.live = false,
    this.result,
  });

  final String id;
  final String label;

  /// The sides' names.
  final String teamA;
  final String teamB;
  final DateTime? scheduledAt;
  final String? venue;
  final String? matchId;

  /// A Super Over that no longer decides anything.
  final bool unneeded;

  /// Being played now. Its score is the match's own, never part of the page.
  final bool live;

  /// How it ended, in words ("Lions won by 12 runs"). Null until finished.
  final String? result;

  bool get finished => result != null;

  /// A match to open: one being played or finished.
  bool get started => live || finished;
}

/// One knockout game of a [CupPage], set up yet or not.
class PageGame {
  const PageGame({
    required this.id,
    required this.label,
    required this.round,
    required this.a,
    required this.b,
    this.winnerTeamId,
  });

  final String id;
  final String label;
  final String round;
  final PageSide a;
  final PageSide b;
  final String? winnerTeamId;
}

/// One side of a [PageGame]: the team once known, and what to call the side
/// either way ("Lions", "Winner of Semi-final 1").
class PageSide {
  const PageSide({required this.name, this.teamId, this.bye = false});

  final String? teamId;
  final String name;

  /// Drawn straight into this round of a cup.
  final bool bye;
}

/// Reads a `tournamentView`. Throws on one this app cannot read, as from a
/// newer version.
CupPage parseCupPage(Json view) {
  final version = view['v'];
  if (version is int && version > tournamentViewVersion) {
    throw const FormatException('This was made by a newer version of BNP Scorer.');
  }
  List<Json> list(Object? value) => (value as List<Object?>? ?? const []).cast<Json>();
  DateTime? date(Object? value) => value == null ? null : DateTime.parse(value as String);
  final teamNames = {for (final team in list(view['teams'])) team['id']! as String: team['name']! as String};
  final dates = view['dates'] as Json?;
  PageSide side(Object? data) {
    final json = data! as Json;
    return PageSide(teamId: json['teamId'] as String?, name: json['name']! as String, bye: json['bye'] == true);
  }

  return CupPage(
    id: view['id']! as String,
    name: view['name']! as String,
    logoUrl: view['logoUrl'] as String?,
    city: view['city'] as String?,
    ballLabel: view['ballTypeLabel'] as String?,
    dates: dates == null ? null : (first: date(dates['first'])!, last: date(dates['last'])!),
    championName: (view['champion'] as Json?)?['name'] as String?,
    bestPlayer: (view['playerOfTheTournament'] as Json?)?['name'] as String?,
    fixtures: [
      for (final fixture in list(view['fixtures']))
        PageFixture(
          id: fixture['id']! as String,
          label: fixture['label']! as String,
          teamA: teamNames[fixture['teamAId']]!,
          teamB: teamNames[fixture['teamBId']]!,
          scheduledAt: date(fixture['scheduledAt']),
          venue: fixture['venue'] as String?,
          matchId: fixture['matchId'] as String?,
          unneeded: fixture['unneeded'] == true,
          live: fixture['live'] == true,
          result: (fixture['match'] as Json?)?['status'] as String?,
        ),
    ],
    tables: [
      for (final table in list(view['tables']))
        GroupTable(
          name: table['name'] as String?,
          teams: [for (final row in list(table['rows'])) parseTeamStats(row)],
        ),
    ],
    bracket: [
      for (final game in list(view['bracket']))
        PageGame(
          id: game['id']! as String,
          label: game['label']! as String,
          round: game['round']! as String,
          a: side(game['a']),
          b: side(game['b']),
          winnerTeamId: game['winnerTeamId'] as String?,
        ),
    ],
    prizes: [for (final prize in list(view['prizes'])) Prize.fromJson(prize)],
    entryFee: view['entryFee'] as int?,
    rules: view['rules'] as String?,
    book: parseStatsBook(view['stats']! as Json),
  );
}
