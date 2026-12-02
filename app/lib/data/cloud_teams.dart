import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/foundation.dart';

import 'accounts.dart';

/// Letters and digits that cannot be mixed up when read out or typed: no
/// 0/O, 1/I/L. Thirty-one of them, so six make close to a billion codes.
const joinCodeAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

/// The six-character code players type to ask to join a team. Worked out
/// from the team id, so it never changes and nothing extra is stored to
/// make it.
String joinCodeOf(String teamId) {
  final digest = sha256.convert(utf8.encode(teamId)).bytes;
  return String.fromCharCodes([
    for (var i = 0; i < 6; i++) joinCodeAlphabet.codeUnitAt(digest[i] % joinCodeAlphabet.length),
  ]);
}

/// A typed code in the form [joinCodeOf] gives, or null when it cannot be
/// one. Case and spaces do not matter.
String? normalizeJoinCode(String raw) {
  final code = raw.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
  if (code.length != 6) return null;
  return code.split('').every(joinCodeAlphabet.contains) ? code : null;
}

/// The most words of a team's name and city that search looks at, and the
/// longest start of a word it matches. The rules allow [maxSearchWords] x
/// [maxSearchPrefix] entries.
const maxSearchWords = 8;
const maxSearchPrefix = 20;

/// The longest town or city a team keeps (the rules agree).
const maxCityLength = 60;

/// The lowercase words of [text], letters and digits only.
List<String> searchWords(String text) =>
    text.toLowerCase().split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)).where((w) => w.isNotEmpty).toList();

String _clipWord(String word) => word.length > maxSearchPrefix ? word.substring(0, maxSearchPrefix) : word;

/// The `search` field of a listed team: every start of every word of its
/// name and city ("Nagercoil Strikers" holds "n", "na", ... "s", "st", ...),
/// so typing the start of any word finds it with one array query.
List<String> searchTokensOf(Team team) => searchTokensFor([team.name, team.city ?? '']);

/// Every start of every word of [texts], at most [maxSearchWords] words, for
/// a `search` field; shared by teams and Pavilion listings.
List<String> searchTokensFor(List<String> texts) => {
      for (final word in [for (final t in texts) ...searchWords(t)].take(maxSearchWords))
        for (var i = 1; i <= word.length && i <= maxSearchPrefix; i++) word.substring(0, i),
    }.toList();

/// Whether [tokens] (a `search` field) hold every word typed in [query], each
/// as the start of a word.
bool tokensMatch(Iterable<String> tokens, String query) {
  final all = tokens.toSet();
  return searchWords(query).every((w) => all.contains(_clipWord(w)));
}

/// The first word of [query] as the one array query looks for, or null.
String? firstSearchWord(String query) {
  final words = searchWords(query);
  return words.isEmpty ? null : _clipWord(words.first);
}

/// Whether [team] matches every word typed in [query], each as the start of
/// one of its words.
bool teamMatches(Team team, String query) => tokensMatch(searchTokensOf(team), query);

/// A team its captain shared, and who that is.
class PublishedTeam {
  const PublishedTeam({required this.team, required this.ownerUid, required this.ownerName});

  final Team team;
  final String ownerUid;
  final String ownerName;
}

/// A player asking to join a team, by their profile id.
class JoinRequest {
  const JoinRequest({required this.playerId, required this.name});

  final String playerId;
  final String name;
}

/// A player who left a team, until its captain's phone has dropped them
/// (`teams/{id}/leaves/{playerId}`).
class TeamLeave {
  const TeamLeave({required this.playerId, required this.name});

  final String playerId;
  final String name;
}

/// The fewest players a team keeps: nobody leaves a team of this many.
const minTeamPlayers = 2;

/// Shared teams (`teams/{id}`) and the requests to join them
/// (`teams/{id}/joins/{playerId}`), in `firestore.rules`. A team is public
/// once a signed-in scorer saves it (unless hidden from search) or shares
/// its invite; only its owner changes it.
abstract interface class CloudTeams {
  /// Publishes [team] under [owner]. A [listed] team can be found by search;
  /// one hidden from search is still readable by its id and join code.
  Future<void> publishTeam(Team team, Scorer owner, {bool listed = true});

  /// The published team with this id, or null.
  Future<PublishedTeam?> teamById(String teamId);

  /// Listed teams matching every word of [query], up to [limit].
  Future<List<PublishedTeam>> search(String query, {int limit = 30});

  Future<void> unpublishTeam(String teamId);

  /// The shared team with this join code, or null.
  Future<PublishedTeam?> teamByCode(String code);

  /// Shared teams [playerId] is in.
  Future<List<PublishedTeam>> teamsOfPlayer(String playerId);

  /// Who has asked to join, live. Only the captain may read it.
  Stream<List<JoinRequest>> joins(String teamId);

  /// Asks to join as the player [playerId], whose profile the signed-in user
  /// owns (the rules check).
  Future<void> requestJoin(String teamId, {required String playerId, required String name});

  /// Removes a request, accepted or not.
  Future<void> dismissJoin(String teamId, String playerId);

  /// Leaves the team as the player [playerId], whose profile the signed-in
  /// user owns and who is on its squad (the rules check). The server takes
  /// them off the published squad and tells the captain.
  Future<void> leave(String teamId, {required String playerId, required String name});

  /// Who left the team and is still to be dropped from the captain's own
  /// copy. Only the captain and the leaver may read it.
  Future<List<TeamLeave>> leaves(String teamId);

  /// Removes a leave record, once the captain's copy has dropped the player.
  Future<void> dismissLeave(String teamId, String playerId);
}

class FirestoreCloudTeams implements CloudTeams {
  FirestoreCloudTeams(this._db);

  final FirebaseFirestore _db;

  /// Bump only for a change older app versions cannot read.
  static const schema = 1;

  CollectionReference<Map<String, Object?>> get _teams => _db.collection('teams');
  CollectionReference<Map<String, Object?>> _joins(String teamId) => _teams.doc(teamId).collection('joins');
  CollectionReference<Map<String, Object?>> _leaves(String teamId) => _teams.doc(teamId).collection('leaves');

  @override
  Future<void> publishTeam(Team team, Scorer owner, {bool listed = true}) => _teams.doc(team.id).set({
        ...team.toJson(),
        'playerIds': [for (final p in team.players) p.id],
        // Empty for a team hidden from search, so no query finds it.
        'search': listed ? searchTokensOf(team) : const <String>[],
        'joinCode': joinCodeOf(team.id),
        'ownerUid': owner.uid,
        'ownerName': owner.name,
        'schema': schema,
        'savedAt': FieldValue.serverTimestamp(),
      });

  @override
  Future<void> unpublishTeam(String teamId) => _teams.doc(teamId).delete();

  @override
  Future<PublishedTeam?> teamById(String teamId) async {
    final doc = await _teams.doc(teamId).get();
    final data = doc.data();
    return data == null ? null : _tryParse(doc.id, data);
  }

  @override
  Future<List<PublishedTeam>> search(String query, {int limit = 30}) async {
    final words = searchWords(query);
    if (words.isEmpty) return const [];
    // One array query on the first word; the rest are checked here.
    final found = await _teams.where('search', arrayContains: _clipWord(words.first)).limit(limit).get();
    return [
      for (final doc in found.docs)
        if (_tryParse(doc.id, doc.data()) case final team? when teamMatches(team.team, query)) team,
    ];
  }

  @override
  Future<PublishedTeam?> teamByCode(String code) async {
    final query = await _teams.where('joinCode', isEqualTo: code).limit(1).get();
    return query.docs.isEmpty ? null : _tryParse(query.docs.first.id, query.docs.first.data());
  }

  @override
  Future<List<PublishedTeam>> teamsOfPlayer(String playerId) async {
    final query = await _teams.where('playerIds', arrayContains: playerId).limit(50).get();
    return [for (final doc in query.docs) ?_tryParse(doc.id, doc.data())];
  }

  @override
  Stream<List<JoinRequest>> joins(String teamId) => _joins(teamId).snapshots().map((query) => [
        for (final doc in query.docs)
          JoinRequest(playerId: doc.id, name: doc.data()['name'] as String? ?? 'A player'),
      ]);

  @override
  Future<void> requestJoin(String teamId, {required String playerId, required String name}) => (_db.batch()
        // Coming back: an old record of leaving would take them off again.
        ..delete(_leaves(teamId).doc(playerId))
        ..set(_joins(teamId).doc(playerId), {'playerId': playerId, 'name': name, 'at': FieldValue.serverTimestamp()}))
      .commit();

  @override
  Future<void> dismissJoin(String teamId, String playerId) => _joins(teamId).doc(playerId).delete();

  @override
  Future<void> leave(String teamId, {required String playerId, required String name}) =>
      _leaves(teamId).doc(playerId).set({'playerId': playerId, 'name': name, 'at': FieldValue.serverTimestamp()});

  @override
  Future<List<TeamLeave>> leaves(String teamId) async => [
        for (final doc in (await _leaves(teamId).get()).docs)
          TeamLeave(playerId: doc.id, name: doc.data()['name'] as String? ?? 'A player'),
      ];

  @override
  Future<void> dismissLeave(String teamId, String playerId) => _leaves(teamId).doc(playerId).delete();

  static PublishedTeam? _tryParse(String id, Map<String, Object?> data) {
    try {
      return parsePublishedTeam(data);
    } on Object catch (e) {
      debugPrint('Skipping shared team $id that cannot be read: $e');
      return null;
    }
  }
}

/// Reads a shared team. Throws on one this app cannot read.
PublishedTeam parsePublishedTeam(Map<String, Object?> data) {
  final schema = data['schema'];
  if (schema is int && schema > FirestoreCloudTeams.schema) {
    throw const FormatException('This team was saved by a newer version of BNP Scorer.');
  }
  return PublishedTeam(
    team: Team.fromJson(data),
    ownerUid: data['ownerUid']! as String,
    ownerName: data['ownerName'] as String? ?? 'A captain',
  );
}
