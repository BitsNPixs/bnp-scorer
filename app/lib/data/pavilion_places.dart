import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'cloud_teams.dart';

/// The longest name, town, timings or note a place keeps, and its address
/// (the rules agree).
const maxPlaceText = 60;
const maxPlaceAddress = 120;

/// How many photos a place keeps.
const maxPlacePhotos = 3;

/// The kinds of place in the Pavilion besides grounds, and the words for
/// each.
enum PlaceKind {
  academy(
    collection: 'academies',
    title: 'Academies',
    one: 'academy',
    add: 'Add an academy',
    feeUnit: 'a month',
    timingsHint: 'Days and times (optional)',
    whatsAppLabel: 'Show a WhatsApp button for enquiries',
    whatsAppMessage: 'Hi, I found your academy on BNP Scorer. Can I know more about coaching?',
    empty: 'No academies yet. Coach cricket? Add your academy, so players can find it.',
  ),
  box(
    collection: 'boxes',
    title: 'Box cricket & nets',
    one: 'place',
    add: 'Add box cricket or nets',
    feeUnit: 'an hour',
    timingsHint: 'Opening hours (optional)',
    whatsAppLabel: 'Show a WhatsApp button for bookings',
    whatsAppMessage: 'Hi, I found your place on BNP Scorer. Is a slot free?',
    empty: 'No places yet. Run box cricket or nets? Add it, so players can book.',
  );

  const PlaceKind({
    required this.collection,
    required this.title,
    required this.one,
    required this.add,
    required this.feeUnit,
    required this.timingsHint,
    required this.whatsAppLabel,
    required this.whatsAppMessage,
    required this.empty,
  });

  /// Where the places are kept; also the report kind.
  final String collection;

  /// The Pavilion tile and the list's title.
  final String title;

  /// One of them, in a sentence: "this academy", "this place".
  final String one;

  /// The add button and the add form's title.
  final String add;

  /// What the fee is for: "₹ a month", "₹ an hour".
  final String feeUnit;
  final String timingsHint;
  final String whatsAppLabel;

  /// What WhatsApp opens with.
  final String whatsAppMessage;

  /// The list with nothing in it.
  final String empty;

  /// What a place of this kind can have, in the order shown.
  List<PlaceTag> get tags => [for (final t in PlaceTag.values) if (t.kind == this) t];

  /// The tags the list filters by.
  List<PlaceTag> get filters => [for (final t in tags) if (t.filter) t];
}

/// What a place offers, in the words a player would use.
enum PlaceTag {
  kids(PlaceKind.academy, 'Kids', filter: true),
  teens(PlaceKind.academy, 'Teens', filter: true),
  adults(PlaceKind.academy, 'Adults', filter: true),
  girls(PlaceKind.academy, 'Girls'),
  turfWicket(PlaceKind.academy, 'Turf wicket'),
  concreteWicket(PlaceKind.academy, 'Concrete wicket'),
  bowlingMachine(PlaceKind.academy, 'Bowling machine'),
  physicalTraining(PlaceKind.academy, 'Physical training'),
  playingKit(PlaceKind.academy, 'Playing kit'),
  boxCricket(PlaceKind.box, 'Box cricket', filter: true),
  nets(PlaceKind.box, 'Nets', filter: true),
  indoor(PlaceKind.box, 'Indoor'),
  outdoor(PlaceKind.box, 'Outdoor'),
  floodLights(PlaceKind.box, 'Flood lights'),
  machine(PlaceKind.box, 'Bowling machine'),
  parking(PlaceKind.box, 'Parking');

  const PlaceTag(this.kind, this.label, {this.filter = false});

  final PlaceKind kind;
  final String label;

  /// Shown as a filter on the list.
  final bool filter;
}

/// A place's id, worked out from its kind, name and town, so the same place
/// cannot be added twice: a second add finds the first. 24 hex letters, as
/// the photo service expects.
String placeIdOf(PlaceKind kind, String name, String town) {
  String plain(String text) => searchWords(text).join(' ');
  final digest = sha256.convert(utf8.encode('${kind.name}|${plain(town)}|${plain(name)}'));
  return digest.toString().substring(0, 24);
}

/// An academy, or box cricket and nets, in the Pavilion, as its owner (who
/// added it) described it.
@immutable
class Place {
  const Place({
    required this.kind,
    required this.id,
    required this.name,
    required this.town,
    required this.ownerUid,
    required this.ownerName,
    this.address,
    this.tags = const {},
    this.fee,
    this.timings,
    this.note,
    this.photoUrls = const [],
    this.whatsApp,
  });

  final PlaceKind kind;
  final String id;
  final String name;
  final String town;
  final String ownerUid;
  final String ownerName;
  final String? address;
  final Set<PlaceTag> tags;

  /// Rupees [PlaceKind.feeUnit], when the owner gave one.
  final int? fee;

  /// Coaching days and times, or opening hours, as typed.
  final String? timings;
  final String? note;
  final List<String> photoUrls;

  /// The number people message, in E.164; set only when the owner ticked to
  /// show it. Anyone who taps the button sees it.
  final String? whatsApp;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'town': town,
        'ownerUid': ownerUid,
        'ownerName': ownerName,
        'address': ?address,
        'tags': [for (final t in tags) t.name],
        'fee': ?fee,
        'timings': ?timings,
        'note': ?note,
        'photoUrls': photoUrls,
        'whatsApp': ?whatsApp,
      };

  /// Reads a stored place; tags from a newer app, or of another kind, are
  /// skipped.
  factory Place.fromJson(PlaceKind kind, Map<String, Object?> json) => Place(
        kind: kind,
        id: json['id']! as String,
        name: json['name']! as String,
        town: json['town']! as String,
        ownerUid: json['ownerUid']! as String,
        ownerName: json['ownerName'] as String? ?? 'A player',
        address: json['address'] as String?,
        tags: {
          for (final name in json['tags'] as List? ?? const [])
            ?kind.tags.where((t) => t.name == name).firstOrNull,
        },
        fee: (json['fee'] as num?)?.toInt(),
        timings: json['timings'] as String?,
        note: json['note'] as String?,
        photoUrls: [for (final u in json['photoUrls'] as List? ?? const []) if (u is String) u],
        whatsApp: json['whatsApp'] as String?,
      );

  /// The words search looks in: name and town.
  List<String> get searchTokens => searchTokensFor([name, town]);
}

/// Thrown when a place of that kind with the same name is already in that
/// town.
class DuplicatePlace implements Exception {
  const DuplicatePlace(this.existing);

  final Place existing;
}

/// Academies and box cricket anyone can find (`academies/{id}`,
/// `boxes/{id}`, in `firestore.rules`). Only the owner changes a place.
abstract interface class CloudPlaces {
  /// Adds [place]; throws [DuplicatePlace] when its id is taken.
  Future<void> add(Place place);

  /// Saves the owner's changes; the name and town stay as they were.
  Future<void> update(Place place);

  Future<void> delete(PlaceKind kind, String id);

  Future<Place?> byId(PlaceKind kind, String id);

  /// Places matching every word of [query] in their name or town; the
  /// newest when [query] is empty.
  Future<List<Place>> search(PlaceKind kind, String query, {int limit = 30});
}

class FirestoreCloudPlaces implements CloudPlaces {
  FirestoreCloudPlaces(this._db);

  final FirebaseFirestore _db;

  /// Bump only for a change older app versions cannot read.
  static const schema = 1;

  CollectionReference<Map<String, Object?>> _of(PlaceKind kind) => _db.collection(kind.collection);

  Map<String, Object?> _doc(Place place) => {
        ...place.toJson(),
        'search': place.searchTokens,
        'schema': schema,
        'savedAt': FieldValue.serverTimestamp(),
      };

  @override
  Future<void> add(Place place) async {
    final existing = await byId(place.kind, place.id);
    if (existing != null) throw DuplicatePlace(existing);
    await _of(place.kind).doc(place.id).set({..._doc(place), 'createdAt': FieldValue.serverTimestamp()});
  }

  @override
  Future<void> update(Place place) => _of(place.kind).doc(place.id).set(_doc(place), SetOptions(merge: true));

  @override
  Future<void> delete(PlaceKind kind, String id) => _of(kind).doc(id).delete();

  @override
  Future<Place?> byId(PlaceKind kind, String id) async {
    final doc = await _of(kind).doc(id).get();
    final data = doc.data();
    return data == null ? null : _tryParse(kind, doc.id, data);
  }

  @override
  Future<List<Place>> search(PlaceKind kind, String query, {int limit = 30}) async {
    final first = firstSearchWord(query);
    final found = first == null
        ? await _of(kind).orderBy('createdAt', descending: true).limit(limit).get()
        : await _of(kind).where('search', arrayContains: first).limit(limit).get();
    return [
      for (final doc in found.docs)
        if (_tryParse(kind, doc.id, doc.data()) case final place?
            when first == null || tokensMatch(place.searchTokens, query))
          place,
    ];
  }

  static Place? _tryParse(PlaceKind kind, String id, Map<String, Object?> data) {
    try {
      final schema = data['schema'];
      if (schema is int && schema > FirestoreCloudPlaces.schema) {
        throw const FormatException('Saved by a newer version of BNP Scorer.');
      }
      return Place.fromJson(kind, data);
    } on Object catch (e) {
      debugPrint('Skipping ${kind.collection} $id that cannot be read: $e');
      return null;
    }
  }
}
