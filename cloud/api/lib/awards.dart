// Hat-tricks that may earn a gift from BNP (docs/ROADMAP.md "Hat-trick
// rewards", step 2). Each time a match is stored, the server lists its
// hat-tricks in `awards/{id}` for an admin to review. Only the server writes
// what happened; only the admin page (step 3) writes the review.
import 'package:cricket_engine/cricket_engine.dart';
import 'package:match_view/match_view.dart' show playerName;

/// The collection, and its format's version. Names are a storage format the
/// admin page reads: add fields, never rename them.
const awardsCollection = 'awards';
const awardVersion = 1;

/// Fields the admin page owns. The server sets [status] once, to `pending`,
/// when it creates an award, and never touches any of these again.
const reviewFields = {'status', 'gift', 'reviewedBy', 'reviewedAt', 'giftSent', 'giftSentAt', 'reason', 'note'};

/// The most balls an award's ball row holds, from its first to its third.
const maxBallRow = 12;

/// An award nobody has reviewed yet: the only kind the server may delete.
const pendingStatus = 'pending';

/// One hat-trick's id: the match, the kind, the player and the ball that
/// completed it, so the same hat-trick saved again finds the same award.
String awardIdOf(String matchId, HatTrick h) =>
    '$matchId-${h.kind.name}-${h.playerId}-i${h.inningsNumber}-o${h.balls.last.over}b${h.balls.last.ball}';

/// When matches start counting for gifts: the `AWARDS_FROM` setting, a date
/// (`2026-12-15`, midnight in India) or a full ISO time. Null when unset:
/// then no match counts. Throws on anything else, so a typo stops the server
/// starting instead of quietly counting nothing or everything.
DateTime? awardsFromSetting(String? value) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) return null;
  if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) {
    return DateTime.parse('${text}T00:00:00+05:30').toUtc();
  }
  final at = DateTime.tryParse(text);
  if (at == null || !text.contains('T')) {
    throw FormatException('AWARDS_FROM must be a date like 2026-12-15 or an ISO time, not "$value".');
  }
  return at.toUtc();
}

/// What the server knows about an award already stored.
class StoredAward {
  const StoredAward({
    required this.id,
    required this.status,
    required this.sourceUpdateTime,
    required this.updateTime,
    this.withdrawn = false,
  });

  final String id;
  final String? status;

  /// Marked withdrawn after review, so a hat-trick that comes back (a redo)
  /// and one taken back again are each told once in the history.
  final bool withdrawn;

  /// The save of the match it was last written from.
  final String? sourceUpdateTime;

  /// When the award itself was last written, so a delete never removes one
  /// an admin has just reviewed.
  final String updateTime;
}

/// Where awards are kept: Firestore in production, a fake in tests.
abstract interface class AwardStore {
  Future<List<StoredAward>> awardsOfMatch(String matchId);

  /// Creates [id] only if it does not exist yet; a rival's copy is left.
  Future<void> createAward(String id, Json award);

  /// Replaces the server's fields of [id], leaving the review alone.
  Future<void> updateAward(String id, Json fields);

  /// Deletes [id] if it is still as [seen]; otherwise leaves it.
  Future<void> deleteAward(String id, {required String seenUpdateTime});

  /// Adds an entry to [id]'s history (`awards/{id}/history`), which the
  /// admin site shows and nobody edits.
  Future<void> addHistory(String id, Json entry);

  /// Whether a player profile has been claimed by its player, who confirmed
  /// their mobile number (`players/{id}.ownerUid`).
  Future<bool> playerClaimed(String playerId);
}

/// Keeps a match's awards in step with its hat-tricks.
class Awards {
  Awards(this._store, {required this.from, DateTime Function()? now, void Function(Map<String, Object?>)? log})
      : _now = now ?? DateTime.now,
        _log = log ?? ((_) {});

  final AwardStore _store;

  /// Matches created before this do not count; null: none do.
  final DateTime? from;
  final DateTime Function() _now;
  final void Function(Map<String, Object?>) _log;

  /// Whether a match created at [createdAt] counts for gifts.
  bool counts(Object? createdAt) {
    final start = from;
    if (start == null || createdAt is! String) return false;
    final at = DateTime.tryParse(createdAt);
    return at != null && !at.isBefore(start);
  }

  /// Brings match [matchId]'s awards up to date with [state], saved at
  /// [sourceUpdateTime]. [match] is the stored match, for its owner and
  /// dates.
  ///
  /// Saves can arrive late, so an award last written from a newer save is
  /// left as it is. A hat-trick taken back (an undo) deletes its award if
  /// nobody has reviewed it, and marks it `withdrawn` if someone has.
  Future<void> sync(String matchId, Json match, MatchState state, {required String sourceUpdateTime}) async {
    if (from == null) return;
    final found = counts(match['createdAt']) && !state.setup.rules.superOver
        ? hatTricksIn(state)
        : const <HatTrick>[];
    final stored = {for (final a in await _store.awardsOfMatch(matchId)) a.id: a};
    if (found.isEmpty && stored.isEmpty) return;

    final now = _now().toUtc().toIso8601String();
    final ids = <String>{};
    for (final h in found) {
      final id = awardIdOf(matchId, h);
      ids.add(id);
      final seen = stored[id];
      if (seen != null && _newer(seen.sourceUpdateTime, sourceUpdateTime)) continue;
      final fields = {
        ..._facts(matchId, match, state, h, claimed: await _store.playerClaimed(h.playerId)),
        'sourceUpdateTime': sourceUpdateTime,
        'updatedAt': now,
        'withdrawn': false,
        'matchGone': false,
      };
      if (seen == null) {
        await _store.createAward(id, {...fields, 'status': pendingStatus, 'createdAt': now});
        await _store.addHistory(id, {'action': 'found', 'at': now});
        _log({'message': 'award found', 'awardId': id, 'kind': h.kind.name});
      } else {
        await _store.updateAward(id, fields);
        if (seen.withdrawn) await _store.addHistory(id, {'action': 'restored', 'at': now});
      }
    }
    for (final seen in stored.values) {
      if (ids.contains(seen.id) || _newer(seen.sourceUpdateTime, sourceUpdateTime)) continue;
      await _takeBack(seen, now: now, matchGone: false, sourceUpdateTime: sourceUpdateTime);
    }
  }

  /// The match was deleted: unreviewed awards go, reviewed ones are marked.
  Future<void> matchRemoved(String matchId) async {
    if (from == null) return;
    final now = _now().toUtc().toIso8601String();
    for (final seen in await _store.awardsOfMatch(matchId)) {
      await _takeBack(seen, now: now, matchGone: true, sourceUpdateTime: seen.sourceUpdateTime);
    }
  }

  Future<void> _takeBack(StoredAward seen,
      {required String now, required bool matchGone, required String? sourceUpdateTime}) async {
    if (seen.status == pendingStatus) {
      await _store.deleteAward(seen.id, seenUpdateTime: seen.updateTime);
      _log({'message': 'award withdrawn', 'awardId': seen.id, 'deleted': true});
    } else {
      if (!seen.withdrawn) {
        await _store.addHistory(seen.id, {'action': matchGone ? 'matchDeleted' : 'withdrawn', 'at': now});
      }
      await _store.updateAward(seen.id, {
        'withdrawn': true,
        'matchGone': matchGone,
        'updatedAt': now,
        'sourceUpdateTime': sourceUpdateTime,
      });
      _log({'message': 'award withdrawn', 'awardId': seen.id, 'deleted': false});
    }
  }

  static List<Json> _ballRow(InningsState innings, HatTrick h) {
    final overs = innings.overs;
    final part = h.balls.toSet();
    final row = <Json>[];
    for (var o = h.balls.first.over; o <= h.balls.last.over; o++) {
      final balls = overs[o].balls;
      final from = o == h.balls.first.over ? h.balls.first.ball : 0;
      final to = o == h.balls.last.over ? h.balls.last.ball : balls.length - 1;
      for (var b = from; b <= to; b++) {
        row.add({'label': balls[b].label, 'kind': balls[b].kind.name, 'part': part.contains((over: o, ball: b))});
      }
    }
    // Sixes spread over two overs can be far apart: keep the three and
    // what is nearest them.
    if (row.length <= maxBallRow) return row;
    return [
      for (final (i, ball) in row.indexed)
        if (ball['part'] == true || i < 2 || i >= row.length - 2) ball,
    ].take(maxBallRow).toList();
  }

  static bool _newer(String? stored, String ours) {
    if (stored == null) return false;
    final a = DateTime.tryParse(stored);
    final b = DateTime.tryParse(ours);
    return a != null && b != null && a.isAfter(b);
  }

  /// What happened, and what helps an admin judge whether to trust it.
  static Json _facts(String matchId, Json match, MatchState state, HatTrick h, {required bool claimed}) {
    final setup = state.setup;
    final innings = state.innings[h.inningsNumber - 1];
    final side = h.kind == HatTrickKind.sixes ? innings.battingTeamId : innings.bowlingTeamId;
    final team = setup.teamById(side);
    final opponent = team.id == setup.teamA.id ? setup.teamB : setup.teamA;
    final overs = innings.overs;
    final bowlers = <String>{for (final at in h.balls) ?overs[at.over].balls[at.ball].bowlerId};
    return {
      'v': awardVersion,
      'kind': h.kind.name,
      'matchId': matchId,
      'playerId': h.playerId,
      'playerName': playerName(setup, h.playerId),
      'teamName': team.name,
      'opponentName': opponent.name,
      'innings': h.inningsNumber,
      'over': h.overNumber,
      // For sixes, who bowled them (two names when the sixes spanned bowlers).
      'offBowlers': h.kind == HatTrickKind.sixes ? [for (final id in bowlers) playerName(setup, id)] : <String>[],
      // The balls from the first of the three to the third, as the over strip
      // labels them; `part` marks the three.
      'balls': _ballRow(innings, h),
      'ownerUid': match['ownerUid'],
      'ownerName': match['ownerName'] as String? ?? 'A scorer',
      'matchCreatedAt': match['createdAt'],
      'checks': {
        'finished': state.isCompleted,
        'oversPerInnings': setup.rules.oversPerInnings,
        'playersPerSide': [setup.teamA.players.length, setup.teamB.players.length],
        'umpires': [for (final u in setup.umpires) u.name],
        'listedUmpires': setup.umpires.where((u) => u.uid != null).length,
        'venue': setup.venue,
        'playerClaimed': claimed,
      },
    };
  }
}
