import 'package:cricket_engine/cricket_engine.dart';
import 'package:match_view/match_view.dart';

import 'projection.dart' show matchSchema;
import 'projector.dart' show Outcome;
import 'store.dart' show CopyChanged, SourceMatch;

/// The newest `tournaments/{id}` format this server reads (the app's
/// `FirestoreCloudCups.schema`). A cup saved by a newer app is left alone
/// until the server is updated.
const cupSchema = 1;

/// The collections a tournament's copies live in. Names are a storage
/// format the API and the app read: never rename them.
const cupCardsCollection = 'tournamentCards';
const cupViewsCollection = 'tournamentViews';

/// What a match in play is recorded as in a card's `matchStates`. A
/// finished match is recorded as the save it was read at.
const liveMatchState = 'live';

/// A published tournament and its matches as they all were at one moment.
class CupSnapshot {
  const CupSnapshot({required this.cup, required this.matches, required this.readTime});

  /// The `tournaments/{id}` document.
  final Json cup;

  /// Its published matches by id. One not published, or deleted, is absent.
  final Map<String, SourceMatch> matches;

  /// The moment everything was read at, as Firestore wrote it.
  final String readTime;
}

/// What is known about a tournament's stored copy before replacing it.
class CupCopyState {
  const CupCopyState({required this.sourceReadTime, required this.updateTime});

  /// The moment the copy's sources were read at. Null on a damaged copy.
  final String? sourceReadTime;

  /// When the copy itself was last written, to notice a rival write.
  final String updateTime;
}

/// Where tournaments are read and their copies kept. Firestore in
/// production, a fake in tests.
abstract interface class CupStore {
  /// Null when the tournament is not (or no longer) published.
  Future<CupSnapshot?> readCup(String id);

  Future<bool> cupExists(String id);

  /// Null when the tournament has no copy yet.
  Future<CupCopyState?> readCopy(String id);

  /// Whether [cupId] has a stored copy, and what it was made from for
  /// [matchId]: [liveMatchState], a finished match's save time, or null
  /// (the match not in it).
  Future<({bool stored, String? state})> matchStateIn(String cupId, String matchId);

  /// Writes the card and the view together. Throws [CopyChanged] when the
  /// copy is no longer as [seen] (null: there was none).
  Future<void> writeCopies(String id, {required Json card, required Json view, required CupCopyState? seen});

  Future<void> deleteCopies(String id);

  /// The published tournaments that have [matchId] among their fixtures.
  Future<List<String>> cupsOfMatch(String matchId);

  /// Every published tournament's id, a page at a time, for a rebuild.
  Future<({List<String> ids, String? nextPageToken})> listCups({String? pageToken, int pageSize = 50});
}

/// The ready-to-read copies of one tournament.
class CupCopies {
  const CupCopies({required this.card, required this.view, required this.unreadable});

  final Json card;
  final Json view;

  /// Matches that could not be replayed, counted as not played.
  final List<String> unreadable;
}

/// Builds a tournament's copies from [snapshot] with the engine. Throws when
/// the tournament cannot be read: a newer [cupSchema], or data the engine
/// refuses. A match that cannot be read counts as not played yet.
CupCopies cupCopiesOf(CupSnapshot snapshot, {required DateTime now}) {
  final cup = snapshot.cup;
  final schema = cup['schema'];
  if (schema is int && schema > cupSchema) {
    throw FormatException('Tournament saved in schema $schema; this server reads up to $cupSchema.');
  }
  // Payments are never published; were one ever sent, it stops here.
  final tournament = Tournament.fromJson({...cup}..remove('paid'));
  final states = <String, MatchState>{};
  final matchStates = <String, String>{};
  final unreadable = <String>[];
  for (final fixture in tournament.fixtures) {
    final match = snapshot.matches[fixture.matchId];
    if (match == null) continue;
    try {
      final saved = match.data['schema'];
      if (saved is int && saved > matchSchema) throw FormatException('schema $saved');
      final state = ScoringEngine.replay(
        MatchSetup.fromJson(match.data['setup']! as Json),
        [for (final e in match.data['events']! as List<Object?>) MatchEvent.fromJson(e! as Json)],
      );
      states[match.id] = state;
      matchStates[match.id] = state.isCompleted ? match.updateTime : liveMatchState;
    } on Object {
      unreadable.add(match.id);
    }
  }
  final progress = progressOf(tournament, states);
  final about = {
    'ownerUid': cup['ownerUid'],
    'ownerName': cup['ownerName'] as String? ?? 'An organiser',
    'sourceReadTime': snapshot.readTime,
    'projectedAt': now.toUtc().toIso8601String(),
  };
  return CupCopies(
    // The card also records what each match was when this was made, so a
    // later save of a match can tell whether anything here would change.
    card: {...tournamentCard(progress), ...about, 'matchStates': matchStates},
    view: {...tournamentView(progress), ...about},
    unreadable: unreadable,
  );
}

/// Keeps each tournament's stored copies in step with the tournament and
/// its matches.
class CupProjector {
  CupProjector(this._store, {DateTime Function()? now, void Function(Map<String, Object?>)? log})
      : _now = now ?? DateTime.now,
        _log = log ?? ((_) {});

  final CupStore _store;
  final DateTime Function() _now;
  final void Function(Map<String, Object?>) _log;

  /// As for a match's copies: after this many rival writes in a row the
  /// event is left to be sent again.
  static const _attempts = 4;

  /// Brings the copies of tournament [id] up to date with what is saved now.
  ///
  /// Called for every write of the tournament and for its matches' starts,
  /// ends and changed results, possibly twice, late or at the same time. So
  /// it reads the tournament and all its matches as they were at one
  /// moment, and replaces a copy only with one read at a later moment.
  Future<Outcome> project(String id) async {
    for (var attempt = 1;; attempt++) {
      final snapshot = await _store.readCup(id);
      if (snapshot == null) {
        await _store.deleteCopies(id);
        _log({'message': 'cup removed', 'cupId': id});
        return Outcome.removed;
      }
      final CupCopies copies;
      final watch = Stopwatch()..start();
      try {
        copies = cupCopiesOf(snapshot, now: _now());
      } on Object catch (e) {
        _log({'severity': 'ERROR', 'message': 'cup unreadable', 'cupId': id, 'error': '$e'});
        return Outcome.unreadable;
      }
      for (final matchId in copies.unreadable) {
        _log({'severity': 'WARNING', 'message': 'cup match unreadable', 'cupId': id, 'matchId': matchId});
      }
      final seen = await _store.readCopy(id);
      final from = seen?.sourceReadTime;
      if (from != null && !DateTime.parse(from).isBefore(DateTime.parse(snapshot.readTime))) {
        _log({'message': 'cup already newer', 'cupId': id});
        return Outcome.alreadyNewer;
      }
      try {
        await _store.writeCopies(id, card: copies.card, view: copies.view, seen: seen);
      } on CopyChanged {
        if (attempt == _attempts) rethrow;
        continue;
      }
      // Deleted while this was being worked out: the delete's own run found
      // no copy to remove, so this one must not leave one behind.
      if (!await _store.cupExists(id)) {
        await _store.deleteCopies(id);
        _log({'message': 'cup removed', 'cupId': id});
        return Outcome.removed;
      }
      _log({
        'message': 'cup stored',
        'cupId': id,
        'matches': snapshot.matches.length,
        'totalMs': watch.elapsedMilliseconds,
      });
      return Outcome.stored;
    }
  }

  /// Match [matchId] was saved or deleted: brings every tournament it is
  /// played in up to date, unless nothing there would change. [state] is
  /// what the match is now: [liveMatchState], the save time of a finished
  /// match, or null once deleted. A tournament's copy changes only when a
  /// match starts, ends or changes its result, so the balls of a match in
  /// play cost one small read each, not a rebuild.
  Future<void> matchChanged(String matchId, {required String? state}) async {
    for (final cupId in await _store.cupsOfMatch(matchId)) {
      final was = await _store.matchStateIn(cupId, matchId);
      if (was.stored && was.state == state) continue;
      await project(cupId);
    }
  }
}
