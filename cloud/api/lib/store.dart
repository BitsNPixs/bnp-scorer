import 'package:cricket_engine/cricket_engine.dart' show Json;
import 'package:googleapis/firestore/v1.dart';

import 'awards.dart';
import 'cups.dart';
import 'firestore_values.dart';

/// A published match as the scorer's app saved it.
class SourceMatch {
  const SourceMatch({required this.id, required this.data, required this.updateTime});

  final String id;
  final Json data;

  /// When Firestore last saved it, as Firestore wrote it.
  final String updateTime;
}

/// What is known about a match's stored copy before replacing it.
class CopyState {
  const CopyState({required this.sourceUpdateTime, required this.updateTime});

  /// The save of the match the copy was made from. Null on a damaged copy.
  final String? sourceUpdateTime;

  /// When the copy itself was last written, to notice a rival write.
  final String updateTime;
}

/// Another writer replaced the copy between reading and writing it.
class CopyChanged implements Exception {
  const CopyChanged();
}

/// Where matches are read and their copies kept. Firestore in production,
/// a fake in tests.
abstract interface class MatchStore {
  /// Null when the match is not (or no longer) published.
  Future<SourceMatch?> readMatch(String id);

  /// Null when the match has no copy yet.
  Future<CopyState?> readCopy(String id);

  /// Writes the copies together: the card, the view and the players'
  /// [lines], which are removed when null (a match no longer finished after
  /// an undo). Throws [CopyChanged] when the copy is no longer as [seen]
  /// (null: there was none).
  Future<void> writeCopies(
    String id, {
    required Json card,
    required Json view,
    required Json? lines,
    required CopyState? seen,
  });

  Future<void> deleteCopies(String id);

  /// Every published match, a page at a time, for a rebuild.
  Future<({List<SourceMatch> matches, String? nextPageToken})> listMatches({String? pageToken, int pageSize = 50});
}

/// The collections the copies live in. Names are a storage format the
/// website, the API and later the app read: never rename them.
const cardsCollection = 'matchCards';
const viewsCollection = 'matchViews';

/// Each player's line in a finished match, for careers (`matchLines` in
/// `packages/match_view`). Read by the app.
const linesCollection = 'matchLines';

class FirestoreMatchStore implements MatchStore {
  FirestoreMatchStore(FirestoreApi api, String project)
      : _docs = api.projects.databases.documents,
        _database = 'projects/$project/databases/(default)';

  final ProjectsDatabasesDocumentsResource _docs;
  final String _database;

  String get _root => '$_database/documents';

  /// The gRPC status names Firestore answers with when a write's
  /// precondition no longer holds.
  static const _conflicts = {'FAILED_PRECONDITION', 'ALREADY_EXISTS', 'ABORTED', 'NOT_FOUND'};

  @override
  Future<SourceMatch?> readMatch(String id) async {
    try {
      return _source(await _docs.get('$_root/matches/$id'));
    } on DetailedApiRequestError catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  @override
  Future<CopyState?> readCopy(String id) async {
    try {
      final doc = await _docs.get('$_root/$viewsCollection/$id', mask_fieldPaths: ['sourceUpdateTime']);
      return CopyState(
        sourceUpdateTime: plainFields(doc.fields)['sourceUpdateTime'] as String?,
        updateTime: doc.updateTime!,
      );
    } on DetailedApiRequestError catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  @override
  Future<void> writeCopies(
    String id, {
    required Json card,
    required Json view,
    required Json? lines,
    required CopyState? seen,
  }) async {
    final request = CommitRequest(writes: [
      Write(update: Document(name: '$_root/$cardsCollection/$id', fields: typedFields(card))),
      lines == null
          ? Write(delete: '$_root/$linesCollection/$id')
          : Write(update: Document(name: '$_root/$linesCollection/$id', fields: typedFields(lines))),
      Write(
        update: Document(name: '$_root/$viewsCollection/$id', fields: typedFields(view)),
        currentDocument: seen == null ? Precondition(exists: false) : Precondition(updateTime: seen.updateTime),
      ),
    ]);
    try {
      await _docs.commit(request, _database);
    } on DetailedApiRequestError catch (e) {
      final error = e.jsonResponse?['error'];
      if (error is Map && _conflicts.contains(error['status'])) throw const CopyChanged();
      rethrow;
    }
  }

  @override
  Future<void> deleteCopies(String id) => _docs.commit(
        CommitRequest(writes: [
          Write(delete: '$_root/$cardsCollection/$id'),
          Write(delete: '$_root/$viewsCollection/$id'),
          Write(delete: '$_root/$linesCollection/$id'),
        ]),
        _database,
      );

  @override
  Future<({List<SourceMatch> matches, String? nextPageToken})> listMatches({String? pageToken, int pageSize = 50}) async {
    final page = await _docs.list(_root, 'matches', pageSize: pageSize, pageToken: pageToken);
    return (
      matches: [for (final doc in page.documents ?? const <Document>[]) _source(doc)],
      nextPageToken: page.nextPageToken,
    );
  }

  SourceMatch _source(Document doc) => SourceMatch(
        id: doc.name!.split('/').last,
        data: plainFields(doc.fields),
        updateTime: doc.updateTime!,
      );
}

/// Awards in Firestore (`awards/{id}`), written with the server's account;
/// the rules let no app read or write them.
class FirestoreCupStore implements CupStore {
  FirestoreCupStore(FirestoreApi api, String project)
      : _docs = api.projects.databases.documents,
        _database = 'projects/$project/databases/(default)';

  final ProjectsDatabasesDocumentsResource _docs;
  final String _database;

  String get _root => '$_database/documents';

  /// How many matches one `batchGet` asks for. A cup of 64 has 63 and its
  /// Super Overs; a longer list is read in parts, all at the same moment.
  static const _batch = 100;

  /// The tournament first, then its matches at the very moment the
  /// tournament was read (`readTime`), so a view is never made from a
  /// tournament and matches that never existed together.
  @override
  Future<CupSnapshot?> readCup(String id) async {
    final first = await _docs.batchGet(BatchGetDocumentsRequest(documents: ['$_root/tournaments/$id']), _database);
    final cup = first.map((row) => row.found).nonNulls.firstOrNull;
    if (cup == null) return null;
    final readTime = first.map((row) => row.readTime).nonNulls.first;
    final data = plainFields(cup.fields);
    final ids = [
      for (final fixture in data['fixtures'] as List<Object?>? ?? const [])
        if (fixture is Map && fixture['matchId'] is String) fixture['matchId'] as String,
    ];
    final matches = <String, SourceMatch>{};
    for (var from = 0; from < ids.length; from += _batch) {
      final part = ids.sublist(from, from + _batch > ids.length ? ids.length : from + _batch);
      final rows = await _docs.batchGet(
        BatchGetDocumentsRequest(documents: [for (final m in part) '$_root/matches/$m'], readTime: readTime),
        _database,
      );
      for (final doc in rows.map((row) => row.found).nonNulls) {
        final matchId = doc.name!.split('/').last;
        matches[matchId] = SourceMatch(id: matchId, data: plainFields(doc.fields), updateTime: doc.updateTime!);
      }
    }
    return CupSnapshot(cup: data, matches: matches, readTime: readTime);
  }

  @override
  Future<bool> cupExists(String id) async =>
      await _get('tournaments/$id', const ['id']) != null;

  @override
  Future<CupCopyState?> readCopy(String id) async {
    final doc = await _get('$cupViewsCollection/$id', const ['sourceReadTime']);
    if (doc == null) return null;
    return CupCopyState(
      sourceReadTime: plainFields(doc.fields)['sourceReadTime'] as String?,
      updateTime: doc.updateTime!,
    );
  }

  @override
  Future<({bool stored, String? state})> matchStateIn(String cupId, String matchId) async {
    final doc = await _get('$cupCardsCollection/$cupId', const ['matchStates']);
    if (doc == null) return (stored: false, state: null);
    final states = plainFields(doc.fields)['matchStates'];
    return (stored: true, state: states is Map ? states[matchId] as String? : null);
  }

  Future<Document?> _get(String path, List<String> fields) async {
    try {
      return await _docs.get('$_root/$path', mask_fieldPaths: fields);
    } on DetailedApiRequestError catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  @override
  Future<void> writeCopies(String id, {required Json card, required Json view, required CupCopyState? seen}) async {
    final request = CommitRequest(writes: [
      Write(update: Document(name: '$_root/$cupCardsCollection/$id', fields: typedFields(card))),
      Write(
        update: Document(name: '$_root/$cupViewsCollection/$id', fields: typedFields(view)),
        currentDocument: seen == null ? Precondition(exists: false) : Precondition(updateTime: seen.updateTime),
      ),
    ]);
    try {
      await _docs.commit(request, _database);
    } on DetailedApiRequestError catch (e) {
      final error = e.jsonResponse?['error'];
      if (error is Map && FirestoreMatchStore._conflicts.contains(error['status'])) throw const CopyChanged();
      rethrow;
    }
  }

  @override
  Future<void> deleteCopies(String id) => _docs.commit(
        CommitRequest(writes: [
          Write(delete: '$_root/$cupCardsCollection/$id'),
          Write(delete: '$_root/$cupViewsCollection/$id'),
        ]),
        _database,
      );

  @override
  Future<List<String>> cupsOfMatch(String matchId) async {
    final query = StructuredQuery(
      from: [CollectionSelector(collectionId: 'tournaments')],
      where: Filter(
        fieldFilter: FieldFilter(
          field: FieldReference(fieldPath: 'matchIds'),
          op: 'ARRAY_CONTAINS',
          value: Value(stringValue: matchId),
        ),
      ),
      // Only which tournaments, not what is in them.
      select: Projection(fields: [FieldReference(fieldPath: '__name__')]),
    );
    final rows = await _docs.runQuery(RunQueryRequest(structuredQuery: query), _root);
    return [
      for (final row in rows)
        if (row.document case final doc?) doc.name!.split('/').last,
    ];
  }

  @override
  Future<({List<String> ids, String? nextPageToken})> listCups({String? pageToken, int pageSize = 50}) async {
    final page = await _docs.list(_root, 'tournaments',
        pageSize: pageSize, pageToken: pageToken, mask_fieldPaths: const ['id']);
    return (
      ids: [for (final doc in page.documents ?? const <Document>[]) doc.name!.split('/').last],
      nextPageToken: page.nextPageToken,
    );
  }
}

class FirestoreAwardStore implements AwardStore {
  FirestoreAwardStore(FirestoreApi api, String project)
      : _docs = api.projects.databases.documents,
        _database = 'projects/$project/databases/(default)';

  final ProjectsDatabasesDocumentsResource _docs;
  final String _database;

  String get _root => '$_database/documents';
  String _name(String id) => '$_root/$awardsCollection/$id';

  @override
  Future<List<StoredAward>> awardsOfMatch(String matchId) async {
    final rows = await _docs.runQuery(
      RunQueryRequest(
        structuredQuery: StructuredQuery(
          from: [CollectionSelector(collectionId: awardsCollection)],
          where: Filter(
            fieldFilter: FieldFilter(
              field: FieldReference(fieldPath: 'matchId'),
              op: 'EQUAL',
              value: Value(stringValue: matchId),
            ),
          ),
        ),
      ),
      _root,
    );
    return [
      for (final row in rows)
        if (row.document case final doc?)
          () {
            final fields = plainFields(doc.fields);
            return StoredAward(
              id: doc.name!.split('/').last,
              status: fields['status'] as String?,
              sourceUpdateTime: fields['sourceUpdateTime'] as String?,
              updateTime: doc.updateTime!,
              withdrawn: fields['withdrawn'] == true,
            );
          }(),
    ];
  }

  @override
  Future<void> createAward(String id, Json award) => _commitOrLeave(Write(
        update: Document(name: _name(id), fields: typedFields(award)),
        currentDocument: Precondition(exists: false),
      ));

  @override
  Future<void> updateAward(String id, Json fields) => _commitOrLeave(Write(
        update: Document(name: _name(id), fields: typedFields(fields)),
        // Only these fields: the review stays as the admin left it.
        updateMask: DocumentMask(fieldPaths: fields.keys.toList()),
        currentDocument: Precondition(exists: true),
      ));

  @override
  Future<void> deleteAward(String id, {required String seenUpdateTime}) => _commitOrLeave(Write(
        delete: _name(id),
        currentDocument: Precondition(updateTime: seenUpdateTime),
      ));

  @override
  Future<void> addHistory(String id, Json entry) async {
    await _docs.createDocument(Document(fields: typedFields(entry)), '$_root/$awardsCollection/$id', 'history');
  }

  @override
  Future<bool> playerClaimed(String playerId) async {
    try {
      final doc = await _docs.get('$_root/players/$playerId', mask_fieldPaths: ['ownerUid']);
      return plainFields(doc.fields)['ownerUid'] != null;
    } on DetailedApiRequestError catch (e) {
      if (e.status == 404) return false;
      rethrow;
    }
  }

  /// A write whose precondition no longer holds lost to another writer (a
  /// rival instance, or the admin): theirs stands, and the next save of the
  /// match brings this one up to date.
  Future<void> _commitOrLeave(Write write) async {
    try {
      await _docs.commit(CommitRequest(writes: [write]), _database);
    } on DetailedApiRequestError catch (e) {
      final error = e.jsonResponse?['error'];
      if (error is Map && FirestoreMatchStore._conflicts.contains(error['status'])) return;
      rethrow;
    }
  }
}
