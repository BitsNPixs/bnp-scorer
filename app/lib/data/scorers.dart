import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'cloud_teams.dart';

/// The longest town, places or note a scorer's listing keeps (the rules
/// agree).
const maxScorerText = 60;
const maxScorerNote = 120;

/// A scorer who listed themselves in the Pavilion, so teams can ask them to
/// score. One per account, kept under the account id. Their numbers are
/// never stored here: they come from the matches they published.
@immutable
class ScorerListing {
  const ScorerListing({
    required this.uid,
    required this.name,
    required this.town,
    this.places,
    this.fee,
    this.note,
    this.whatsApp,
    this.photoUrl,
  });

  /// The account id, the same as on the matches they publish.
  final String uid;
  final String name;
  final String town;

  /// Other places they go, as they typed them.
  final String? places;

  /// Rupees a match; null when they score for free.
  final int? fee;
  final String? note;

  /// The number teams message, in E.164; set only when the scorer ticked to
  /// show it. Anyone who taps the button sees it.
  final String? whatsApp;

  /// Their player profile's photo, when they have one.
  final String? photoUrl;

  bool get free => fee == null;

  Map<String, Object?> toJson() => {
        'uid': uid,
        'name': name,
        'town': town,
        'places': ?places,
        'fee': ?fee,
        'note': ?note,
        'whatsApp': ?whatsApp,
        'photoUrl': ?photoUrl,
      };

  factory ScorerListing.fromJson(Map<String, Object?> json) => ScorerListing(
        uid: json['uid']! as String,
        name: json['name'] as String? ?? 'A scorer',
        town: json['town']! as String,
        places: json['places'] as String?,
        fee: (json['fee'] as num?)?.toInt(),
        note: json['note'] as String?,
        whatsApp: json['whatsApp'] as String?,
        photoUrl: json['photoUrl'] as String?,
      );

  /// The words search looks in: name, town and the other places.
  List<String> get searchTokens => searchTokensFor([name, town, ?places]);
}

/// Scorers anyone can find (`scorers/{uid}`, in `firestore.rules`). Only the
/// scorer saves or removes their own listing.
abstract interface class CloudScorers {
  Future<void> save(ScorerListing listing);

  Future<void> delete(String uid);

  Future<ScorerListing?> byUid(String uid);

  /// Scorers matching every word of [query] in their name, town or places;
  /// the newest when [query] is empty.
  Future<List<ScorerListing>> search(String query, {int limit = 30});
}

class FirestoreCloudScorers implements CloudScorers {
  FirestoreCloudScorers(this._db);

  final FirebaseFirestore _db;

  /// Bump only for a change older app versions cannot read.
  static const schema = 1;

  CollectionReference<Map<String, Object?>> get _scorers => _db.collection('scorers');

  @override
  Future<void> save(ScorerListing listing) async {
    final doc = _scorers.doc(listing.uid);
    final isNew = !(await doc.get()).exists;
    await doc.set({
      ...listing.toJson(),
      // The rules' own-document checks read the owner from here.
      'ownerUid': listing.uid,
      'search': listing.searchTokens,
      'schema': schema,
      'savedAt': FieldValue.serverTimestamp(),
      if (isNew) 'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  @override
  Future<void> delete(String uid) => _scorers.doc(uid).delete();

  @override
  Future<ScorerListing?> byUid(String uid) async {
    final doc = await _scorers.doc(uid).get();
    final data = doc.data();
    return data == null ? null : _tryParse(doc.id, data);
  }

  @override
  Future<List<ScorerListing>> search(String query, {int limit = 30}) async {
    final first = firstSearchWord(query);
    final found = first == null
        ? await _scorers.orderBy('createdAt', descending: true).limit(limit).get()
        : await _scorers.where('search', arrayContains: first).limit(limit).get();
    return [
      for (final doc in found.docs)
        if (_tryParse(doc.id, doc.data()) case final listing?
            when first == null || tokensMatch(listing.searchTokens, query))
          listing,
    ];
  }

  static ScorerListing? _tryParse(String id, Map<String, Object?> data) {
    try {
      final schema = data['schema'];
      if (schema is int && schema > FirestoreCloudScorers.schema) {
        throw const FormatException('Saved by a newer version of BNP Scorer.');
      }
      return ScorerListing.fromJson(data);
    } on Object catch (e) {
      debugPrint('Skipping scorer $id that cannot be read: $e');
      return null;
    }
  }
}
