import 'package:bnp_scorer/app.dart';
import 'package:bnp_scorer/data/accounts.dart';
import 'package:bnp_scorer/data/app_settings.dart';
import 'package:bnp_scorer/data/cloud_matches.dart';
import 'package:bnp_scorer/data/demo_data.dart';
import 'package:bnp_scorer/data/match_record.dart';
import 'package:bnp_scorer/screens/matches_tab.dart';
import 'package:bnp_scorer/screens/watch_match_screen.dart';
import 'package:bnp_scorer/state/providers.dart';
import 'package:bnp_scorer/theme/app_theme.dart';
import 'package:bnp_scorer/widgets/match_card.dart';
import 'package:bnp_scorer/widgets/score_header.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

const _settle = Duration(milliseconds: 400);
const _asha = Scorer(uid: 'u1', name: 'Asha Scorer');
final _at = DateTime.utc(2026, 11, 17, 10);

/// A published match: openers, a bowler, then [balls] off the bat, last
/// saved just now unless [savedAgo] says how long ago.
MatchRecord _match(List<int> balls, {String id = 'pub1', Duration savedAgo = Duration.zero}) {
  final record = sampleRecord(id: id, events: [
    OpenersSelected(id: 'o', at: _at, strikerId: 'a1', nonStrikerId: 'a2'),
    BowlerChanged(id: 'b', at: _at, bowlerId: 'b1'),
    for (final (i, runs) in balls.indexed)
      BallBowled(id: 'r$i', at: _at, runsOffBat: runs, boundary: runs == 4 || runs == 6),
  ]);
  return MatchRecord(
    setup: record.setup,
    events: record.events,
    createdAt: _at,
    updatedAt: DateTime.now().subtract(savedAgo),
    publishedBy: 'u1',
  );
}

class _BrokenCloud extends FakeCloudMatches {
  @override
  Stream<List<PublishedCard>> recentCards({int limit = 30}) => Stream.error(StateError('offline'));
}

void main() {
  setUpAll(() => AppFonts.useGoogleFonts = false);

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.pump(_settle);
    }
  }

  /// The whole app at 360 dp, with or without the cloud.
  Future<void> pumpApp(WidgetTester tester, {CloudMatches? cloud, InMemoryMatchRepository? local}) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appSettingsProvider.overrideWithValue(AppSettings(prefs)),
        matchRepositoryProvider.overrideWithValue(local ?? InMemoryMatchRepository()),
        teamRepositoryProvider.overrideWithValue(InMemoryTeamRepository()),
        tournamentRepositoryProvider.overrideWithValue(InMemoryTournamentRepository()),
        if (cloud != null) ...[
          cloudMatchesProvider.overrideWithValue(cloud),
          accountsProvider.overrideWithValue(FakeAccounts()),
        ],
      ],
      child: const BnpScorerApp(),
    ));
    await settle(tester);
  }

  Future<void> showEveryone(WidgetTester tester) async {
    await tester.tap(find.text('Everyone'));
    await settle(tester);
  }

  bool everyoneChosen(WidgetTester tester) =>
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Everyone')).selected;

  group('opening Matches', () {
    testWidgets('with no live match of your own, it opens on everyone\'s matches', (tester) async {
      final local = InMemoryMatchRepository();
      await local.save(_match([1, 2, 3], id: 'old', savedAgo: const Duration(days: 3)));
      await pumpApp(tester, cloud: FakeCloudMatches(), local: local);
      expect(everyoneChosen(tester), isTrue);
      expect(find.textContaining('No public matches yet.'), findsOneWidget);
    });

    testWidgets('while you are scoring a live match, it opens on your matches', (tester) async {
      final local = InMemoryMatchRepository();
      await local.save(_match([1, 2, 3], id: 'mine'));
      await pumpApp(tester, cloud: FakeCloudMatches(), local: local);
      expect(everyoneChosen(tester), isFalse);
      expect(find.byType(MatchCard), findsOneWidget);
    });

    testWidgets('a choice the scorer makes stays', (tester) async {
      await pumpApp(tester, cloud: FakeCloudMatches());
      await tester.tap(find.text('My matches'));
      await settle(tester);
      expect(everyoneChosen(tester), isFalse);
    });
  });

  test("everyone's live matches come first, newest first within each group", () {
    final now = DateTime.now();
    final demo = demoMatches(now).first; // a finished match
    final finished = MatchRecord(setup: demo.setup, events: demo.events, createdAt: now, updatedAt: now);
    final stopped = _match([2], id: 'stopped', savedAgo: const Duration(hours: 7));
    final live = _match([4], id: 'live', savedAgo: const Duration(minutes: 5));
    PublishedCard card(MatchRecord r) => serverCardOf(PublishedMatch(record: r, ownerUid: 'u1', ownerName: 'Asha'))!;
    final ordered = liveFirst([card(finished), card(stopped), card(live)], now);
    expect(ordered.map((m) => m.id), ['live', finished.id, 'stopped']);
  });

  group("the server's card of a match", () {
    PublishedMatch published(MatchRecord r) => PublishedMatch(record: r, ownerUid: 'u1', ownerName: 'Asha');

    /// Compares the two ways of drawing [record]'s card. False when its
    /// log does not replay (the server stores no card then).
    bool sameCard(MatchRecord record, String at) {
      final MatchState state;
      try {
        state = ScoringEngine.replay(record.setup, record.events);
      } on Object {
        return false;
      }
      final mine = MatchCardData.of((record: record, state: state));
      final theirs = MatchCardData.ofCard(serverCardOf(published(record))!);
      expect(theirs.teams, mine.teams, reason: at);
      expect(theirs.scores, mine.scores, reason: at);
      expect(theirs.status, mine.status, reason: at);
      expect(theirs.finished, mine.finished, reason: at);
      expect(theirs.winnerId, mine.winnerId, reason: at);
      expect(theirs.battingId, mine.battingId, reason: at);
      expect(theirs.progress, mine.progress, reason: at);
      expect([theirs.overs, theirs.venue], [mine.overs, mine.venue], reason: at);
      expect(theirs.date.isAtSameMomentAs(mine.date), isTrue, reason: at);
      return true;
    }

    MatchRecord upTo(MatchRecord match, int n, {List<MatchEvent> then = const []}) => MatchRecord(
          setup: match.setup,
          events: [...match.events.sublist(0, n), ...then],
          createdAt: match.createdAt,
          updatedAt: DateTime.now(),
        );

    test('draws the same match card as the match replayed on the phone, after every ball', () {
      var compared = 0;
      for (final match in demoMatches(DateTime.now())) {
        for (var n = 0; n <= match.events.length; n++) {
          if (sameCard(upTo(match, n), '${match.id} after $n events')) compared++;
        }
      }
      expect(compared, greaterThan(300), reason: 'whole matches, ball by ball');
    });

    test('and for cup matches, Super Overs among them, and a match abandoned part way', () async {
      final now = DateTime.now();
      final repo = InMemoryMatchRepository();
      await seedDemoMatches(repo, now: now);
      final tournaments = InMemoryTournamentRepository();
      await seedDemoTournaments(tournaments, now: now);
      final matches = await repo.loadAll();
      expect(matches.any((m) => m.setup.rules.superOver), isTrue, reason: 'the demo has a Super Over');
      var compared = 0;
      for (final match in matches) {
        // Every fifth step, and always the finished match.
        for (var n = 0; n <= match.events.length; n += 5) {
          if (sameCard(upTo(match, n), '${match.id} after $n events')) compared++;
        }
        if (sameCard(match, '${match.id} finished')) compared++;
      }
      expect(compared, greaterThan(500));
      final first = matches.first;
      for (final n in [0, 3, first.events.length ~/ 2]) {
        final abandoned = upTo(first, n, then: [MatchAbandoned(id: 'x', at: now, reason: 'Rain')]);
        expect(sameCard(abandoned, 'abandoned after $n events'), isTrue);
      }
    });

    test('is read as stored, and judged live by when the cloud last saved it', () {
      final card = parsePublishedCard({
        'v': 1,
        'id': 'm1',
        'teams': [
          {'id': 'a', 'name': 'Lions', 'logoUrl': null},
          {'id': 'b', 'name': 'Tigers', 'logoUrl': 'https://x/y.img'},
        ],
        'venue': 'Main Ground',
        'oversPerInnings': 10,
        'ballsPerOver': 6,
        'superOver': false,
        'stage': 'live',
        'status': 'Lions 34/1 (4.2 ov)',
        'innings': [
          {'number': 1, 'battingTeamId': 'a', 'team': 'Lions', 'runs': 34, 'wickets': 1, 'overs': '4.2', 'score': '34/1'},
        ],
        'result': null,
        'ownerUid': 'u1',
        'ownerName': 'Asha',
        'createdAt': '2026-12-02T10:00:00.000Z',
        'updatedAt': '2026-12-02T10:20:00.000Z',
        'sourceUpdateTime': '2026-12-02T10:21:30.123456Z',
      });
      expect([card.id, card.teams.last.logoUrl, card.venue, card.ownerName], ['m1', 'https://x/y.img', 'Main Ground', 'Asha']);
      expect(card.finished, isFalse);
      expect(card.lastSaved, DateTime.utc(2026, 12, 2, 10, 21, 30, 123, 456));
      final data = MatchCardData.ofCard(card);
      expect(data.scores, {'a': (score: '34/1', overs: '4.2')});
      expect(data.battingId, 'a');
      expect(data.progress, closeTo(26 / 60, 1e-9));
    });

    test('one stored without the save time falls back to the phone\'s; a newer format is refused', () {
      final base = {
        'id': 'm1',
        'teams': [
          {'id': 'a', 'name': 'Lions'},
          {'id': 'b', 'name': 'Tigers'},
        ],
        'oversPerInnings': 10,
        'stage': 'starting',
        'status': 'Yet to start',
        'innings': <Object?>[],
        'createdAt': '2026-12-02T10:00:00.000Z',
        'updatedAt': '2026-12-02T10:20:00.000Z',
      };
      final card = parsePublishedCard(base);
      expect(card.lastSaved, DateTime.utc(2026, 12, 2, 10, 20));
      expect([card.ballsPerOver, card.ownerName, card.winnerTeamId], [6, 'A scorer', null]);
      expect(MatchCardData.ofCard(card).scores, isEmpty);
      expect(() => parsePublishedCard({...base, 'v': 99}), throwsFormatException);
      expect(() => parsePublishedCard({...base, 'stage': 'paused'}), throwsArgumentError);
    });
  });

  test('openOnEveryone looks only for a live match on this phone', () {
    final now = DateTime.now();
    MatchSummary mine(MatchRecord r) => (record: r, state: ScoringEngine.replay(r.setup, r.events));
    expect(openOnEveryone(const [], now), isTrue);
    expect(openOnEveryone([mine(_match([1], savedAgo: const Duration(hours: 7)))], now), isTrue, reason: 'stopped');
    expect(openOnEveryone([mine(_match([1]))], now), isFalse);
  });

  testWidgets('a build without the cloud has no Everyone switch', (tester) async {
    await pumpApp(tester);
    expect(find.text('Everyone'), findsNothing);
    expect(find.text('My matches'), findsNothing);
  });

  testWidgets('with no matches of your own, Everyone is still there and says what to do', (tester) async {
    await pumpApp(tester, cloud: FakeCloudMatches());
    expect(find.text('My matches'), findsOneWidget);
    expect(find.textContaining('No public matches yet.'), findsOneWidget, reason: 'it opens on Everyone');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a lost connection is explained', (tester) async {
    await pumpApp(tester, cloud: _BrokenCloud());
    await showEveryone(tester);
    expect(find.text('Could not load public matches. Check your connection and try again.'), findsOneWidget);
  });

  testWidgets('published matches show who scores them, and cannot be deleted here', (tester) async {
    final cloud = FakeCloudMatches();
    await cloud.publish(_match([4]), _asha);
    await pumpApp(tester, cloud: cloud);
    await showEveryone(tester);

    expect(find.text('Scored by Asha Scorer'), findsOneWidget);
    expect(find.text('Live and recent'), findsOneWidget);
    final scorer = tester.getRect(find.text('Scored by Asha Scorer'));
    expect(scorer.right, lessThanOrEqualTo(360));

    // Holding a public card offers no delete; letting go simply opens it.
    await tester.longPress(find.text('Scored by Asha Scorer'));
    await settle(tester);
    expect(find.text('Delete this match?'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('watching a match is read-only and follows every ball', (tester) async {
    final cloud = FakeCloudMatches();
    await cloud.publish(_match([4]), _asha);
    await pumpApp(tester, cloud: cloud);
    await showEveryone(tester);
    await tester.tap(find.text('Scored by Asha Scorer'));
    await settle(tester);

    expect(find.byType(WatchMatchScreen), findsOneWidget);
    expect(find.text('4s 1 · 6s 0 · SR 400.0'), findsOneWidget);
    expect(find.textContaining('Scored by Asha Scorer. Updates as each ball'), findsOneWidget);
    expect(find.text('OUT'), findsNothing, reason: 'no score pad');
    expect(find.byTooltip('Undo last action'), findsNothing);
    expect(find.byTooltip('Share'), findsOneWidget);

    // A watcher can pass the match on as a link to its page.
    await tester.tap(find.byTooltip('Share'));
    await settle(tester);
    expect(find.text('Share a link to the match'), findsOneWidget);
    await tester.tapAt(const Offset(180, 40));
    await settle(tester);

    // The scorer hits a six.
    await cloud.publish(_match([4, 6]), _asha);
    await settle(tester);
    expect(find.text('4s 1 · 6s 1 · SR 500.0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a match nobody has scored for hours says STOPPED, not LIVE', (tester) async {
    final cloud = FakeCloudMatches();
    await cloud.publish(_match([4], id: 'old', savedAgo: const Duration(hours: 7)), _asha);
    await cloud.publish(_match([6], id: 'new', savedAgo: const Duration(hours: 5)), const Scorer(uid: 'u2', name: 'Bala'));
    await pumpApp(tester, cloud: cloud);
    await showEveryone(tester);

    final oldCard = find.ancestor(of: find.text('Scored by Asha Scorer'), matching: find.byType(MatchCard));
    final newCard = find.ancestor(of: find.text('Scored by Bala'), matching: find.byType(MatchCard));
    expect(find.descendant(of: oldCard, matching: find.text('STOPPED')), findsOneWidget);
    expect(find.descendant(of: oldCard, matching: find.text('LIVE')), findsNothing);
    expect(find.descendant(of: newCard, matching: find.text('LIVE')), findsOneWidget);
    expect(find.descendant(of: newCard, matching: find.text('STOPPED')), findsNothing);
    final tag = tester.getSize(find.byType(StatusTag));
    expect(tag.width, lessThan(120), reason: 'a small tag, not a bar across the card');
    expect(tag.height, lessThan(32));

    // Watching it says so too, and why.
    await tester.tap(find.text('Scored by Asha Scorer'));
    await settle(tester);
    expect(find.byType(WatchMatchScreen), findsOneWidget);
    final header = find.byType(ScoreHeader);
    expect(find.descendant(of: header, matching: find.text('STOPPED')), findsOneWidget);
    expect(find.descendant(of: header, matching: find.text('LIVE')), findsNothing);
    expect(find.textContaining('No ball for some hours'), findsOneWidget);

    // The scorer comes back and bowls: live again.
    await cloud.publish(_match([4, 1], id: 'old'), _asha);
    await settle(tester);
    expect(find.descendant(of: header, matching: find.text('LIVE')), findsOneWidget);
    expect(find.descendant(of: header, matching: find.text('STOPPED')), findsNothing);
    expect(find.textContaining('Updates as each ball'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a match unpublished while watching says so', (tester) async {
    final cloud = FakeCloudMatches();
    await cloud.publish(_match([1]), _asha);
    await pumpApp(tester, cloud: cloud);
    await showEveryone(tester);
    await tester.tap(find.text('Scored by Asha Scorer'));
    await settle(tester);

    await cloud.unpublish('pub1');
    await settle(tester);
    expect(find.text(WatchMatchScreen.goneMessage), findsOneWidget);
  });

  group('WatchMatchScreen on its own', () {
    Future<void> pumpWatch(WidgetTester tester, FakeCloudMatches cloud) async {
      tester.view
        ..physicalSize = const Size(1080, 2400)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [cloudMatchesProvider.overrideWithValue(cloud)],
        child: MaterialApp(theme: AppTheme.dark(), home: const WatchMatchScreen(matchId: 'pub1')),
      ));
      await settle(tester);
    }

    testWidgets('a match this app cannot read gets a clear message', (tester) async {
      final cloud = FakeCloudMatches();
      await cloud.publish(_match([1]), _asha);
      cloud.unreadable.add('pub1');
      await pumpWatch(tester, cloud);
      expect(find.text(WatchMatchScreen.unreadableMessage), findsOneWidget);
    });

    testWidgets('a log that does not replay is not shown as a scorecard', (tester) async {
      final cloud = FakeCloudMatches();
      final good = _match([1]);
      // A ball before any openers: the engine refuses it.
      final broken = MatchRecord(
        setup: good.setup,
        events: [BallBowled(id: 'x', at: _at, runsOffBat: 1)],
        createdAt: _at,
        updatedAt: _at,
        publishedBy: 'u1',
      );
      await cloud.publish(broken, _asha);
      await pumpWatch(tester, cloud);
      expect(find.text(WatchMatchScreen.unreadableMessage), findsOneWidget);
    });

    testWidgets('a finished match opens on its result', (tester) async {
      final cloud = FakeCloudMatches();
      await cloud.publish(_match([4]), _asha);
      final record = cloud.published['pub1']!;
      await cloud.publish(
        record.withEvents([...record.events, MatchAbandoned(id: 'end', at: _at, reason: 'Rain')]),
        _asha,
      );
      await pumpWatch(tester, cloud);
      expect(find.text('Result'), findsOneWidget);
      expect(find.text('Live'), findsNothing);
    });
  });

  group('parsePublishedMatch', () {
    test('reads a document back into the match and its scorer', () {
      final record = _match([4]);
      final parsed = parsePublishedMatch({...record.toJson(), 'ownerUid': 'u1', 'ownerName': 'Asha Scorer', 'schema': 1});
      expect(parsed.ownerName, 'Asha Scorer');
      expect(parsed.record.events, hasLength(3));
      expect(parsed.record.publishedBy, 'u1');
    });

    test('refuses a newer format instead of showing it wrongly', () {
      final record = _match([4]);
      expect(
        () => parsePublishedMatch({...record.toJson(), 'ownerUid': 'u1', 'schema': FirestoreCloudMatches.schema + 1}),
        throwsFormatException,
      );
    });
  });
}
