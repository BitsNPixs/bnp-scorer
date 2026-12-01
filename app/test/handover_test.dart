import 'dart:convert';
import 'dart:math';

import 'package:bnp_scorer/data/accounts.dart';
import 'package:bnp_scorer/data/app_settings.dart';
import 'package:bnp_scorer/data/match_handover.dart';
import 'package:bnp_scorer/data/match_record.dart';
import 'package:bnp_scorer/screens/home_screen.dart';
import 'package:bnp_scorer/screens/scoring_screen.dart';
import 'package:bnp_scorer/screens/watch_match_screen.dart';
import 'package:bnp_scorer/state/providers.dart';
import 'package:bnp_scorer/theme/app_theme.dart';
import 'package:bnp_scorer/widgets/handover_sheets.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

const _settle = Duration(milliseconds: 400);
const _asha = Scorer(uid: 'u1', name: 'Asha Scorer');
const _bilal = Scorer(uid: 'u2', name: 'Bilal Scorer');

MatchRecord _publishedBy(String? uid, {String id = 'm1'}) {
  final r = sampleRecord(id: id);
  return MatchRecord(setup: r.setup, events: r.events, createdAt: r.createdAt, updatedAt: r.updatedAt, publishedBy: uid);
}

void main() {
  setUpAll(() => AppFonts.useGoogleFonts = false);

  group('codes', () {
    test('are 8 characters that cannot be misread, different each time', () {
      final random = Random(7);
      final codes = {for (var i = 0; i < 50; i++) newHandoverCode(random)};
      expect(codes, hasLength(50));
      for (final code in codes) {
        expect(code, matches(RegExp(r'^[A-HJ-NP-Z2-9]{8}$')));
      }
    });

    test('are read forgivingly and shown in two halves', () {
      expect(normalizeHandoverCode(' abcd-ef23 '), 'ABCDEF23');
      expect(normalizeHandoverCode('ABCD EF23'), 'ABCDEF23');
      expect(normalizeHandoverCode('ABCDEF2'), isNull, reason: 'too short');
      expect(normalizeHandoverCode('ABCDEF20'), isNull, reason: '0 is never in a code');
      expect(handoverCodeText('ABCDEF23'), 'ABCD-EF23');
    });

    test('a handed-over copy keeps who took it, stops publishing, and survives storage', () {
      final handed = _publishedBy('u1').handedOver('Bilal Scorer');
      expect(handed.publishedBy, isNull, reason: 'never published from this phone again');
      final back = MatchRecord.fromJson(jsonDecode(jsonEncode(handed.toJson())) as Map<String, Object?>);
      expect(back.handedOverTo, 'Bilal Scorer');
      expect(back.withEvents(const []).handedOverTo, 'Bilal Scorer');
      expect(sampleRecord().toJson().containsKey('handedOverTo'), isFalse, reason: 'old records read the same');
    });

    test('the message says where to enter the code', () {
      expect(handoverMessage(sampleRecord(), 'ABCDEF23'), contains('+ › Take over a match, and enter ABCD-EF23'));
      expect(handoverMatchLine(sampleRecord()), 'Ammapet Kings v Bazaar Strikers');
    });
  });

  group('on screen', () {
    late InMemoryMatchRepository repo;
    late FakeCloudMatches cloud;
    late FakeMatchHandovers handovers;
    late TextShares shares;

    setUp(() {
      repo = InMemoryMatchRepository();
      cloud = FakeCloudMatches();
      handovers = FakeMatchHandovers(cloud);
      shares = TextShares();
    });

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(_settle);
      }
    }

    Future<void> pump(WidgetTester tester, Widget home, {required Scorer me, bool withHandovers = true}) async {
      tester.view
        ..physicalSize = const Size(1080, 6000)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appSettingsProvider.overrideWithValue(AppSettings(prefs)),
          matchRepositoryProvider.overrideWithValue(repo),
          teamRepositoryProvider.overrideWithValue(InMemoryTeamRepository()),
          tournamentRepositoryProvider.overrideWithValue(InMemoryTournamentRepository()),
          scheduleRepositoryProvider.overrideWithValue(InMemoryScheduleRepository()),
          accountsProvider.overrideWithValue(FakeAccounts(signedIn: me)),
          cloudMatchesProvider.overrideWithValue(cloud),
          if (withHandovers) matchHandoversProvider.overrideWithValue(handovers),
          deviceFilesProvider.overrideWithValue(shares),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: home),
      ));
      await settle(tester);
    }

    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Show menu'));
      await settle(tester);
    }

    testWidgets('the scorer hands over: a code, then this phone follows the match', (tester) async {
      await repo.save(_publishedBy('u1'));
      await pump(tester, const ScoringScreen(matchId: 'm1'), me: _asha);
      await openMenu(tester);
      await tester.tap(find.text('Hand over to another scorer'));
      await settle(tester);

      expect(cloud.published, contains('m1'), reason: 'every ball is sent before the offer');
      final code = handovers.offers.keys.single;
      expect(find.byKey(const ValueKey('handover-code')), findsOneWidget);
      expect(find.text(handoverCodeText(code)), findsOneWidget);
      expect(find.text('Waiting for them to take over. Keep this open.'), findsOneWidget);
      await tester.tap(find.text('Send the code'));
      await settle(tester);
      expect(shares.text, contains(handoverCodeText(code)));

      // Bilal enters the code on his phone.
      final found = await handovers.look(code);
      await handovers.take(found.handover, _bilal);
      await settle(tester);

      expect(find.text('Handed over to Bilal Scorer. This phone now follows the match.'), findsOneWidget);
      final mine = repo.records['m1']!;
      expect(mine.handedOverTo, 'Bilal Scorer');
      expect(mine.publishedBy, isNull);
      expect(find.byType(WatchMatchScreen), findsOneWidget, reason: 'this phone stops scoring');
      expect(handovers.cancelled, isEmpty, reason: 'a used code is not cancelled');
      expect(tester.takeException(), isNull);
    });

    testWidgets('backing out withdraws the code', (tester) async {
      await repo.save(_publishedBy('u1'));
      await pump(tester, const ScoringScreen(matchId: 'm1'), me: _asha);
      await openMenu(tester);
      await tester.tap(find.text('Hand over to another scorer'));
      await settle(tester);
      final code = handovers.offers.keys.single;
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(handovers.cancelled, [code]);
      expect(repo.records['m1']!.handedOverTo, isNull);
      expect(find.byType(WatchMatchScreen), findsNothing);
    });

    testWidgets('only a match this scorer publishes, with the cloud, can be handed over', (tester) async {
      await repo.save(sampleRecord());
      await pump(tester, const ScoringScreen(matchId: 'm1'), me: _asha);
      await openMenu(tester);
      expect(find.text('Hand over to another scorer'), findsNothing, reason: 'a private match');
      expect(find.text('Abandon match'), findsOneWidget);
    });

    testWidgets('a copy already handed over opens to watch', (tester) async {
      await cloud.publish(_publishedBy('u2'), _bilal);
      await repo.save(_publishedBy('u1').handedOver('Bilal Scorer'));
      await pump(tester, const ScoringScreen(matchId: 'm1'), me: _asha);
      expect(find.byType(WatchMatchScreen), findsOneWidget);
    });

    testWidgets('the other scorer takes over from + with the code, and scores on', (tester) async {
      await cloud.publish(_publishedBy('u1'), _asha);
      final offer = await handovers.offer(_publishedBy('u1'), _asha);
      await pump(tester, const HomeScreen(), me: _bilal);

      await tester.tap(find.byTooltip('Create'));
      await settle(tester);
      await tester.tap(find.text('Take over a match'));
      await settle(tester);
      await tester.enterText(find.byKey(const ValueKey('takeover-code')), 'abcd');
      await tester.tap(find.text('Find the match'));
      await settle(tester);
      expect(find.text('A code has 8 letters and numbers, like ABCD-EFGH.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('takeover-code')), 'ZZZZ-ZZZZ');
      await tester.tap(find.text('Find the match'));
      await settle(tester);
      expect(find.text(HandoverException.unknown.message), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('takeover-code')), handoverCodeText(offer.code).toLowerCase());
      await tester.tap(find.text('Find the match'));
      await settle(tester);
      expect(find.text('Ammapet Kings v Bazaar Strikers'), findsOneWidget);
      expect(find.text('Scored so far by Asha Scorer'), findsOneWidget);
      await tester.tap(find.text('Take over scoring'));
      await settle(tester);

      expect(cloud.owners['m1']!.uid, 'u2');
      expect(repo.records['m1']!.publishedBy, 'u2', reason: 'this phone publishes it now');
      expect(find.byType(ScoringScreen), findsOneWidget);
      expect(find.text('Opening batters'), findsOneWidget, reason: 'scoring carries on from the last ball');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a code someone else already used is refused', (tester) async {
      await cloud.publish(_publishedBy('u1'), _asha);
      final offer = await handovers.offer(_publishedBy('u1'), _asha);
      cloud.setOwner('m1', const Scorer(uid: 'u3', name: 'Chris'));
      await pump(tester, const HomeScreen(), me: _bilal);
      await tester.tap(find.byTooltip('Create'));
      await settle(tester);
      await tester.tap(find.text('Take over a match'));
      await settle(tester);
      await tester.enterText(find.byKey(const ValueKey('takeover-code')), offer.code);
      await tester.tap(find.text('Find the match'));
      await settle(tester);
      expect(find.text(HandoverException.taken.message), findsOneWidget);
    });

    testWidgets('without the cloud, + offers no take over', (tester) async {
      await pump(tester, const HomeScreen(), me: _bilal, withHandovers: false);
      await tester.tap(find.byTooltip('Create'));
      await settle(tester);
      expect(find.text('New match'), findsOneWidget);
      expect(find.text('Take over a match'), findsNothing);
    });
  });

  test('a handed-over copy follows the new scorer\'s balls, on the phone only', () async {
    final repo = InMemoryMatchRepository();
    final cloud = FakeCloudMatches();
    await cloud.publish(_publishedBy('u2'), _bilal);
    await repo.save(_publishedBy('u1').handedOver('Bilal Scorer'));
    final container = ProviderContainer(
      overrides: [
        matchRepositoryProvider.overrideWithValue(repo),
        cloudMatchesProvider.overrideWithValue(cloud),
      ],
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);
    container.listen(handoverMirrorProvider, (_, _) {});
    await container.read(handoverMirrorProvider.future);
    await pumpEventQueue();

    final more = sampleRecord(events: [
      OpenersSelected(id: 'e1', at: DateTime.utc(2026, 11, 5), strikerId: 'a1', nonStrikerId: 'a2'),
    ]);
    await cloud.publish(
      MatchRecord(setup: more.setup, events: more.events, createdAt: more.createdAt, updatedAt: DateTime.now(), publishedBy: 'u2'),
      _bilal,
    );
    await pumpEventQueue();

    final mine = repo.records['m1']!;
    expect(mine.events, hasLength(more.events.length));
    expect(mine.handedOverTo, 'Bilal Scorer', reason: 'still handed over');
    expect(mine.publishedBy, isNull);
    expect(cloud.owners['m1']!.uid, 'u2', reason: 'the copy never writes to the cloud');
  });
}
