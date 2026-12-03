import 'dart:async';

import 'package:bnp_api/awards.dart';
import 'package:bnp_api/cups.dart';
import 'package:bnp_api/store.dart';
import 'package:cricket_engine/cricket_engine.dart';

final _at = DateTime.utc(2026, 11, 27);

/// A `matches/{id}` document as the app publishes it: Lions v Tigers, two a
/// side, one over each, with [balls] singles bowled. [finished]: Lions bat
/// their over out for 6 and Tigers get them in two balls (Dev 6 and 1).
Json matchDoc({String id = 'm1', int balls = 2, Object? schema = 1, bool finished = false}) {
  if (finished) balls = 6;
  final setup = MatchSetup(
    id: id,
    teamA: Team(id: 'a', name: 'Lions', players: const [Player(id: 'a1', name: 'Asha'), Player(id: 'a2', name: 'Bilal')]),
    teamB: Team(id: 'b', name: 'Tigers', players: const [Player(id: 'b1', name: 'Dev'), Player(id: 'b2', name: 'Esha')]),
    rules: MatchRules(oversPerInnings: 1),
    tossWinnerId: 'a',
    tossDecision: TossDecision.bat,
  );
  final events = <MatchEvent>[
    OpenersSelected(id: 'e0', at: _at, strikerId: 'a1', nonStrikerId: 'a2'),
    BowlerChanged(id: 'e1', at: _at, bowlerId: 'b1'),
    for (var i = 0; i < balls; i++) BallBowled(id: 'b$i', at: _at, runsOffBat: 1),
    if (finished) ...[
      OpenersSelected(id: 'f0', at: _at, strikerId: 'b1', nonStrikerId: 'b2'),
      BowlerChanged(id: 'f1', at: _at, bowlerId: 'a1'),
      BallBowled(id: 'f2', at: _at, runsOffBat: 6, boundary: true),
      BallBowled(id: 'f3', at: _at, runsOffBat: 1),
    ],
  ];
  ScoringEngine.replay(setup, events); // The fixture itself must be legal.
  return {
    'setup': setup.toJson(),
    'events': [for (final e in events) e.toJson()],
    'createdAt': '2026-11-27T10:00:00.000Z',
    'updatedAt': '2026-11-27T10:05:00.000Z',
    'playerIds': ['a1', 'a2', 'b1', 'b2'],
    'ownerUid': 'u1',
    'ownerName': 'Aswin',
    'schema': schema,
  };
}

/// Firestore in memory. Copies get a new update time on every write.
class FakeMatchStore implements MatchStore {
  final matches = <String, SourceMatch>{};
  final cards = <String, Json>{};
  final views = <String, Json>{};
  final lines = <String, Json>{};
  final _copyTimes = <String, String>{};
  var _clock = 0;

  /// Rival writes to slip in just before the next [writeCopies].
  final rivals = <void Function()>[];
  var writes = 0;

  void save(String id, Json data, String updateTime) =>
      matches[id] = SourceMatch(id: id, data: data, updateTime: updateTime);

  /// Stores a copy as another instance of the server would.
  void rivalCopy(String id, String sourceUpdateTime) {
    views[id] = {'sourceUpdateTime': sourceUpdateTime, 'rival': true};
    cards[id] = {'sourceUpdateTime': sourceUpdateTime, 'rival': true};
    _copyTimes[id] = 'copy-${_clock++}';
  }

  @override
  Future<SourceMatch?> readMatch(String id) async => matches[id];

  @override
  Future<CopyState?> readCopy(String id) async {
    final view = views[id];
    if (view == null) return null;
    return CopyState(sourceUpdateTime: view['sourceUpdateTime'] as String?, updateTime: _copyTimes[id]!);
  }

  @override
  Future<void> writeCopies(
    String id, {
    required Json card,
    required Json view,
    required Json? lines,
    required CopyState? seen,
  }) async {
    if (rivals.isNotEmpty) rivals.removeAt(0)();
    if (seen?.updateTime != _copyTimes[id]) throw const CopyChanged();
    cards[id] = card;
    views[id] = view;
    if (lines == null) {
      this.lines.remove(id);
    } else {
      this.lines[id] = lines;
    }
    _copyTimes[id] = 'copy-${_clock++}';
    writes++;
  }

  @override
  Future<void> deleteCopies(String id) async {
    cards.remove(id);
    views.remove(id);
    lines.remove(id);
    _copyTimes.remove(id);
  }

  @override
  Future<({List<SourceMatch> matches, String? nextPageToken})> listMatches({String? pageToken, int pageSize = 50}) async {
    final all = matches.values.toList();
    final from = pageToken == null ? 0 : int.parse(pageToken);
    final to = from + pageSize > all.length ? all.length : from + pageSize;
    return (matches: all.sublist(from, to), nextPageToken: to < all.length ? '$to' : null);
  }
}

/// Lions v Tigers as [matchDoc], but Asha opens with [sixes] sixes in a row
/// off Dev, then [singles] singles; created at [createdAt].
Json hatTrickDoc({
  String id = 'm1',
  int sixes = 3,
  int singles = 0,
  String createdAt = '2026-12-20T10:00:00.000Z',
  bool superOver = false,
  List<Umpire> umpires = const [],
}) {
  final setup = MatchSetup(
    id: id,
    teamA: Team(id: 'a', name: 'Lions', players: const [Player(id: 'a1', name: 'Asha'), Player(id: 'a2', name: 'Bilal')]),
    teamB: Team(id: 'b', name: 'Tigers', players: const [Player(id: 'b1', name: 'Dev'), Player(id: 'b2', name: 'Esha')]),
    rules: MatchRules(oversPerInnings: 1, superOver: superOver),
    tossWinnerId: 'a',
    tossDecision: TossDecision.bat,
    umpires: umpires,
  );
  final events = <MatchEvent>[
    OpenersSelected(id: 'e0', at: _at, strikerId: 'a1', nonStrikerId: 'a2'),
    BowlerChanged(id: 'e1', at: _at, bowlerId: 'b1'),
    for (var i = 0; i < sixes; i++) BallBowled(id: 's$i', at: _at, runsOffBat: 6, boundary: true),
    for (var i = 0; i < singles; i++) BallBowled(id: 'r$i', at: _at, runsOffBat: 1),
  ];
  ScoringEngine.replay(setup, events);
  return {
    'setup': setup.toJson(),
    'events': [for (final e in events) e.toJson()],
    'createdAt': createdAt,
    'updatedAt': createdAt,
    'playerIds': ['a1', 'a2', 'b1', 'b2'],
    'ownerUid': 'u1',
    'ownerName': 'Aswin',
    'schema': 1,
  };
}

/// Awards in memory, with an update time per write like Firestore's.
class FakeAwardStore implements AwardStore {
  final awards = <String, Json>{};
  final _times = <String, String>{};
  final claimed = <String>{};
  var _clock = 0;

  /// What an admin does on the review page (step 3).
  void review(String id, Json fields) {
    awards[id] = {...awards[id]!, ...fields};
    _times[id] = 'award-${_clock++}';
  }

  @override
  Future<List<StoredAward>> awardsOfMatch(String matchId) async => [
        for (final MapEntry(:key, :value) in awards.entries)
          if (value['matchId'] == matchId)
            StoredAward(
              id: key,
              status: value['status'] as String?,
              sourceUpdateTime: value['sourceUpdateTime'] as String?,
              updateTime: _times[key]!,
              withdrawn: value['withdrawn'] == true,
            ),
      ];

  @override
  Future<void> createAward(String id, Json award) async {
    if (awards.containsKey(id)) return;
    awards[id] = award;
    _times[id] = 'award-${_clock++}';
  }

  @override
  Future<void> updateAward(String id, Json fields) async {
    if (!awards.containsKey(id)) return;
    awards[id] = {...awards[id]!, ...fields};
    _times[id] = 'award-${_clock++}';
  }

  @override
  Future<void> deleteAward(String id, {required String seenUpdateTime}) async {
    if (_times[id] != seenUpdateTime) return;
    awards.remove(id);
    _times.remove(id);
  }

  /// Each award's history, oldest first.
  final history = <String, List<Json>>{};

  @override
  Future<void> addHistory(String id, Json entry) async => (history[id] ??= []).add(entry);

  @override
  Future<bool> playerClaimed(String playerId) async => claimed.contains(playerId);
}

Team _cupTeam(String id, String name) => Team(
      id: id,
      name: name,
      players: [for (var i = 1; i <= 3; i++) Player(id: '$id$i', name: '$name $i')],
    );

/// Lions, Tigers and Kings play a one-over league, then a final.
Tournament cupOf({String id = 'cup'}) {
  final teams = [_cupTeam('a', 'Lions'), _cupTeam('b', 'Tigers'), _cupTeam('c', 'Kings')];
  return Tournament(
    id: id,
    name: 'Night Cup',
    oversPerInnings: 1,
    hasFinal: true,
    teams: teams,
    fixtures: roundRobinFixtures(teams),
    createdAt: DateTime.utc(2026, 12, 1),
    prizes: const [Prize(title: 'Winner', reward: '₹10,000')],
  );
}

/// A `tournaments/{id}` document as the app publishes [cup].
Json cupDoc(Tournament cup, {Object? schema = 1}) => {
      ...cup.toPublicJson(),
      'groups': groupsForStore(cup.groups),
      'matchIds': [for (final f in cup.fixtures) ?f.matchId],
      'ownerUid': 'u1',
      'ownerName': 'Asha',
      'schema': schema,
    };

/// The id of the match played for [fixture].
String cupMatchId(Fixture fixture) => 'match-${fixture.id}';

/// A `matches/{id}` document for [fixture] of [cup]: the home side scores
/// [first] off every ball of its over, then the away side [second] until
/// the match ends. With [balls], it stops after that many, still in play.
Json cupMatchDoc(Tournament cup, Fixture fixture, {int first = 4, int second = 1, int? balls}) {
  final setup = MatchSetup(
    id: cupMatchId(fixture),
    teamA: cup.teamById(fixture.teamAId),
    teamB: cup.teamById(fixture.teamBId),
    rules: MatchRules(oversPerInnings: 1),
    tossWinnerId: fixture.teamAId,
    tossDecision: TossDecision.bat,
  );
  final events = <MatchEvent>[];
  var state = ScoringEngine.replay(setup, events);
  var bowled = 0;
  while (!state.isCompleted && (balls == null || bowled < balls)) {
    final innings = state.current;
    final MatchEvent next;
    switch (state.phase) {
      case MatchPhase.awaitingOpeners || MatchPhase.inningsBreak:
        final side = state.phase == MatchPhase.inningsBreak
            ? setup.opponentOf(innings.battingTeamId)
            : setup.teamById(innings.battingTeamId);
        next = OpenersSelected(
            id: 'e${events.length}', at: _at, strikerId: side.players[0].id, nonStrikerId: side.players[1].id);
      case MatchPhase.awaitingBowler:
        next = BowlerChanged(id: 'e${events.length}', at: _at, bowlerId: innings.eligibleBowlerIds.last);
      default:
        final runs = state.innings.length == 1 ? first : second;
        next = BallBowled(id: 'e${events.length}', at: _at, runsOffBat: runs, boundary: runs >= 4);
        bowled++;
    }
    state = ScoringEngine.apply(setup, events, next);
    events.add(next);
  }
  return {
    'setup': setup.toJson(),
    'events': [for (final e in events) e.toJson()],
    'createdAt': '2026-12-01T10:00:00.000Z',
    'updatedAt': '2026-12-01T10:05:00.000Z',
    'ownerUid': 'u1',
    'ownerName': 'Asha',
    'schema': 1,
  };
}

/// Tournaments in memory, over the matches of [matches]. Time moves on a
/// second with every read and write, as Firestore's read and update times
/// do.
class FakeCupStore implements CupStore {
  FakeCupStore(this.matches);

  final FakeMatchStore matches;
  final cups = <String, Json>{};
  final cards = <String, Json>{};
  final views = <String, Json>{};
  final _copyTimes = <String, String>{};
  var _tick = 0;
  var writes = 0;

  /// The next [readCup] waits for this after taking its snapshot, as a slow
  /// run would.
  Completer<void>? hold;

  /// Rival writes to slip in just before the next [writeCopies].
  final rivals = <void Function()>[];

  String _time() => DateTime.utc(2026, 12, 3).add(Duration(seconds: _tick++)).toIso8601String();

  /// Saves a match the way the store under [matches] expects, at the next
  /// moment.
  void saveMatch(String id, Json data) => matches.save(id, data, _time());

  /// Stores a copy as another instance of the server would, read now.
  void rivalCopy(String id) {
    final at = _time();
    views[id] = {'sourceReadTime': at, 'rival': true};
    cards[id] = {'sourceReadTime': at, 'rival': true};
    _copyTimes[id] = 'copy-${_tick++}';
  }

  @override
  Future<CupSnapshot?> readCup(String id) async {
    final cup = cups[id];
    if (cup == null) return null;
    final ids = {
      for (final fixture in cup['fixtures']! as List<Object?>) (fixture! as Json)['matchId'],
    };
    final snapshot = CupSnapshot(
      cup: cup,
      matches: {
        for (final match in matches.matches.values)
          if (ids.contains(match.id)) match.id: match,
      },
      readTime: _time(),
    );
    final wait = hold;
    hold = null;
    if (wait != null) await wait.future;
    return snapshot;
  }

  @override
  Future<bool> cupExists(String id) async => cups.containsKey(id);

  @override
  Future<CupCopyState?> readCopy(String id) async {
    final view = views[id];
    if (view == null) return null;
    return CupCopyState(sourceReadTime: view['sourceReadTime'] as String?, updateTime: _copyTimes[id]!);
  }

  @override
  Future<({bool stored, String? state})> matchStateIn(String cupId, String matchId) async {
    final states = cards[cupId]?['matchStates'];
    return (stored: cards.containsKey(cupId), state: states is Map ? states[matchId] as String? : null);
  }

  @override
  Future<void> writeCopies(String id, {required Json card, required Json view, required CupCopyState? seen}) async {
    if (rivals.isNotEmpty) rivals.removeAt(0)();
    if (seen?.updateTime != _copyTimes[id]) throw const CopyChanged();
    cards[id] = card;
    views[id] = view;
    _copyTimes[id] = 'copy-${_tick++}';
    writes++;
  }

  @override
  Future<void> deleteCopies(String id) async {
    cards.remove(id);
    views.remove(id);
    _copyTimes.remove(id);
  }

  @override
  Future<List<String>> cupsOfMatch(String matchId) async => [
        for (final MapEntry(:key, :value) in cups.entries)
          if ((value['matchIds']! as List<Object?>).contains(matchId)) key,
      ];

  @override
  Future<({List<String> ids, String? nextPageToken})> listCups({String? pageToken, int pageSize = 50}) async {
    final all = cups.keys.toList();
    final from = pageToken == null ? 0 : int.parse(pageToken);
    final to = from + pageSize > all.length ? all.length : from + pageSize;
    return (ids: all.sublist(from, to), nextPageToken: to < all.length ? '$to' : null);
  }
}
