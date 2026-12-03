import 'dart:async';
import 'dart:convert';

import 'package:bnp_api/cups.dart';
import 'package:bnp_api/projector.dart';
import 'package:bnp_api/server.dart';
import 'package:bnp_api/store.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:match_view/match_view.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late FakeMatchStore matches;
  late FakeCupStore store;
  late CupProjector cups;
  late Projector projector;
  late List<Map<String, Object?>> logs;
  late Tournament cup;

  setUp(() {
    matches = FakeMatchStore();
    store = FakeCupStore(matches);
    logs = [];
    cups = CupProjector(store, now: () => DateTime.utc(2026, 12, 3, 12), log: logs.add);
    projector = Projector(matches, cups: cups, now: () => DateTime.utc(2026, 12, 3, 12));
    cup = cupOf();
  });

  /// The organiser's phone saves the cup.
  void saveCup() => store.cups[cup.id] = cupDoc(cup);

  /// The scorer's phone saves [fixture]'s match, started if it was not, and
  /// the trigger for that save runs.
  Future<void> play(Fixture fixture, {int first = 4, int second = 1, int? balls}) async {
    if (fixture.matchId == null) {
      cup = cup.withMatch(fixture.id, cupMatchId(fixture));
      saveCup();
    }
    store.saveMatch(cupMatchId(fixture), cupMatchDoc(cup, fixture, first: first, second: second, balls: balls));
    await projector.project(cupMatchId(fixture));
  }

  /// What the phone works out from what is saved now.
  TournamentProgress truth() => progressOf(cup, {
        for (final match in matches.matches.values)
          match.id: ScoringEngine.replay(
            MatchSetup.fromJson(match.data['setup']! as Json),
            [for (final e in match.data['events']! as List<Object?>) MatchEvent.fromJson(e! as Json)],
          ),
      });

  /// The stored view without what the server adds.
  Json stored() => {...store.views[cup.id]!}
    ..remove('ownerUid')
    ..remove('ownerName')
    ..remove('sourceReadTime')
    ..remove('projectedAt');

  void expectInStep() => expect(jsonEncode(stored()), jsonEncode(tournamentView(truth())));

  group('the copies of a tournament', () {
    test('are its card and view as the phone works them out, with who organises it', () async {
      saveCup();
      expect(await cups.project('cup'), Outcome.stored);
      expectInStep();
      final card = store.cards['cup']!;
      expect([card['name'], card['stage'], card['ownerUid'], card['ownerName']], ['Night Cup', 'upcoming', 'u1', 'Asha']);
      expect(card['sourceReadTime'], store.views['cup']!['sourceReadTime']);
      expect(card['projectedAt'], '2026-12-03T12:00:00.000Z');
      expect(card['matchStates'], isEmpty);
      expect(logs.single['message'], 'cup stored');
    });

    test('never carry payments, even if a tournament were saved with them', () {
      final copies = cupCopiesOf(
        CupSnapshot(cup: {...cupDoc(cup), 'paid': {'a': 500}}, matches: const {}, readTime: '2026-12-03T00:00:00Z'),
        now: DateTime.utc(2026, 12, 3),
      );
      expect(jsonEncode([copies.card, copies.view]), isNot(contains('paid')));
    });

    test('a match that cannot be read counts as not played, and is named', () async {
      final fixture = cup.fixtures.first;
      cup = cup.withMatch(fixture.id, cupMatchId(fixture));
      saveCup();
      store.saveMatch(cupMatchId(fixture), {...cupMatchDoc(cup, fixture), 'schema': 99});
      expect(await cups.project('cup'), Outcome.stored);
      final view = store.views['cup']!;
      expect((view['fixtures']! as List<Object?>).cast<Json>().first['match'], isNull);
      expect(view['finished'], 0);
      expect(logs.map((l) => l['message']), contains('cup match unreadable'));
    });

    test('a tournament from a newer app is left alone, its last copy kept', () async {
      saveCup();
      await cups.project('cup');
      final before = jsonEncode(store.views['cup']);
      store.cups['cup'] = cupDoc(cup, schema: 2);
      expect(await cups.project('cup'), Outcome.unreadable);
      expect(jsonEncode(store.views['cup']), before);
    });

    test('go when the tournament is deleted', () async {
      saveCup();
      await cups.project('cup');
      store.cups.remove('cup');
      expect(await cups.project('cup'), Outcome.removed);
      expect([store.cards, store.views], [isEmpty, isEmpty]);
    });
  });

  group('kept in step as matches are played', () {
    test('a match starting, ending, a ball undone and a match deleted each show', () async {
      saveCup();
      await cups.project('cup');
      final league = cup.fixtures.toList();

      await play(league[0], balls: 2);
      expectInStep();
      expect(store.cards['cup']!['stage'], 'underway');
      expect(store.cards['cup']!['matchStates'], {cupMatchId(league[0]): liveMatchState});

      await play(cup.fixtures.first);
      expectInStep();
      expect(store.cards['cup']!['finished'], 1);
      expect((store.cards['cup']!['matchStates']! as Json)[cupMatchId(league[0])], startsWith('2026-12-03T'));

      // The winning ball undone: in play again.
      await play(cup.fixtures.first, balls: 7);
      expectInStep();
      expect(store.cards['cup']!['finished'], 0);

      await play(cup.fixtures.first);
      await play(league[1]);
      await play(league[2]);
      expectInStep();
      expect(truth().nextRound, hasLength(1), reason: 'the final is known');

      matches.matches.remove(cupMatchId(league[1]));
      await projector.project(cupMatchId(league[1]));
      expectInStep();
      expect(store.cards['cup']!['finished'], 2);
    });

    test('the balls of a match in play do not rebuild it; only the start and the end do', () async {
      saveCup();
      await cups.project('cup');
      final fixture = cup.fixtures.first;
      await play(fixture, balls: 1);
      final afterStart = store.writes;
      for (var balls = 2; balls <= 7; balls++) {
        await play(cup.fixtures.first, balls: balls);
      }
      expect(store.writes, afterStart);
      await play(cup.fixtures.first);
      expect(store.writes, afterStart + 1);
      expectInStep();
    });

    test('the same event sent again changes nothing', () async {
      saveCup();
      await play(cup.fixtures.first);
      final writes = store.writes;
      await projector.project(cupMatchId(cup.fixtures.first));
      await projector.project(cupMatchId(cup.fixtures.first));
      expect(store.writes, writes);
      expectInStep();
    });

    test('a tournament with no copy yet gets one from its match', () async {
      final fixture = cup.fixtures.first;
      cup = cup.withMatch(fixture.id, cupMatchId(fixture));
      saveCup();
      store.saveMatch(cupMatchId(fixture), cupMatchDoc(cup, fixture, balls: 3));
      await projector.project(cupMatchId(fixture));
      expectInStep();
    });

    test('a match in no tournament touches none', () async {
      saveCup();
      matches.save('m1', matchDoc(finished: true), '2026-12-03T10:00:00Z');
      expect(await projector.project('m1'), Outcome.stored);
      expect(store.views, isEmpty);
    });
  });

  group('runs that cross', () {
    test('a slow run that read before a result never replaces the copy made after it', () async {
      saveCup();
      await cups.project('cup');
      final hold = Completer<void>();
      store.hold = hold;
      final slow = cups.project('cup'); // Reads now: nothing played.
      await pumpEventQueue();
      await play(cup.fixtures.first); // A result, stored by its own run.
      expect(store.cards['cup']!['finished'], 1);
      hold.complete();
      expect(await slow, Outcome.alreadyNewer);
      expectInStep();
    });

    test('a rival write between reading and writing is tried again from the top', () async {
      saveCup();
      store.rivals.add(() => store.rivalCopy('cup'));
      expect(await cups.project('cup'), Outcome.stored);
      expectInStep();
      expect(store.views['cup']!.containsKey('rival'), isFalse);
    });

    test('rivals that never stop leave it for the event to be sent again', () async {
      saveCup();
      store.rivals.addAll([for (var i = 0; i < 4; i++) () => store.rivalCopy('cup')]);
      await expectLater(cups.project('cup'), throwsA(isA<CopyChanged>()));
    });

    test('a tournament deleted while its copy was being made leaves no copy', () async {
      saveCup();
      store.rivals.add(() => store.cups.remove('cup'));
      expect(await cups.project('cup'), Outcome.removed);
      expect([store.cards, store.views], [isEmpty, isEmpty]);
    });
  });

  group('the service', () {
    late Handler handler;

    Future<(int, Json)> send(String path, {Map<String, String>? headers}) async {
      final response = await handler(Request('POST', Uri.parse('http://server$path'), headers: headers));
      return (response.statusCode, jsonDecode(await response.readAsString()) as Json);
    }

    /// The status and body of [send] as a list, which compares deeply.
    Future<List<Object?>> sent(String path, {Map<String, String>? headers}) async {
      final (status, body) = await send(path, headers: headers);
      return [status, body];
    }

    setUp(() => handler = projectorHandler(projector, matches, cups: cups, cupStore: store));

    test('only a tournament document names a tournament', () {
      expect(cupIdOf('tournaments/abc'), 'abc');
      expect(cupIdOf('documents/tournaments/abc'), 'abc');
      expect(cupIdOf('matches/abc'), isNull);
      expect(cupIdOf('tournaments/abc/notes/n1'), isNull);
      expect(cupIdOf(null), isNull);
    });

    test('a Firestore event stores the tournament it names, and removes a deleted one', () async {
      saveCup();
      expect(await sent('/', headers: {'ce-document': 'tournaments/cup'}), [200, {'outcome': 'stored'}]);
      expectInStep();
      store.cups.clear();
      expect(await sent('/', headers: {'ce-subject': 'documents/tournaments/cup'}), [200, {'outcome': 'removed'}]);
      expect(store.views, isEmpty);
    });

    test('a rebuild stores every tournament again, a page at a time', () async {
      for (var n = 0; n < 51; n++) {
        store.cups['cup$n'] = cupDoc(cupOf(id: 'cup$n'));
      }
      final (status, first) = await send('/rebuild-cups');
      expect([status, first['stored'], first['nextPageToken']], [200, 50, '50']);
      final (_, rest) = await send('/rebuild-cups?pageToken=50');
      expect([rest['stored'], rest['nextPageToken']], [1, null]);
      expect(store.views, hasLength(51));
    });

    test('without tournaments set up, their events are ignored', () async {
      handler = projectorHandler(Projector(matches), matches);
      expect(await sent('/', headers: {'ce-document': 'tournaments/cup'}), [200, {'ignored': true}]);
      expect((await send('/rebuild-cups')).$1, 404);
    });
  });
}
