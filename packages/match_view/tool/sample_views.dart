// Writes sample API answers for previewing the website's match and
// tournament pages (site/match.html, site/matches.html,
// site/tournament.html, site/tournaments.html) without real ones:
//   dart run tool/sample_views.dart <folder>
// Every match is played through the real engine with a fixed seed, so the
// samples are legal scorecards and the same on every run.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cricket_engine/cricket_engine.dart';
import 'package:match_view/match_view.dart';

Team _team(String id, String name, List<String> players) => Team(
      id: id,
      name: name,
      captainId: '${id}1',
      keeperId: '${id}4',
      players: [for (final (i, p) in players.indexed) Player(id: '$id${i + 1}', name: p)],
    );

MatchSetup _setup(String id, String a, String b, {int overs = 10, String? venue}) => MatchSetup(
      id: id,
      teamA: _team('${id}a', a, const ['Arun Kumar', 'Bala S', 'Charles D', 'Dinesh R', 'Ezhil M', 'Farook A', 'Ganesh P', 'Hari V']),
      teamB: _team('${id}b', b, const ['Imran K', 'Jeeva T', 'Karthik N', 'Livin D', 'Mani S', 'Naveen J', 'Prabhu R', 'Subash A']),
      rules: MatchRules(oversPerInnings: overs),
      tossWinnerId: '${id}a',
      tossDecision: TossDecision.bat,
      venue: venue,
    );

/// Plays [setup] with a seeded dice until it ends or [stopAt] says so.
MatchState _play(MatchSetup setup, int seed, {bool Function(MatchState)? stopAt}) {
  final dice = Random(seed);
  final events = <MatchEvent>[];
  final at = DateTime.utc(2026, 11, 27, 10);
  var state = ScoringEngine.replay(setup, events);
  void add(MatchEvent e) {
    state = ScoringEngine.apply(setup, events, e);
    events.add(e);
  }

  String id() => 'e${events.length}';
  while (!state.isCompleted && !(stopAt?.call(state) ?? false)) {
    final inn = state.current;
    switch (state.phase) {
      case MatchPhase.awaitingOpeners || MatchPhase.inningsBreak:
        final next = state.phase == MatchPhase.inningsBreak ? setup.opponentOf(inn.battingTeamId) : setup.teamById(inn.battingTeamId);
        add(OpenersSelected(id: id(), at: at, strikerId: next.players[0].id, nonStrikerId: next.players[1].id));
      case MatchPhase.awaitingBowler:
        final free = inn.eligibleBowlerIds;
        add(BowlerChanged(id: id(), at: at, bowlerId: free[(4 + dice.nextInt(4)) % free.length]));
      case MatchPhase.awaitingBatter:
        add(NewBatter(id: id(), at: at, batterId: inn.availableBatterIds.first));
      case MatchPhase.inPlay:
        final roll = dice.nextInt(100);
        if (roll < 6) {
          final fielder = setup.teamById(inn.bowlingTeamId).players[dice.nextInt(4)].id;
          add(BallBowled(
            id: id(),
            at: at,
            wicket: roll < 2
                ? Wicket(type: DismissalType.bowled, batterOutId: inn.strikerId!)
                : Wicket(type: DismissalType.caught, batterOutId: inn.strikerId!, fielderId: fielder),
          ));
        } else if (roll < 11) {
          add(BallBowled(id: id(), at: at, extra: ExtraType.wide));
        } else {
          final runs = roll < 40 ? 0 : roll < 68 ? 1 : roll < 78 ? 2 : roll < 91 ? 4 : 6;
          add(BallBowled(id: id(), at: at, runsOffBat: runs, boundary: runs >= 4));
        }
      case MatchPhase.completed:
        break;
    }
  }
  return state;
}

/// What the API adds to a stored card or view before sending it.
Json _sent(Json copy, String state, String owner, String saved) =>
    {...copy, 'state': state, 'ownerName': owner, 'sourceUpdateTime': saved, 'seq': 0};

const _squads = [
  ['Arun Kumar', 'Bala S', 'Charles D', 'Dinesh R', 'Ezhil M', 'Farook A', 'Ganesh P', 'Hari V'],
  ['Imran K', 'Jeeva T', 'Karthik N', 'Livin D', 'Mani S', 'Naveen J', 'Prabhu R', 'Subash A'],
  ['Anto J', 'Benny R', 'Cyril M', 'David S', 'Edwin P', 'Felix A', 'George T', 'Henry L'],
  ['Ilango V', 'Jothi K', 'Kumar S', 'Lenin R', 'Murugan P', 'Nithin A', 'Prakash D', 'Selvan M'],
];

/// A cup of four: [id] with the teams [names].
Tournament _cup(String id, String name, List<String> names, {required bool knockout}) {
  final teams = [for (final (i, team) in names.indexed) _team('$id${'abcd'[i]}', team, _squads[i])];
  return Tournament(
    id: id,
    name: name,
    oversPerInnings: 6,
    hasFinal: true,
    format: knockout ? TournamentFormat.knockout : TournamentFormat.league,
    teams: teams,
    fixtures: knockout ? knockoutFixtures([for (final t in teams) t.id]) : roundRobinFixtures(teams),
    createdAt: DateTime.utc(2026, 11, 20),
    venue: 'Panchayat Ground',
    city: 'Marthandam',
    ballType: BallType.tennis,
    prizes: const [
      Prize(title: 'Winner', reward: '₹25,000 + trophy'),
      Prize(title: 'Runner-up', reward: '₹10,000'),
      Prize(title: 'Player of the tournament', reward: 'A bat'),
    ],
    entryFee: 2000,
    rules: 'Tennis ball. Six overs a side, two overs a bowler at most.\nNo lbw. A tied knockout game goes to a Super Over.',
  );
}

/// [cup] with [play] of its games started: each to the end, except that
/// [liveAt] (when given) stops after 20 balls. Knockout rounds are set up as
/// they become known.
(TournamentProgress, Map<String, MatchState>) _playCup(Tournament cup, int play, {int? liveAt}) {
  final states = <String, MatchState>{};
  var started = 0;
  while (started < play) {
    final open = cup.fixtures.where((f) => f.matchId == null).toList();
    if (open.isEmpty) {
      final next = progressOf(cup, states).nextRound;
      if (next.isEmpty) break;
      cup = cup.withFixtures(next);
      continue;
    }
    final fixture = open.first;
    final setup = MatchSetup(
      id: '${cup.id}m$started',
      teamA: cup.teamById(fixture.teamAId),
      teamB: cup.teamById(fixture.teamBId),
      rules: MatchRules(oversPerInnings: cup.oversPerInnings),
      tossWinnerId: fixture.teamAId,
      tossDecision: TossDecision.bat,
      venue: cup.venue,
    );
    states[setup.id] = _play(setup, 20 + started, stopAt: started == liveAt ? (s) => s.current.legalBalls >= 20 : null);
    cup = cup.withMatch(fixture.id, setup.id);
    started++;
  }
  return (progressOf(cup, states), states);
}

/// Sample answers of `/v1/tournaments` and `/v1/tournaments/{id}`, with the
/// match being played in the first cup as `/v1/matches/{id}` would send it.
void _writeCups(Directory out, String saved) {
  final at = DateTime.now().toUtc();
  var league = _cup('cup1', 'Marthandam Night Cup', const ['Melpuram Kings', 'Marthandam Strikers', 'Kuzhithurai Lions', 'Eraniel Eagles'], knockout: false);
  for (final (i, fixture) in league.fixtures.indexed) {
    league = league.withFixtureDate(fixture.id, at.add(Duration(days: i - 4, hours: 2)));
  }
  final cups = [
    _playCup(league, 5, liveAt: 4),
    _playCup(_cup('cup2', 'Kuzhithurai Knockout', const ['Thuckalay Titans', 'Nagercoil Royals', 'Colachel Chargers', 'Karungal Warriors'], knockout: true), 9),
    _playCup(_cup('cup3', 'Pongal Trophy', const ['Home Team', 'Trillers', 'Village Boys', 'Sunday XI'], knockout: false), 0),
  ];
  File('${out.path}/tournaments.json').writeAsStringSync(jsonEncode({
    'tournaments': [for (final (progress, _) in cups) {...tournamentCard(progress), 'ownerName': 'Aswin'}],
    'next': null,
  }));
  for (final (progress, states) in cups) {
    final id = progress.tournament.id;
    File('${out.path}/$id.json').writeAsStringSync(jsonEncode({...tournamentView(progress), 'ownerName': 'Aswin'}));
    stdout.writeln('$id: ${tournamentStageOf(progress).name}, ${progress.finishedCount} of ${progress.totalCount}');
    for (final state in states.values.where((s) => !s.isCompleted)) {
      File('${out.path}/${state.setup.id}.json').writeAsStringSync(jsonEncode(_sent(matchView(state), 'live', 'Aswin', saved)));
    }
  }
}

void main(List<String> args) {
  final out = Directory(args.isEmpty ? 'build/sample_views' : args.first)..createSync(recursive: true);
  final now = DateTime.now().toUtc();
  String ago(Duration d) => now.subtract(d).toIso8601String();

  final matches = [
    (
      state: _play(_setup('live1', 'Melpuram Kings', 'Marthandam Strikers', venue: 'Panchayat Ground'), 7,
          stopAt: (s) => s.innings.length == 2 && s.current.legalBalls >= 40),
      now: 'live',
      owner: 'Aswin',
      saved: ago(const Duration(seconds: 20)),
    ),
    (
      state: _play(_setup('live2', 'Thuckalay Titans', 'Nagercoil Royals', overs: 8), 3, stopAt: (s) => s.current.legalBalls >= 21),
      now: 'live',
      owner: 'Lewis',
      saved: ago(const Duration(minutes: 1)),
    ),
    (
      state: _play(_setup('done1', 'Colachel Chargers', 'Kuzhithurai Lions', venue: 'St Mary\'s School Ground'), 11),
      now: 'finished',
      owner: 'Aswin',
      saved: ago(const Duration(hours: 3)),
    ),
    (
      state: _play(_setup('done2', 'Karungal Warriors', 'Eraniel Eagles', overs: 6), 5),
      now: 'finished',
      owner: 'Ananth Stephen',
      saved: ago(const Duration(days: 1, hours: 2)),
    ),
    (
      state: _play(_setup('stop1', 'Home Team', 'Trillers', overs: 5), 2, stopAt: (s) => s.current.legalBalls >= 9),
      now: 'stopped',
      owner: 'Aswin',
      saved: ago(const Duration(days: 2)),
    ),
  ];

  File('${out.path}/matches.json').writeAsStringSync(jsonEncode({
    'matches': [for (final m in matches) _sent(matchCard(m.state), m.now, m.owner, m.saved)],
    'next': null,
  }));
  for (final m in matches) {
    File('${out.path}/${m.state.setup.id}.json')
        .writeAsStringSync(jsonEncode(_sent(matchView(m.state), m.now, m.owner, m.saved)));
    stdout.writeln('${m.state.setup.id}: ${matchStatus(m.state)}');
  }
  _writeCups(out, ago(const Duration(seconds: 20)));
}
