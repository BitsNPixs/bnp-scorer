import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'accounts.dart';
import 'cloud_matches.dart';
import 'match_record.dart';

/// How long a handover code works: long enough to read it out at the
/// ground, short enough that a code seen later is no use.
const handoverFor = Duration(minutes: 15);

/// Letters and digits that cannot be misread for each other (no 0/O, 1/I).
const _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const handoverCodeLength = 8;

/// A new code: 8 characters from 32, about a trillion choices, so guessing
/// one over the network in the 15 minutes it works is hopeless. The code is
/// the document's id and cannot be listed, only read by whoever knows it.
String newHandoverCode([Random? random]) {
  final r = random ?? Random.secure();
  return [for (var i = 0; i < handoverCodeLength; i++) _codeAlphabet[r.nextInt(_codeAlphabet.length)]].join();
}

/// [typed] as a code, forgiving case, spaces and dashes; null when it
/// cannot be one.
String? normalizeHandoverCode(String typed) {
  final code = typed.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
  if (code.length != handoverCodeLength) return null;
  return code.split('').every(_codeAlphabet.contains) ? code : null;
}

/// "ABCD-EFGH", easier to read out.
String handoverCodeText(String code) =>
    code.length == handoverCodeLength ? '${code.substring(0, 4)}-${code.substring(4)}' : code;

/// A match offered to another scorer: who offers it and until when.
class Handover {
  const Handover({
    required this.code,
    required this.matchId,
    required this.fromUid,
    required this.fromName,
    required this.until,
  });

  final String code;
  final String matchId;
  final String fromUid;
  final String fromName;
  final DateTime until;
}

/// Why a handover cannot happen, in words for a scorer.
class HandoverException implements Exception {
  const HandoverException(this.message);

  final String message;

  static const unknown = HandoverException('That code is not right, or it has run out. Ask for a new one.');
  static const taken = HandoverException('Someone already took this match over, or the code ran out.');

  @override
  String toString() => message;
}

/// Handing a live published match from one signed-in scorer to another.
/// The scorer offers it with a code; whoever enters the code becomes the
/// match's scorer (`firestore.rules` allows that one change, with a live
/// code and every ball as it was). The first phone sees the new owner
/// through [CloudMatches.watch].
abstract interface class MatchHandovers {
  /// A new code for [record], good for [handoverFor].
  Future<Handover> offer(MatchRecord record, Scorer from);

  /// Withdraws an offer nobody took.
  Future<void> cancel(String code);

  /// What [code] offers, with the match as it is now. Throws
  /// [HandoverException] when the code is unknown or has run out.
  Future<({Handover handover, PublishedMatch match})> look(String code);

  /// Makes [me] the scorer of [handover]'s match and returns it. Throws
  /// [HandoverException] when someone was quicker or the code ran out.
  Future<PublishedMatch> take(Handover handover, Scorer me);
}

class FirestoreMatchHandovers implements MatchHandovers {
  FirestoreMatchHandovers(this._db, this._matches);

  final FirebaseFirestore _db;
  final CloudMatches _matches;

  CollectionReference<Map<String, Object?>> get _handovers => _db.collection('handovers');

  @override
  Future<Handover> offer(MatchRecord record, Scorer from) async {
    final handover = Handover(
      code: newHandoverCode(),
      matchId: record.id,
      fromUid: from.uid,
      fromName: from.name,
      until: DateTime.now().add(handoverFor),
    );
    await _handovers.doc(handover.code).set({
      'matchId': handover.matchId,
      'fromUid': handover.fromUid,
      'fromName': handover.fromName,
      'until': Timestamp.fromDate(handover.until),
    });
    return handover;
  }

  @override
  Future<void> cancel(String code) => _handovers.doc(code).delete();

  @override
  Future<({Handover handover, PublishedMatch match})> look(String code) async {
    final DocumentSnapshot<Map<String, Object?>> doc;
    try {
      doc = await _handovers.doc(code).get();
    } on FirebaseException {
      throw HandoverException.unknown;
    }
    final data = doc.data();
    final until = data?['until'];
    if (data == null || until is! Timestamp || until.toDate().isBefore(DateTime.now())) {
      throw HandoverException.unknown;
    }
    final handover = Handover(
      code: code,
      matchId: data['matchId']! as String,
      fromUid: data['fromUid']! as String,
      fromName: data['fromName'] as String? ?? 'A scorer',
      until: until.toDate(),
    );
    final match = await _matches.watch(handover.matchId).first;
    if (match == null || match.ownerUid != handover.fromUid) throw HandoverException.taken;
    return (handover: handover, match: match);
  }

  @override
  Future<PublishedMatch> take(Handover handover, Scorer me) async {
    try {
      await _db.collection('matches').doc(handover.matchId).update({
        'ownerUid': me.uid,
        'ownerName': me.name,
        'publishedBy': me.uid,
        // The rules read the code to check the offer; the next save drops it.
        'handoverCode': handover.code,
      });
    } on FirebaseException {
      throw HandoverException.taken;
    }
    // Used up: nobody else can try it. Best effort; it runs out anyway.
    _handovers.doc(handover.code).delete().ignore();
    final match = await _matches.watch(handover.matchId).first;
    if (match == null) throw HandoverException.taken;
    return match;
  }
}
