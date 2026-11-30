import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'accounts.dart';
import 'cloud_teams.dart';

/// The longest name, town or address a ground keeps (the rules agree).
const maxGroundText = 60;
const maxGroundAddress = 120;

/// How many photos a ground keeps.
const maxGroundPhotos = 3;

/// What a ground's pitch is made of.
enum Pitch {
  turf('Turf'),
  mud('Mud'),
  cement('Cement'),
  astroturf('Astroturf'),
  matting('Matting');

  const Pitch(this.label);

  final String label;
}

/// What a ground has, in the words a player would use.
enum Facility {
  floodLights('Flood lights'),
  nets('Nets'),
  water('Drinking water'),
  toilets('Toilets'),
  parking('Parking'),
  shade('Shade');

  const Facility(this.label);

  final String label;
}

/// A ground's id, worked out from its name and town, so the same ground
/// cannot be added twice: a second add finds the first.
String groundIdOf(String name, String town) {
  String plain(String text) => searchWords(text).join(' ');
  final digest = sha256.convert(utf8.encode('${plain(town)}|${plain(name)}'));
  return digest.toString().substring(0, 24);
}

/// A ground in the Pavilion, as its owner (who added it) described it.
@immutable
class Ground {
  const Ground({
    required this.id,
    required this.name,
    required this.town,
    required this.ownerUid,
    required this.ownerName,
    this.address,
    this.pitches = const {},
    this.facilities = const {},
    this.fee,
    this.photoUrls = const [],
    this.whatsApp,
  });

  final String id;
  final String name;
  final String town;
  final String ownerUid;
  final String ownerName;
  final String? address;
  final Set<Pitch> pitches;
  final Set<Facility> facilities;

  /// Rupees per match, when the owner gave one.
  final int? fee;
  final List<String> photoUrls;

  /// The number teams message about booking, in E.164; set only when the
  /// owner ticked to show it. Anyone who taps the button sees it.
  final String? whatsApp;

  Ground copyWith({
    String? address,
    Set<Pitch>? pitches,
    Set<Facility>? facilities,
    int? Function()? fee,
    List<String>? photoUrls,
    String? Function()? whatsApp,
  }) =>
      Ground(
        id: id,
        name: name,
        town: town,
        ownerUid: ownerUid,
        ownerName: ownerName,
        address: address ?? this.address,
        pitches: pitches ?? this.pitches,
        facilities: facilities ?? this.facilities,
        fee: fee == null ? this.fee : fee(),
        photoUrls: photoUrls ?? this.photoUrls,
        whatsApp: whatsApp == null ? this.whatsApp : whatsApp(),
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'town': town,
        'ownerUid': ownerUid,
        'ownerName': ownerName,
        'address': ?address,
        'pitches': [for (final p in pitches) p.name],
        'facilities': [for (final f in facilities) f.name],
        'fee': ?fee,
        'photoUrls': photoUrls,
        'whatsApp': ?whatsApp,
      };

  /// Reads a stored ground; unknown pitches or facilities from a newer app
  /// are skipped.
  factory Ground.fromJson(Map<String, Object?> json) {
    Set<T> named<T extends Enum>(List<T> values, Object? raw) => {
          for (final name in raw is List ? raw : const [])
            ?values.where((v) => v.name == name).firstOrNull,
        };
    return Ground(
      id: json['id']! as String,
      name: json['name']! as String,
      town: json['town']! as String,
      ownerUid: json['ownerUid']! as String,
      ownerName: json['ownerName'] as String? ?? 'A player',
      address: json['address'] as String?,
      pitches: named(Pitch.values, json['pitches']),
      facilities: named(Facility.values, json['facilities']),
      fee: (json['fee'] as num?)?.toInt(),
      photoUrls: [for (final u in json['photoUrls'] as List? ?? const []) if (u is String) u],
      whatsApp: json['whatsApp'] as String?,
    );
  }
}

/// Thrown when a ground with the same name is already in that town.
class DuplicateGround implements Exception {
  const DuplicateGround(this.existing);

  final Ground existing;
}

/// Grounds anyone can find (`grounds/{id}`) and reports about them
/// (`reports/{id}`), in `firestore.rules`. Only the owner changes a ground.
abstract interface class CloudGrounds {
  /// Adds [ground]; throws [DuplicateGround] when its id is taken.
  Future<void> add(Ground ground);

  /// Saves the owner's changes; the name and town stay as they were.
  Future<void> update(Ground ground);

  Future<void> delete(String groundId);

  Future<Ground?> byId(String groundId);

  /// Grounds matching every word of [query] in their name or town; the
  /// newest when [query] is empty.
  Future<List<Ground>> search(String query, {int limit = 30});

  /// Tells us something is wrong with a listing.
  Future<void> report({required String kind, required String targetId, required String reason, required Scorer from});
}

class FirestoreCloudGrounds implements CloudGrounds {
  FirestoreCloudGrounds(this._db);

  final FirebaseFirestore _db;

  /// Bump only for a change older app versions cannot read.
  static const schema = 1;

  CollectionReference<Map<String, Object?>> get _grounds => _db.collection('grounds');

  Map<String, Object?> _doc(Ground ground) => {
        ...ground.toJson(),
        'search': searchTokensFor([ground.name, ground.town]),
        'schema': schema,
        'savedAt': FieldValue.serverTimestamp(),
      };

  @override
  Future<void> add(Ground ground) async {
    final existing = await byId(ground.id);
    if (existing != null) throw DuplicateGround(existing);
    await _grounds.doc(ground.id).set({..._doc(ground), 'createdAt': FieldValue.serverTimestamp()});
  }

  @override
  Future<void> update(Ground ground) => _grounds.doc(ground.id).set(_doc(ground), SetOptions(merge: true));

  @override
  Future<void> delete(String groundId) => _grounds.doc(groundId).delete();

  @override
  Future<Ground?> byId(String groundId) async {
    final doc = await _grounds.doc(groundId).get();
    final data = doc.data();
    return data == null ? null : _tryParse(doc.id, data);
  }

  @override
  Future<List<Ground>> search(String query, {int limit = 30}) async {
    final first = firstSearchWord(query);
    final found = first == null
        ? await _grounds.orderBy('createdAt', descending: true).limit(limit).get()
        : await _grounds.where('search', arrayContains: first).limit(limit).get();
    return [
      for (final doc in found.docs)
        if (_tryParse(doc.id, doc.data()) case final ground?
            when first == null || tokensMatch(searchTokensFor([ground.name, ground.town]), query))
          ground,
    ];
  }

  @override
  Future<void> report({required String kind, required String targetId, required String reason, required Scorer from}) =>
      _db.collection('reports').add({
        'kind': kind,
        'targetId': targetId,
        'reason': reason,
        'reporterUid': from.uid,
        'createdAt': FieldValue.serverTimestamp(),
      });

  static Ground? _tryParse(String id, Map<String, Object?> data) {
    try {
      final schema = data['schema'];
      if (schema is int && schema > FirestoreCloudGrounds.schema) {
        throw const FormatException('Saved by a newer version of BNP Scorer.');
      }
      return Ground.fromJson(data);
    } on Object catch (e) {
      debugPrint('Skipping ground $id that cannot be read: $e');
      return null;
    }
  }
}
