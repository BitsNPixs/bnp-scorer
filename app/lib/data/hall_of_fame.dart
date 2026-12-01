import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cricket_engine/cricket_engine.dart';

/// One approved hat-trick in the Hall of fame (`hallOfFame/{awardId}`),
/// kept by the awardWritten Function (cloud/functions/src/gifts.ts) and
/// readable by everyone. Field names are a storage format: never rename.
class HallEntry {
  const HallEntry({
    required this.awardId,
    required this.kind,
    required this.playerId,
    required this.playerName,
    required this.teamName,
    required this.opponentName,
    required this.matchId,
    required this.gift,
    this.over,
    this.approvedAt,
    this.claimed = false,
    this.giftSent = false,
  });

  final String awardId;
  final HatTrickKind kind;
  final String playerId;
  final String playerName;
  final String teamName;
  final String opponentName;
  final String matchId;

  /// As the admin typed it to read "wins …", e.g. "an SS bat".
  final String gift;
  final int? over;
  final DateTime? approvedAt;
  final bool claimed;
  final bool giftSent;

  /// Null for an entry this app cannot read.
  static HallEntry? fromJson(Map<String, Object?> json) {
    final kind = switch (json['kind']) {
      'sixes' => HatTrickKind.sixes,
      'wickets' => HatTrickKind.wickets,
      _ => null,
    };
    final id = json['awardId'];
    final playerId = json['playerId'];
    if (kind == null || id is! String || playerId is! String || playerId.isEmpty) return null;
    String text(String key) => json[key] is String ? json[key]! as String : '';
    return HallEntry(
      awardId: id,
      kind: kind,
      playerId: playerId,
      playerName: text('playerName'),
      teamName: text('teamName'),
      opponentName: text('opponentName'),
      matchId: text('matchId'),
      gift: text('gift'),
      over: json['over'] is int ? json['over']! as int : null,
      approvedAt: DateTime.tryParse(text('approvedAt')),
      claimed: json['claimed'] == true,
      giftSent: json['giftSent'] == true,
    );
  }

  /// Newest first, by when it was approved.
  static List<HallEntry> newestFirst(Iterable<HallEntry> entries) => entries.toList()
    ..sort((a, b) => (b.approvedAt ?? DateTime(0)).compareTo(a.approvedAt ?? DateTime(0)));
}

/// The Hall of fame in the cloud. Tests use a fake.
abstract interface class CloudHallOfFame {
  /// The latest entries, newest first, live.
  Stream<List<HallEntry>> recent({int limit = 30});

  /// One player's entries, newest first, live: their wins to claim.
  Stream<List<HallEntry>> forPlayer(String playerId);
}

class FirestoreCloudHallOfFame implements CloudHallOfFame {
  FirestoreCloudHallOfFame(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, Object?>> get _hall => _db.collection('hallOfFame');

  static List<HallEntry> _entries(QuerySnapshot<Map<String, Object?>> snapshot) =>
      HallEntry.newestFirst([for (final d in snapshot.docs) ?HallEntry.fromJson(d.data())]);

  @override
  Stream<List<HallEntry>> recent({int limit = 30}) =>
      _hall.orderBy('approvedAt', descending: true).limit(limit).snapshots().map(_entries);

  @override
  Stream<List<HallEntry>> forPlayer(String playerId) =>
      _hall.where('playerId', isEqualTo: playerId).snapshots().map(_entries);
}
