import 'package:bnp_scorer/data/accounts.dart';
import 'package:bnp_scorer/data/app_settings.dart';
import 'package:bnp_scorer/data/scorers.dart';
import 'package:bnp_scorer/screens/scorer_page_screen.dart';
import 'package:bnp_scorer/screens/scorers_screen.dart';
import 'package:bnp_scorer/screens/settings_screen.dart';
import 'package:bnp_scorer/state/providers.dart';
import 'package:bnp_scorer/theme/app_theme.dart';
import 'package:bnp_scorer/widgets/match_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

const _settle = Duration(milliseconds: 400);
// A made-up number: never put a real one in a test.
const _number = '+919876543210';
const _me = Scorer(uid: 'me', name: 'Asha', phone: _number);
const _ravi = Scorer(uid: 'ravi', name: 'Ravi Kumar');
final _now = DateTime.utc(2026, 11, 30, 12);

ScorerListing _listing(Scorer who, String town, {String? places, int? fee, String? whatsApp, String? note}) =>
    ScorerListing(uid: who.uid, name: who.name, town: town, places: places, fee: fee, whatsApp: whatsApp, note: note);

void main() {
  setUpAll(() => AppFonts.useGoogleFonts = false);

  group('scorer listings', () {
    test('a listing survives a round trip, and leaves out what was not given', () {
      final full = _listing(_ravi, 'Kochi', places: 'Aluva', fee: 300, whatsApp: _number, note: 'Weekends');
      final back = ScorerListing.fromJson(full.toJson());
      expect(back.town, 'Kochi');
      expect(back.places, 'Aluva');
      expect(back.fee, 300);
      expect(back.whatsApp, _number);
      expect(back.note, 'Weekends');
      final bare = _listing(_ravi, 'Kochi').toJson();
      expect(bare.keys, unorderedEquals(['uid', 'name', 'town']));
    });

    test('search looks in the name, the town and the other places', () {
      final listing = _listing(_ravi, 'Kochi', places: 'Aluva, Kakkanad');
      expect(listing.searchTokens, containsAll(['ravi', 'kum', 'koc', 'aluva', 'kak']));
    });

    test('charge, places and how long ago read as a player would say them', () {
      expect(scorerCharge(_listing(_ravi, 'Kochi')), 'Free');
      expect(scorerCharge(_listing(_ravi, 'Kochi', fee: 1500)), '₹1,500 a match');
      expect(scorerPlaces(_listing(_ravi, 'Kochi', places: 'Aluva')), 'Kochi · Aluva');
      expect(scorerPlaces(_listing(_ravi, 'Kochi')), 'Kochi');
      expect(scoredAgo(_now.subtract(const Duration(hours: 3)), _now), 'Today');
      expect(scoredAgo(_now.subtract(const Duration(days: 2)), _now), '2d');
      expect(scoredAgo(_now.subtract(const Duration(days: 15)), _now), '2w');
      expect(scoredAgo(_now.subtract(const Duration(days: 70)), _now), '2mo');
      expect(scoredAgo(_now.subtract(const Duration(days: 400)), _now), '1y');
    });

    test('Free and Paid narrow the list by what a scorer charges', () {
      final free = _listing(_ravi, 'Kochi');
      final paid = _listing(_me, 'Kochi', fee: 200);
      expect(ScorerFilter.free.shows(free), isTrue);
      expect(ScorerFilter.free.shows(paid), isFalse);
      expect(ScorerFilter.paid.shows(paid), isTrue);
      expect(ScorerFilter.all.shows(free) && ScorerFilter.all.shows(paid), isTrue);
    });

    test('the share text names the scorer, where, and their matches', () {
      final text = scorerShareText(_listing(_ravi, 'Kochi', fee: 300), 12);
      expect(text, contains('Ravi Kumar, cricket scorer · Kochi'));
      expect(text, contains('12 matches scored on BNP Scorer'));
      expect(text, contains('₹300 a match'));
      expect(scorerShareText(_listing(_ravi, 'Kochi'), 0), isNot(contains('matches scored')));
    });
  });

  group('on screen', () {
    late FakeCloudScorers scorers;
    late FakeAccounts accounts;
    late FakeLinks links;
    late TextShares shares;
    late FakeCloudMatches cloudMatches;
    late FakeCloudGrounds grounds;

    setUp(() {
      scorers = FakeCloudScorers();
      accounts = FakeAccounts(signedIn: _me);
      links = FakeLinks();
      shares = TextShares();
      cloudMatches = FakeCloudMatches();
      grounds = FakeCloudGrounds();
    });

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(_settle);
      }
    }

    // A phone's width (360 dp), tall enough to show a whole page.
    Future<void> pump(WidgetTester tester, Widget home) async {
      tester.view
        ..physicalSize = const Size(1080, 6000)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appSettingsProvider.overrideWithValue(AppSettings(prefs)),
          cloudScorersProvider.overrideWithValue(scorers),
          cloudGroundsProvider.overrideWithValue(grounds),
          accountsProvider.overrideWithValue(accounts),
          externalLinksProvider.overrideWithValue(links),
          deviceFilesProvider.overrideWithValue(shares),
          cloudMatchesProvider.overrideWithValue(cloudMatches),
          matchRepositoryProvider.overrideWithValue(InMemoryMatchRepository()),
          teamRepositoryProvider.overrideWithValue(InMemoryTeamRepository()),
          tournamentRepositoryProvider.overrideWithValue(InMemoryTournamentRepository()),
          clockProvider.overrideWithValue(() => _now),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: home),
      ));
      await settle(tester);
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await settle(tester);
    }

    Future<void> type(WidgetTester tester, String key, String value) async {
      await tester.enterText(find.byKey(ValueKey(key)), value);
      await settle(tester);
    }

    Future<void> publish(String id, Scorer by, {DateTime? at}) =>
        cloudMatches.publish(sampleRecord(id: id, updatedAt: at), by);

    testWidgets('Settings opens Scorers from the Pavilion', (tester) async {
      await pump(tester, const SettingsScreen());
      await tap(tester, find.text('Scorers'));
      expect(find.byType(ScorersScreen), findsOneWidget);
    });

    testWidgets('scorers show the matches they really published, found by town and narrowed by charge',
        (tester) async {
      await scorers.save(_listing(_ravi, 'Kochi', fee: 300));
      await scorers.save(_listing(const Scorer(uid: 'sneha', name: 'Sneha Thomas'), 'Aluva'));
      await publish('m1', _ravi);
      await publish('m2', _ravi);
      await publish('m3', _me, at: _now);
      await pump(tester, const ScorersScreen());

      expect(find.text('Ravi Kumar'), findsOneWidget);
      expect(find.text('Sneha Thomas'), findsOneWidget);
      expect(find.text('₹300 a match'), findsOneWidget);
      expect(find.text('2'), findsOneWidget, reason: "Ravi's two matches; Asha's is not his");
      expect(find.text('matches'), findsNWidgets(2), reason: '2 matches and 0 matches');
      expect(find.text('0'), findsOneWidget, reason: 'Sneha has published none');

      await tap(tester, find.widgetWithText(ChoiceChip, 'Free'));
      expect(find.text('Ravi Kumar'), findsNothing);
      await tap(tester, find.widgetWithText(ChoiceChip, 'All'));

      await tester.enterText(find.widgetWithText(TextField, 'Search by name or town'), 'koc');
      await settle(tester);
      expect(find.text('Ravi Kumar'), findsOneWidget);
      expect(find.text('Sneha Thomas'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('with nobody listed it says so and offers to list you', (tester) async {
      await pump(tester, const ScorersScreen());
      expect(find.textContaining('No scorers listed yet'), findsOneWidget);
      expect(find.text('Do you score matches?'), findsOneWidget);
    });

    testWidgets('offline, the list says it could not load', (tester) async {
      scorers.offline = true;
      await pump(tester, const ScorersScreen());
      expect(find.textContaining('Could not load scorers'), findsOneWidget);
    });

    testWidgets('signed out, List me asks to sign in', (tester) async {
      accounts = FakeAccounts();
      await pump(tester, const ScorersScreen());
      await tap(tester, find.byKey(const ValueKey('scorer-offer')));
      expect(find.text('Sign in from Settings to list yourself.'), findsOneWidget);
    });

    testWidgets('listing yourself needs only a town, and keeps your name and number choice', (tester) async {
      await publish('m1', _me);
      await pump(tester, const ScorersScreen());
      await tap(tester, find.byKey(const ValueKey('scorer-offer')));
      expect(find.text('List me as a scorer'), findsOneWidget);
      expect(find.text('Say which town or city you are in'), findsOneWidget);
      expect(find.textContaining('Your 1 match scored are counted'), findsOneWidget);

      await type(tester, 'scorer-town', 'Kochi');
      await type(tester, 'scorer-places', 'Aluva, Kakkanad');
      await type(tester, 'scorer-fee', '300');
      await type(tester, 'scorer-note', 'Weekends');
      await tap(tester, find.text('Teams can WhatsApp me'));
      expect(find.text(_number), findsOneWidget, reason: "the scorer's own number to start with");
      expect(tester.takeException(), isNull);
      await tap(tester, find.text('Save and show me'));

      final saved = scorers.scorers['me']!;
      expect(saved.name, 'Asha');
      expect(saved.town, 'Kochi');
      expect(saved.places, 'Aluva, Kakkanad');
      expect(saved.fee, 300);
      expect(saved.note, 'Weekends');
      expect(saved.whatsApp, _number);
      expect(find.text('You are listed. Teams can find you now.'), findsOneWidget);
      expect(find.text("You're listed"), findsOneWidget);
      expect(find.text('Asha'), findsOneWidget);
    });

    testWidgets('a bad WhatsApp number stops the save until fixed or unticked', (tester) async {
      await pump(tester, const ScorersScreen());
      await tap(tester, find.byKey(const ValueKey('scorer-offer')));
      await type(tester, 'scorer-town', 'Kochi');
      await tap(tester, find.text('Teams can WhatsApp me'));
      await type(tester, 'scorer-whatsapp', '12');
      expect(find.text('Type a WhatsApp number, or untick it'), findsOneWidget);
      await tap(tester, find.text('Save and show me'));
      expect(scorers.scorers, isEmpty);
      await tap(tester, find.text('Teams can WhatsApp me'));
      await tap(tester, find.text('Save and show me'));
      expect(scorers.scorers['me']!.whatsApp, isNull);
    });

    testWidgets("a scorer's page: numbers from real matches, WhatsApp, share and report", (tester) async {
      final ravi = _listing(_ravi, 'Kochi', places: 'Aluva', fee: 300, whatsApp: _number, note: 'Weekends');
      await scorers.save(ravi);
      await publish('m1', _ravi, at: _now.subtract(const Duration(days: 9)));
      await publish('m2', _ravi, at: _now.subtract(const Duration(days: 2)));
      await pump(tester, ScorerPageScreen(listing: ravi));

      expect(find.text('Matches scored'), findsWidgets);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('2d'), findsOneWidget, reason: 'the latest of the two');
      expect(find.text('Kochi · Aluva'), findsOneWidget);
      expect(find.text('Weekends'), findsOneWidget);
      expect(find.byType(MatchCard), findsNWidgets(2));
      expect(find.byTooltip('Change my listing'), findsNothing, reason: 'not theirs');
      expect(tester.takeException(), isNull);

      await tap(tester, find.text('WhatsApp to ask'));
      expect(links.opened.single.host, 'wa.me');
      expect(links.opened.single.path, '/919876543210');
      expect(links.opened.single.queryParameters['text'], contains('score our match'));

      await tap(tester, find.byTooltip('Share'));
      expect(shares.text, contains('Ravi Kumar, cricket scorer'));

      await tap(tester, find.text('Something wrong with this listing? Report it'));
      expect(find.text('Not a real scorer'), findsOneWidget);
      await tap(tester, find.text('Not a real scorer'));
      await tap(tester, find.text('Send report'));
      expect(grounds.reports.single.kind, 'scorer');
      expect(grounds.reports.single.targetId, 'ravi');
      expect(grounds.reports.single.reason, 'Not a real scorer');
    });

    testWidgets('without a number there is no WhatsApp button, and no matches says so', (tester) async {
      final ravi = _listing(_ravi, 'Kochi');
      await scorers.save(ravi);
      await pump(tester, ScorerPageScreen(listing: ravi));
      expect(find.text('WhatsApp to ask'), findsNothing);
      expect(find.text('No matches scored in BNP Scorer yet.'), findsOneWidget);
      expect(find.text('Free'), findsOneWidget);
    });

    testWidgets('the scorer changes their listing and can take it down', (tester) async {
      final mine = _listing(_me, 'Kochi', fee: 300);
      await scorers.save(mine);
      await pump(tester, ScorerPageScreen(listing: mine));
      expect(find.text('Something wrong with this listing? Report it'), findsNothing, reason: 'their own');

      await tap(tester, find.byTooltip('Change my listing'));
      expect(find.text('My scorer listing'), findsOneWidget);
      await type(tester, 'scorer-fee', '');
      await tap(tester, find.text('Save'));
      expect(scorers.scorers['me']!.fee, isNull, reason: 'now free');
      expect(find.text('Free'), findsOneWidget);

      await tap(tester, find.byTooltip('Change my listing'));
      await tap(tester, find.text('Take my listing down'));
      await tap(tester, find.text('Take it down'));
      expect(scorers.scorers, isEmpty);
      expect(find.text('This scorer is no longer listed.'), findsOneWidget);
    });

    testWidgets('offline, saving says so and keeps the form', (tester) async {
      await pump(tester, const ScorersScreen());
      await tap(tester, find.byKey(const ValueKey('scorer-offer')));
      await type(tester, 'scorer-town', 'Kochi');
      scorers.offline = true;
      await tap(tester, find.text('Save and show me'));
      expect(find.textContaining('Could not save your listing'), findsOneWidget);
      expect(find.text('List me as a scorer'), findsOneWidget);
    });
  });
}
