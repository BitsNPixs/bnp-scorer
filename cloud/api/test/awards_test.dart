import 'package:bnp_api/awards.dart';
import 'package:bnp_api/projector.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late FakeMatchStore matches;
  late FakeAwardStore store;
  late List<Map<String, Object?>> logs;

  /// A projector counting matches created from 15 Dec 2026, or none.
  Projector projector({String? from = '2026-12-15'}) => Projector(
        matches,
        awards: Awards(
          store,
          from: awardsFromSetting(from),
          now: () => DateTime.utc(2026, 12, 20, 12),
          log: logs.add,
        ),
        now: () => DateTime.utc(2026, 12, 20, 12),
        log: logs.add,
      );

  setUp(() {
    matches = FakeMatchStore();
    store = FakeAwardStore();
    logs = [];
  });

  const id = 'm1-sixes-a1-i1-o0b2';

  group('the start date', () {
    test('a date is midnight in India; a full time is taken as it is', () {
      expect(awardsFromSetting('2026-12-15'), DateTime.utc(2026, 12, 14, 18, 30));
      expect(awardsFromSetting('2026-12-15T06:00:00Z'), DateTime.utc(2026, 12, 15, 6));
      expect(awardsFromSetting(null), isNull);
      expect(awardsFromSetting('  '), isNull);
    });

    test('anything else stops the server starting', () {
      for (final bad in ['15/12/2026', 'tomorrow', '2026-12', '20261215']) {
        expect(() => awardsFromSetting(bad), throwsFormatException, reason: bad);
      }
    });

    test('unset: no match counts, and nothing is read', () async {
      matches.save('m1', hatTrickDoc(), '2026-12-20T10:05:00Z');
      await projector(from: null).project('m1');
      expect(store.awards, isEmpty);
      expect(matches.views, contains('m1'), reason: 'the copies are stored as ever');
    });

    test('a match created before the date does not count, one on the day does', () async {
      matches.save('m1', hatTrickDoc(createdAt: '2026-12-14T18:29:59.000Z'), '2026-12-20T10:05:00Z');
      await projector().project('m1');
      expect(store.awards, isEmpty);
      matches.save('m2', hatTrickDoc(id: 'm2', createdAt: '2026-12-14T18:30:00.000Z'), '2026-12-20T10:05:00Z');
      await projector().project('m2');
      expect(store.awards.keys, ['m2-sixes-a1-i1-o0b2']);
    });
  });

  group('finding', () {
    test('a hat-trick becomes a pending award with what an admin needs to judge it', () async {
      store.claimed.add('a1');
      matches.save(
        'm1',
        hatTrickDoc(umpires: const [Umpire(name: 'Rahul Nair', uid: 'u9'), Umpire(name: 'Suresh P')]),
        '2026-12-20T10:05:00Z',
      );
      await projector().project('m1');
      expect(store.awards[id], {
        'v': awardVersion,
        'kind': 'sixes',
        'matchId': 'm1',
        'playerId': 'a1',
        'playerName': 'Asha',
        'teamName': 'Lions',
        'opponentName': 'Tigers',
        'innings': 1,
        'over': 1,
        'offBowlers': ['Dev'],
        'balls': [
          {'label': '6', 'kind': 'six', 'part': true},
          {'label': '6', 'kind': 'six', 'part': true},
          {'label': '6', 'kind': 'six', 'part': true},
        ],
        'ownerUid': 'u1',
        'ownerName': 'Aswin',
        'matchCreatedAt': '2026-12-20T10:00:00.000Z',
        'checks': {
          'finished': false,
          'oversPerInnings': 1,
          'playersPerSide': [2, 2],
          'umpires': ['Rahul Nair', 'Suresh P'],
          'listedUmpires': 1,
          'venue': null,
          'playerClaimed': true,
        },
        'sourceUpdateTime': '2026-12-20T10:05:00Z',
        'updatedAt': '2026-12-20T12:00:00.000Z',
        'withdrawn': false,
        'matchGone': false,
        'status': 'pending',
        'createdAt': '2026-12-20T12:00:00.000Z',
      });
      expect(logs.where((l) => l['message'] == 'award found'), hasLength(1));
    });

    test('two sixes are nothing yet', () async {
      matches.save('m1', hatTrickDoc(sixes: 2), '2026-12-20T10:05:00Z');
      await projector().project('m1');
      expect(store.awards, isEmpty);
    });

    test('a Super Over does not count', () async {
      matches.save('m1', hatTrickDoc(superOver: true), '2026-12-20T10:05:00Z');
      await projector().project('m1');
      expect(store.awards, isEmpty);
    });

    test('later balls update the facts and keep one award', () async {
      matches.save('m1', hatTrickDoc(), '2026-12-20T10:05:00Z');
      await projector().project('m1');
      matches.save('m1', hatTrickDoc(singles: 3), '2026-12-20T10:09:00Z');
      await projector().project('m1');
      expect(store.awards.keys, [id]);
      expect(store.awards[id]!['sourceUpdateTime'], '2026-12-20T10:09:00Z');
      expect((store.awards[id]!['checks']! as Json)['finished'], isFalse, reason: 'only the first innings is over');
      expect(store.awards[id]!['createdAt'], '2026-12-20T12:00:00.000Z', reason: 'created once');
    });

    test('the server never changes a review', () async {
      matches.save('m1', hatTrickDoc(), '2026-12-20T10:05:00Z');
      await projector().project('m1');
      store.review(id, {'status': 'approved', 'gift': 'A bat', 'reviewedBy': 'admin'});
      matches.save('m1', hatTrickDoc(singles: 1), '2026-12-20T10:09:00Z');
      await projector().project('m1');
      expect(store.awards[id]!['status'], 'approved');
      expect(store.awards[id]!['gift'], 'A bat');
      expect(store.awards[id]!['sourceUpdateTime'], '2026-12-20T10:09:00Z');
    });

    test('an older save arriving late leaves a newer award alone', () async {
      matches.save('m1', hatTrickDoc(singles: 2), '2026-12-20T10:09:00Z');
      await projector().project('m1');
      final before = Map.of(store.awards[id]!);
      // An Eventarc event for an older save, as if delivered late; the copy
      // is left alone too, but sync is asked directly here.
      final old = hatTrickDoc();
      final awards = Awards(store, from: awardsFromSetting('2026-12-15'));
      await awards.sync('m1', old, ScoringEngine.replay(
        MatchSetup.fromJson(old['setup']! as Json),
        [for (final e in old['events']! as List<Object?>) MatchEvent.fromJson(e! as Json)],
      ), sourceUpdateTime: '2026-12-20T10:05:00Z');
      expect(store.awards[id], before);
    });
  });

  group('taking back', () {
    test('an undo deletes an award nobody has reviewed', () async {
      matches.save('m1', hatTrickDoc(), '2026-12-20T10:05:00Z');
      await projector().project('m1');
      matches.save('m1', hatTrickDoc(sixes: 2), '2026-12-20T10:06:00Z');
      await projector().project('m1');
      expect(store.awards, isEmpty);
    });

    test('a reviewed award is marked withdrawn, and comes back with the six', () async {
      matches.save('m1', hatTrickDoc(), '2026-12-20T10:05:00Z');
      await projector().project('m1');
      store.review(id, {'status': 'rejected'});
      matches.save('m1', hatTrickDoc(sixes: 2), '2026-12-20T10:06:00Z');
      await projector().project('m1');
      expect(store.awards[id]!['withdrawn'], isTrue);
      expect(store.awards[id]!['status'], 'rejected');
      matches.save('m1', hatTrickDoc(), '2026-12-20T10:07:00Z');
      await projector().project('m1');
      expect(store.awards[id]!['withdrawn'], isFalse);
      expect(store.awards[id]!['status'], 'rejected', reason: 'still the admin\'s call');
    });

    test('an award reviewed between reading and deleting is kept', () async {
      matches.save('m1', hatTrickDoc(), '2026-12-20T10:05:00Z');
      await projector().project('m1');
      final seen = (await store.awardsOfMatch('m1')).single;
      store.review(id, {'status': 'approved'});
      await store.deleteAward(id, seenUpdateTime: seen.updateTime);
      expect(store.awards[id]!['status'], 'approved');
    });

    test('a deleted match removes unreviewed awards and marks reviewed ones', () async {
      matches.save('m1', hatTrickDoc(), '2026-12-20T10:05:00Z');
      matches.save('m2', hatTrickDoc(id: 'm2'), '2026-12-20T10:05:00Z');
      await projector().project('m1');
      await projector().project('m2');
      store.review('m2-sixes-a1-i1-o0b2', {'status': 'approved'});
      matches.matches
        ..remove('m1')
        ..remove('m2');
      await projector().project('m1');
      await projector().project('m2');
      expect(store.awards.keys, ['m2-sixes-a1-i1-o0b2']);
      expect(store.awards['m2-sixes-a1-i1-o0b2']!['matchGone'], isTrue);
      expect(store.awards['m2-sixes-a1-i1-o0b2']!['withdrawn'], isTrue);
    });
  });

  group('history', () {
    test('found once; a reviewed one taken back and restored is told each time', () async {
      matches.save('m1', hatTrickDoc(), '2026-12-20T10:05:00Z');
      await projector().project('m1');
      matches.save('m1', hatTrickDoc(singles: 1), '2026-12-20T10:06:00Z');
      await projector().project('m1');
      expect(store.history[id]!.map((e) => e['action']), ['found'], reason: 'a later ball is not news');
      store.review(id, {'status': 'approved'});
      matches.save('m1', hatTrickDoc(sixes: 2), '2026-12-20T10:07:00Z');
      await projector().project('m1');
      matches.save('m1', hatTrickDoc(sixes: 2, singles: 1), '2026-12-20T10:08:00Z');
      await projector().project('m1');
      matches.save('m1', hatTrickDoc(), '2026-12-20T10:09:00Z');
      await projector().project('m1');
      expect(store.history[id]!.map((e) => e['action']), ['found', 'withdrawn', 'restored']);
      expect(store.history[id]!.first['at'], '2026-12-20T12:00:00.000Z');
    });

    test('a deleted match is told on a reviewed award', () async {
      matches.save('m1', hatTrickDoc(), '2026-12-20T10:05:00Z');
      await projector().project('m1');
      store.review(id, {'status': 'approved'});
      matches.matches.remove('m1');
      await projector().project('m1');
      expect(store.history[id]!.map((e) => e['action']), ['found', 'matchDeleted']);
    });
  });

  test('the ball row runs from the first six to the third, the others unmarked', () async {
    // Asha: 6, wide, 6, 6. The wide sits between and is not part of it.
    final doc = hatTrickDoc(sixes: 0);
    final setup = MatchSetup.fromJson(doc['setup']! as Json);
    final at = DateTime.utc(2026, 12, 20);
    final events = [
      for (final e in doc['events']! as List<Object?>) MatchEvent.fromJson(e! as Json),
      BallBowled(id: 'x1', at: at, runsOffBat: 6, boundary: true),
      BallBowled(id: 'x2', at: at, extra: ExtraType.wide),
      BallBowled(id: 'x3', at: at, runsOffBat: 6, boundary: true),
      BallBowled(id: 'x4', at: at, runsOffBat: 6, boundary: true),
    ];
    final state = ScoringEngine.replay(setup, events);
    await Awards(store, from: awardsFromSetting('2026-12-15'))
        .sync('m1', doc, state, sourceUpdateTime: '2026-12-20T10:05:00Z');
    final balls = store.awards.values.single['balls']! as List<Object?>;
    expect([for (final b in balls) ((b! as Json)['label'], (b as Json)['part'])], [
      ('6', true),
      ('Wd', false),
      ('6', true),
      ('6', true),
    ]);
  });

  test('a rebuild finds hat-tricks in matches already published', () async {
    matches.save('m1', hatTrickDoc(), '2026-12-20T10:05:00Z');
    final p = projector();
    await p.projectRead((await matches.listMatches()).matches.single);
    expect(store.awards.keys, [id]);
  });
}
