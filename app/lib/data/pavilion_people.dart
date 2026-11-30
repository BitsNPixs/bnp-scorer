import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'cloud_teams.dart';

/// The longest town, places or note a listing keeps (the rules agree).
const maxPersonText = 60;
const maxPersonNote = 120;

/// The most matches an umpire can hide from their page (the rules agree).
const maxHiddenMatches = 200;

/// The people teams can find in the Pavilion, and the words for each.
enum PavilionRole {
  scorer(collection: 'scorers', person: 'scorer', title: 'Scorers', did: 'scored', doWord: 'score'),
  umpire(collection: 'umpires', person: 'umpire', title: 'Umpires', did: 'umpired', doWord: 'umpire');

  const PavilionRole({
    required this.collection,
    required this.person,
    required this.title,
    required this.did,
    required this.doWord,
  });

  /// Where the listings are kept, and the report kind (`person`).
  final String collection;

  /// One of them, in lower case: "scorer".
  final String person;

  /// The Pavilion tile and the list's title: "Scorers".
  final String title;

  /// What they did in a match: "scored", "umpired".
  final String did;

  /// What they do: "score", "umpire".
  final String doWord;

  /// "Scorer", "Umpire".
  String get personTitle => '${person[0].toUpperCase()}${person.substring(1)}';

  /// "a scorer", "an umpire".
  String get aPerson => '${'aeiou'.contains(person[0]) ? 'an' : 'a'} $person';
}

/// Someone who listed themselves in the Pavilion, so teams can ask them to
/// score or umpire. One per account and role, kept under the account id.
/// Their numbers are never stored here: they come from published matches.
@immutable
class PersonListing {
  const PersonListing({
    required this.role,
    required this.uid,
    required this.name,
    required this.town,
    this.places,
    this.fee,
    this.note,
    this.whatsApp,
    this.photoUrl,
    this.hiddenMatchIds = const [],
  });

  final PavilionRole role;

  /// The account id, the same as on the matches they publish or are named
  /// on.
  final String uid;
  final String name;
  final String town;

  /// Other places they go, as they typed them.
  final String? places;

  /// Rupees a match; null when they do it for free.
  final int? fee;
  final String? note;

  /// The number teams message, in E.164; set only when they ticked to show
  /// it. Anyone who taps the button sees it.
  final String? whatsApp;

  /// Their player profile's photo, when they have one.
  final String? photoUrl;

  /// Matches an umpire said they did not umpire: left off their page and
  /// out of their count.
  final List<String> hiddenMatchIds;

  bool get free => fee == null;

  PersonListing withHidden(List<String> hiddenMatchIds) => PersonListing(
        role: role,
        uid: uid,
        name: name,
        town: town,
        places: places,
        fee: fee,
        note: note,
        whatsApp: whatsApp,
        photoUrl: photoUrl,
        hiddenMatchIds: hiddenMatchIds,
      );

  Map<String, Object?> toJson() => {
        'uid': uid,
        'name': name,
        'town': town,
        'places': ?places,
        'fee': ?fee,
        'note': ?note,
        'whatsApp': ?whatsApp,
        'photoUrl': ?photoUrl,
        if (hiddenMatchIds.isNotEmpty) 'hiddenMatchIds': hiddenMatchIds,
      };

  factory PersonListing.fromJson(PavilionRole role, Map<String, Object?> json) => PersonListing(
        role: role,
        uid: json['uid']! as String,
        name: json['name'] as String? ?? 'A ${role.person}',
        town: json['town']! as String,
        places: json['places'] as String?,
        fee: (json['fee'] as num?)?.toInt(),
        note: json['note'] as String?,
        whatsApp: json['whatsApp'] as String?,
        photoUrl: json['photoUrl'] as String?,
        hiddenMatchIds: [for (final id in json['hiddenMatchIds'] as List? ?? const []) if (id is String) id],
      );

  /// The words search looks in: name, town and the other places.
  List<String> get searchTokens => searchTokensFor([name, town, ?places]);
}

/// Scorers and umpires anyone can find (`scorers/{uid}`, `umpires/{uid}`,
/// in `firestore.rules`). Only the person saves or removes their listing.
abstract interface class CloudPeople {
  Future<void> save(PersonListing listing);

  Future<void> delete(PavilionRole role, String uid);

  Future<PersonListing?> byUid(PavilionRole role, String uid);

  /// People matching every word of [query] in their name, town or places;
  /// the newest when [query] is empty.
  Future<List<PersonListing>> search(PavilionRole role, String query, {int limit = 30});
}

class FirestoreCloudPeople implements CloudPeople {
  FirestoreCloudPeople(this._db);

  final FirebaseFirestore _db;

  /// Bump only for a change older app versions cannot read.
  static const schema = 1;

  CollectionReference<Map<String, Object?>> _of(PavilionRole role) => _db.collection(role.collection);

  @override
  Future<void> save(PersonListing listing) async {
    final doc = _of(listing.role).doc(listing.uid);
    final isNew = !(await doc.get()).exists;
    await doc.set({
      ...listing.toJson(),
      // Cleared on purpose when nothing is hidden, since this merges.
      if (listing.hiddenMatchIds.isEmpty) 'hiddenMatchIds': FieldValue.delete(),
      // The rules' own-document checks read the owner from here.
      'ownerUid': listing.uid,
      'search': listing.searchTokens,
      'schema': schema,
      'savedAt': FieldValue.serverTimestamp(),
      if (isNew) 'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  @override
  Future<void> delete(PavilionRole role, String uid) => _of(role).doc(uid).delete();

  @override
  Future<PersonListing?> byUid(PavilionRole role, String uid) async {
    final doc = await _of(role).doc(uid).get();
    final data = doc.data();
    return data == null ? null : _tryParse(role, doc.id, data);
  }

  @override
  Future<List<PersonListing>> search(PavilionRole role, String query, {int limit = 30}) async {
    final first = firstSearchWord(query);
    final found = first == null
        ? await _of(role).orderBy('createdAt', descending: true).limit(limit).get()
        : await _of(role).where('search', arrayContains: first).limit(limit).get();
    return [
      for (final doc in found.docs)
        if (_tryParse(role, doc.id, doc.data()) case final listing?
            when first == null || tokensMatch(listing.searchTokens, query))
          listing,
    ];
  }

  static PersonListing? _tryParse(PavilionRole role, String id, Map<String, Object?> data) {
    try {
      final schema = data['schema'];
      if (schema is int && schema > FirestoreCloudPeople.schema) {
        throw const FormatException('Saved by a newer version of BNP Scorer.');
      }
      return PersonListing.fromJson(role, data);
    } on Object catch (e) {
      debugPrint('Skipping ${role.person} $id that cannot be read: $e');
      return null;
    }
  }
}
