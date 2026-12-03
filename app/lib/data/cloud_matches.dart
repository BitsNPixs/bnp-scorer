import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:match_view/match_view.dart' show MatchStage, matchViewVersion, parseMatchLines;

import 'accounts.dart';
import 'match_record.dart';

/// A match someone published, and who scores it.
class PublishedMatch {
  const PublishedMatch({required this.record, required this.ownerUid, required this.ownerName});

  final MatchRecord record;
  final String ownerUid;
  final String ownerName;
}

/// One innings on a [PublishedCard]: who batted and the score, as text.
typedef CardInnings = ({int number, String battingTeamId, String score, String overs, int runs});

/// A side on a [PublishedCard].
typedef CardTeam = ({String id, String name, String? logoUrl});

/// A published match in a few lines, as the server keeps it for lists
/// (`matchCards/{id}`: `matchCard` in `packages/match_view`, re-scored by
/// the server with the same engine). A list shows these instead of
/// downloading every ball of every match; opening one loads the match.
class PublishedCard {
  const PublishedCard({
    required this.id,
    required this.teams,
    required this.oversPerInnings,
    required this.ballsPerOver,
    required this.stage,
    required this.status,
    required this.innings,
    required this.createdAt,
    required this.lastSaved,
    required this.ownerUid,
    required this.ownerName,
    this.venue,
    this.winnerTeamId,
  });

  final String id;

  /// The two sides, home first.
  final List<CardTeam> teams;
  final String? venue;
  final int oversPerInnings;
  final int ballsPerOver;
  final MatchStage stage;

  /// Where the match stands, in words: "Lions need 12 from 9", "Lions won".
  final String status;

  /// Every innings begun, in order, Super Overs last.
  final List<CardInnings> innings;
  final String? winnerTeamId;
  final DateTime createdAt;

  /// When the cloud last took a save of it (the server's clock, as the
  /// website judges live or stopped), or the phone's own time for a card
  /// stored without one.
  final DateTime lastSaved;
  final String ownerUid;
  final String ownerName;

  bool get finished => stage == MatchStage.finished;

  /// The legal balls bowled in [inn], from its overs ("10.3").
  int ballsIn(CardInnings inn) {
    final parts = inn.overs.split('.');
    return (int.tryParse(parts.first) ?? 0) * ballsPerOver + (parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0);
  }
}

/// Whose published matches to find, and the field of the server's copies
/// that finds them.
enum MatchesOf {
  /// A team's, by its id.
  team('teamIds', many: true),

  /// A registered ground's, by its id.
  ground('groundId'),

  /// A scorer's, by account id.
  scorer('ownerUid'),

  /// A listed umpire's, by account id.
  umpire('umpireIds', many: true);

  const MatchesOf(this.field, {this.many = false});

  final String field;

  /// The field holds a list of ids, not one.
  final bool many;
}

/// Reads a `matchCards` document. Throws on one this app cannot read: a
/// newer format, or missing what a card needs.
PublishedCard parsePublishedCard(Map<String, Object?> data) {
  final version = data['v'];
  if (version is int && version > matchViewVersion) {
    throw const FormatException('This was stored by a newer version of BNP Scorer.');
  }
  final result = data['result'] as Map<String, Object?>?;
  return PublishedCard(
    id: data['id']! as String,
    teams: [
      for (final team in (data['teams']! as List<Object?>).cast<Map<String, Object?>>())
        (id: team['id']! as String, name: team['name']! as String, logoUrl: team['logoUrl'] as String?),
    ],
    venue: data['venue'] as String?,
    oversPerInnings: data['oversPerInnings']! as int,
    ballsPerOver: data['ballsPerOver'] as int? ?? 6,
    stage: MatchStage.values.byName(data['stage']! as String),
    status: data['status']! as String,
    innings: [
      for (final line in (data['innings']! as List<Object?>).cast<Map<String, Object?>>())
        (
          number: line['number']! as int,
          battingTeamId: line['battingTeamId']! as String,
          score: line['score']! as String,
          overs: line['overs']! as String,
          runs: line['runs']! as int,
        ),
    ],
    winnerTeamId: result?['winnerTeamId'] as String?,
    createdAt: DateTime.parse(data['createdAt']! as String),
    lastSaved: DateTime.tryParse(data['sourceUpdateTime'] as String? ?? '') ??
        DateTime.parse(data['updatedAt']! as String),
    ownerUid: data['ownerUid'] as String? ?? '',
    ownerName: data['ownerName'] as String? ?? 'A scorer',
  );
}

/// A finished published match as careers need it: each player's line, as
/// the server keeps it (`matchLines/{id}`: `matchLines` in
/// `packages/match_view`, re-scored by the server with the same engine),
/// and when it was played. A profile adds these up instead of downloading
/// every ball of every match.
typedef PublishedLines = ({MatchLines lines, DateTime createdAt});

/// One page of a player's [PublishedLines], newest first. [next] goes back
/// to [CloudMatches.linesOf] for the page before; null when this is the last.
typedef LinesPage = ({List<PublishedLines> matches, String? next});

/// Reads a `matchLines` document. Throws on one this app cannot read.
PublishedLines parsePublishedLines(Map<String, Object?> data) =>
    (lines: parseMatchLines(data), createdAt: DateTime.parse(data['createdAt']! as String));

/// The latest moment worth telling a match's followers (a wicket, a
/// milestone, the result), published with the ball that made it. The Cloud
/// Function sends it once, when [seq] first appears. Field names are a
/// storage format the Function reads: never rename them.
class MatchHighlight {
  const MatchHighlight({required this.seq, required this.kind, required this.title, required this.body});

  /// The number of events when it happened, so a resent write is not news.
  final int seq;

  /// [MomentKind.name].
  final String kind;
  final String title;
  final String body;

  Map<String, Object?> toJson() => {'seq': seq, 'kind': kind, 'title': title, 'body': body};
}

/// Published matches, readable by everyone. Each match is one document, the
/// same shape as [MatchRecord.toJson], plus its owner. Writes are allowed only
/// to the owner by the security rules in `firestore.rules`.
abstract interface class CloudMatches {
  /// Creates or replaces the match, with the [highlight] this save made, if
  /// any. Completes once the cloud has it; while offline, Firestore keeps the
  /// write and sends it later.
  Future<void> publish(MatchRecord record, Scorer owner, {MatchHighlight? highlight});

  Future<void> unpublish(String matchId);

  /// The latest published matches as the server's cards, most recently
  /// saved first, updated live. A card this app cannot read (a newer
  /// format, damaged data) is left out; a match the server could not
  /// re-score has no card.
  Stream<List<PublishedCard>> recentCards({int limit = 30});

  /// One match as it is scored. Null once it is no longer published; an error
  /// when it cannot be read.
  Stream<PublishedMatch?> watch(String matchId);

  /// One match's card as the server keeps it, live: where it stands, without
  /// its balls. Null while the server has none this app can read.
  Stream<PublishedCard?> watchCard(String matchId);

  /// The ids of the matches [playerId] is picked in that are not over, as
  /// the server's copies have them (`matchCards`), latest first, updated
  /// live. Looks at the player's [limit] most recent matches only.
  Stream<List<String>> unfinishedOf(String playerId, {int limit = 5});

  /// The finished published matches [playerId] was picked in, newest first,
  /// [limit] at a time: the first page, or the one after [after] (a page's
  /// `next`). A match the server could not re-score, or stored in a format
  /// this app cannot read, is left out.
  Future<LinesPage> linesOf(String playerId, {int limit = 100, String? after});

  /// The server's cards of the published matches [playerId] is picked in,
  /// finished or not, most recently saved first, up to [limit].
  Future<List<PublishedCard>> cardsOf(String playerId, {int limit = 100});

  /// The server's cards of the matches [ids], in no order. One that is gone
  /// or cannot be read is left out.
  Future<List<PublishedCard>> cardsById(Iterable<String> ids);

  /// The server's cards of the published matches of [id] (a team, ground,
  /// scorer or umpire, as [of] says), most recently saved first, up to
  /// [limit]. A card this app cannot read is left out.
  Future<List<PublishedCard>> cardsWhere(MatchesOf of, String id, {int limit = 100});

  /// How many published matches [of] [id] has, counted by the cloud
  /// without reading them.
  Future<int> countWhere(MatchesOf of, String id);

  /// The finished published matches team [teamId] played, as the server's
  /// lines, newest first, up to [limit].
  Future<List<PublishedLines>> teamLinesOf(String teamId, {int limit = 100});
}

/// Everyone picked in the match, both sides: the `playerIds` field of a
/// published match, which finds a player's matches for their profile.
List<String> matchPlayerIds(MatchSetup setup) => [
      for (final team in [setup.teamA, setup.teamB])
        for (final player in team.players) player.id,
    ];

class FirestoreCloudMatches implements CloudMatches {
  FirestoreCloudMatches(this._db);

  final FirebaseFirestore _db;

  /// Bump only for a change older app versions cannot read.
  static const schema = 1;

  CollectionReference<Map<String, Object?>> get _matches => _db.collection('matches');

  @override
  Future<void> publish(MatchRecord record, Scorer owner, {MatchHighlight? highlight}) =>
      _matches.doc(record.id).set({
        ...record.toJson(),
        'playerIds': matchPlayerIds(record.setup),
        'teamIds': [record.setup.teamA.id, record.setup.teamB.id],
        'groundId': ?record.setup.groundId,
        if (record.setup.umpireIds.isNotEmpty) 'umpireIds': record.setup.umpireIds,
        'highlight': ?highlight?.toJson(),
        'ownerUid': owner.uid,
        'ownerName': owner.name,
        'schema': schema,
        'savedAt': FieldValue.serverTimestamp(),
      });

  @override
  Future<void> unpublish(String matchId) => _matches.doc(matchId).delete();

  @override
  Stream<List<PublishedCard>> recentCards({int limit = 30}) => _db
      .collection('matchCards')
      .orderBy('sourceUpdateTime', descending: true)
      .limit(limit)
      .snapshots()
      .map((query) => [
            for (final doc in query.docs) ?_tryParseCard(doc.id, doc.data()),
          ]);

  static PublishedCard? _tryParseCard(String id, Map<String, Object?> data) {
    try {
      return parsePublishedCard(data);
    } on Object catch (e) {
      debugPrint('Skipping match card $id that cannot be read: $e');
      return null;
    }
  }

  @override
  Stream<PublishedMatch?> watch(String matchId) => _matches.doc(matchId).snapshots().map((doc) {
        final data = doc.data();
        return data == null ? null : parsePublishedMatch(data);
      });

  @override
  Stream<PublishedCard?> watchCard(String matchId) =>
      _db.collection('matchCards').doc(matchId).snapshots().map((doc) {
        final data = doc.data();
        return data == null ? null : _tryParseCard(matchId, data);
      });

  @override
  Stream<List<String>> unfinishedOf(String playerId, {int limit = 5}) => _db
      .collection('matchCards')
      .where('playerIds', arrayContains: playerId)
      // Needs the index on playerIds and sourceUpdateTime (firestore.indexes.json).
      .orderBy('sourceUpdateTime', descending: true)
      .limit(limit)
      .snapshots()
      .map((query) => [
            for (final doc in query.docs)
              if (doc.data()['stage'] != MatchStage.finished.name) doc.id,
          ]);

  @override
  Future<LinesPage> linesOf(String playerId, {int limit = 100, String? after}) async {
    // Needs the index on playerIds and createdAt (firestore.indexes.json).
    var query = _db
        .collection('matchLines')
        .where('playerIds', arrayContains: playerId)
        .orderBy('createdAt', descending: true);
    if (after != null) query = query.startAfter([after]);
    // One more than asked for, only to learn whether there is another page.
    final found = (await query.limit(limit + 1).get()).docs;
    final page = found.take(limit).toList();
    return (
      matches: [for (final doc in page) ?_tryParseLines(doc.id, doc.data())],
      next: found.length > limit ? page.last.data()['createdAt'] as String? : null,
    );
  }

  static PublishedLines? _tryParseLines(String id, Map<String, Object?> data) {
    try {
      return parsePublishedLines(data);
    } on Object catch (e) {
      debugPrint('Skipping match lines $id that cannot be read: $e');
      return null;
    }
  }

  @override
  Future<List<PublishedCard>> cardsOf(String playerId, {int limit = 100}) async {
    final query = await _db
        .collection('matchCards')
        .where('playerIds', arrayContains: playerId)
        // Needs the index on playerIds and sourceUpdateTime (firestore.indexes.json).
        .orderBy('sourceUpdateTime', descending: true)
        .limit(limit)
        .get();
    return [for (final doc in query.docs) ?_tryParseCard(doc.id, doc.data())];
  }

  @override
  Future<List<PublishedCard>> cardsById(Iterable<String> ids) async {
    final docs = await Future.wait([for (final id in ids.toSet()) _db.collection('matchCards').doc(id).get()]);
    return [
      for (final doc in docs)
        if (doc.data() case final data?) ?_tryParseCard(doc.id, data),
    ];
  }

  Query<Map<String, Object?>> _where(String collection, MatchesOf of, String id) {
    final all = _db.collection(collection);
    return of.many ? all.where(of.field, arrayContains: id) : all.where(of.field, isEqualTo: id);
  }

  @override
  Future<List<PublishedCard>> cardsWhere(MatchesOf of, String id, {int limit = 100}) async {
    final query = await _where('matchCards', of, id)
        // Needs an index on the field and sourceUpdateTime (firestore.indexes.json).
        .orderBy('sourceUpdateTime', descending: true)
        .limit(limit)
        .get();
    return [for (final doc in query.docs) ?_tryParseCard(doc.id, doc.data())];
  }

  @override
  Future<int> countWhere(MatchesOf of, String id) async {
    final counted = await _where('matchCards', of, id).count().get();
    return counted.count ?? 0;
  }

  @override
  Future<List<PublishedLines>> teamLinesOf(String teamId, {int limit = 100}) async {
    final query = await _where('matchLines', MatchesOf.team, teamId)
        // Needs the index on teamIds and createdAt (firestore.indexes.json).
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .get();
    return [for (final doc in query.docs) ?_tryParseLines(doc.id, doc.data())];
  }
}

/// Reads a published match document. Throws on one this app cannot read,
/// including a newer [FirestoreCloudMatches.schema].
PublishedMatch parsePublishedMatch(Map<String, Object?> data) {
  final schema = data['schema'];
  if (schema is int && schema > FirestoreCloudMatches.schema) {
    throw const FormatException('This match was saved by a newer version of BNP Scorer.');
  }
  return PublishedMatch(
    record: MatchRecord.fromJson(data),
    ownerUid: data['ownerUid']! as String,
    ownerName: data['ownerName'] as String? ?? 'A scorer',
  );
}
