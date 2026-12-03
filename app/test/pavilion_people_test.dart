import 'package:bnp_scorer/data/accounts.dart';
import 'package:bnp_scorer/data/app_settings.dart';
import 'package:bnp_scorer/data/cloud_matches.dart';
import 'package:bnp_scorer/data/match_record.dart';
import 'package:bnp_scorer/data/pavilion_people.dart';
import 'package:bnp_scorer/screens/new_match_screen.dart';
import 'package:bnp_scorer/screens/people_screen.dart';
import 'package:bnp_scorer/screens/person_page_screen.dart';
import 'package:bnp_scorer/screens/settings_screen.dart';
import 'package:bnp_scorer/state/providers.dart';
import 'package:bnp_scorer/theme/app_theme.dart';
import 'package:bnp_scorer/widgets/match_card.dart';
import 'package:bnp_scorer/widgets/match_result_tab.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';
import 'new_match_helpers.dart';

const _settle = Duration(milliseconds: 400);
// A made-up number: never put a real one in a test.
const _number = '+919876543210';
const _me = Scorer(uid: 'me', name: 'Asha', phone: _number);
const _ravi = Scorer(uid: 'ravi', name: 'Ravi Kumar');
final _now = DateTime.utc(2026, 11, 30, 12);

const _scorer = PavilionRole.scorer;
const _umpire = PavilionRole.umpire;

PersonListing _listing(
  Scorer who,
  String town, {
  PavilionRole role = _scorer,
  String? places,
  int? fee,
  String? whatsApp,
  String? note,
  List<String> hidden = const [],
}) =>
    PersonListing(
      role: role,
      uid: who.uid,
      name: who.name,
      town: town,
      places: places,
      fee: fee,
      whatsApp: whatsApp,
      note: note,
      hiddenMatchIds: hidden,
    );

/// A published match, with [umpires] on it.
MatchRecord _match(String id, {DateTime? at, List<Umpire> umpires = const []}) {
  final base = sampleRecord(id: id, updatedAt: at);
  final s = base.setup;
  return MatchRecord(
    setup: MatchSetup(
      id: s.id,
      teamA: s.teamA,
      teamB: s.teamB,
      rules: s.rules,
      tossWinnerId: s.tossWinnerId,
      tossDecision: s.tossDecision,
      umpires: umpires,
    ),
    events: base.events,
    createdAt: base.createdAt,
    updatedAt: base.updatedAt,
  );
}

void main() {
  setUpAll(() => AppFonts.useGoogleFonts = false);

  group('listings', () {
    test('a listing survives a round trip, and leaves out what was not given', () {
      final full = _listing(_ravi, 'Kochi', places: 'Aluva', fee: 300, whatsApp: _number, note: 'Weekends');
      final back = PersonListing.fromJson(_scorer, full.toJson());
      expect(back.town, 'Kochi');
      expect(back.places, 'Aluva');
      expect(back.fee, 300);
      expect(back.whatsApp, _number);
      expect(back.note, 'Weekends');
      expect(_listing(_ravi, 'Kochi').toJson().keys, unorderedEquals(['uid', 'name', 'town']));
    });

    test("an umpire's hidden matches survive a round trip", () {
      final back = PersonListing.fromJson(_umpire, _listing(_ravi, 'Kochi', role: _umpire, hidden: ['m1']).toJson());
      expect(back.role, _umpire);
      expect(back.hiddenMatchIds, ['m1']);
      expect(back.withHidden(const []).hiddenMatchIds, isEmpty);
    });

    test('each role has its own words', () {
      expect(_scorer.aPerson, 'a scorer');
      expect(_umpire.aPerson, 'an umpire');
      expect(_umpire.personTitle, 'Umpire');
      expect(_umpire.did, 'umpired');
      expect(_umpire.collection, 'umpires');
    });

    test('search looks in the name, the town and the other places', () {
      final listing = _listing(_ravi, 'Kochi', places: 'Aluva, Kakkanad');
      expect(listing.searchTokens, containsAll(['ravi', 'kum', 'koc', 'aluva', 'kak']));
    });

    test('charge, places and how long ago read as a player would say them', () {
      expect(personCharge(_listing(_ravi, 'Kochi')), 'Free');
      expect(personCharge(_listing(_ravi, 'Kochi', fee: 1500)), '₹1,500 a match');
      expect(personPlaces(_listing(_ravi, 'Kochi', places: 'Aluva')), 'Kochi · Aluva');
      expect(personPlaces(_listing(_ravi, 'Kochi')), 'Kochi');
      expect(doneAgo(_now.subtract(const Duration(hours: 3)), _now), 'Today');
      expect(doneAgo(_now.subtract(const Duration(days: 2)), _now), '2d');
      expect(doneAgo(_now.subtract(const Duration(days: 15)), _now), '2w');
      expect(doneAgo(_now.subtract(const Duration(days: 70)), _now), '2mo');
      expect(doneAgo(_now.subtract(const Duration(days: 400)), _now), '1y');
    });

    test('Free and Paid narrow the list by what someone charges', () {
      final free = _listing(_ravi, 'Kochi');
      final paid = _listing(_me, 'Kochi', fee: 200);
      expect(ChargeFilter.free.shows(free), isTrue);
      expect(ChargeFilter.free.shows(paid), isFalse);
      expect(ChargeFilter.paid.shows(paid), isTrue);
      expect(ChargeFilter.all.shows(free) && ChargeFilter.all.shows(paid), isTrue);
    });

    test('hidden matches come off the count, never below zero', () {
      expect(shownCount(5, _listing(_ravi, 'Kochi', hidden: ['a', 'b'])), 3);
      expect(shownCount(1, _listing(_ravi, 'Kochi', hidden: ['a', 'b'])), 0);
      expect(shownCount(null, _listing(_ravi, 'Kochi')), isNull);
    });

    test('the share text names the person, where, and their matches', () {
      final text = personShareText(_listing(_ravi, 'Kochi', fee: 300), 12);
      expect(text, contains('Ravi Kumar, cricket scorer · Kochi'));
      expect(text, contains('12 matches scored on BNP Scorer'));
      expect(text, contains('₹300 a match'));
      expect(personShareText(_listing(_ravi, 'Kochi'), 0), isNot(contains('matches scored')));
      expect(personShareText(_listing(_ravi, 'Kochi', role: _umpire), 2), contains('2 matches umpired'));
    });
  });

  group('on screen', () {
    late FakeCloudPeople people;
    late FakeAccounts accounts;
    late FakeLinks links;
    late TextShares shares;
    late FakeCloudMatches cloudMatches;
    late FakeCloudGrounds grounds;
    late InMemoryMatchRepository matches;

    setUp(() {
      people = FakeCloudPeople();
      accounts = FakeAccounts(signedIn: _me);
      links = FakeLinks();
      shares = TextShares();
      cloudMatches = FakeCloudMatches();
      grounds = FakeCloudGrounds();
      matches = InMemoryMatchRepository();
    });

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(_settle);
      }
    }

    // A phone's width (360 dp), tall enough to show a whole page.
    Future<void> pump(WidgetTester tester, Widget home, {double height = 6000}) async {
      tester.view
        ..physicalSize = Size(1080, height)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appSettingsProvider.overrideWithValue(AppSettings(prefs)),
          cloudPeopleProvider.overrideWithValue(people),
          cloudGroundsProvider.overrideWithValue(grounds),
          accountsProvider.overrideWithValue(accounts),
          externalLinksProvider.overrideWithValue(links),
          deviceFilesProvider.overrideWithValue(shares),
          cloudMatchesProvider.overrideWithValue(cloudMatches),
          matchRepositoryProvider.overrideWithValue(matches),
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
      await tester.ensureVisible(find.byKey(ValueKey(key)));
      await tester.enterText(find.byKey(ValueKey(key)), value);
      await settle(tester);
    }

    Future<void> publish(String id, Scorer by, {DateTime? at, List<Umpire> umpires = const []}) =>
        cloudMatches.publish(_match(id, at: at, umpires: umpires), by);

    testWidgets('Settings opens Scorers and Umpires from the Pavilion', (tester) async {
      await pump(tester, const SettingsScreen());
      await tap(tester, find.text('Scorers'));
      expect(find.byType(PeopleScreen), findsOneWidget);
      expect(find.text('Do you score matches?'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      await tap(tester, find.text('Umpires'));
      expect(find.text('Do you umpire matches?'), findsOneWidget);
    });

    testWidgets('scorers show the matches they really published, found by town and narrowed by charge',
        (tester) async {
      await people.save(_listing(_ravi, 'Kochi', fee: 300));
      await people.save(_listing(const Scorer(uid: 'sneha', name: 'Sneha Thomas'), 'Aluva'));
      await publish('m1', _ravi);
      await publish('m2', _ravi);
      await publish('m3', _me, at: _now);
      await pump(tester, const PeopleScreen(role: _scorer));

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

    testWidgets('umpires show the published matches that name them, less the ones they hid', (tester) async {
      await people.save(_listing(_ravi, 'Kochi', role: _umpire, hidden: ['m2']));
      const named = [Umpire(name: 'Ravi Kumar', uid: 'ravi')];
      await publish('m1', _me, umpires: named);
      await publish('m2', _me, umpires: named);
      await publish('m3', _me, umpires: named);
      await publish('m4', _ravi, umpires: const [Umpire(name: 'Someone')]);
      await pump(tester, const PeopleScreen(role: _umpire));
      expect(find.text('Ravi Kumar'), findsOneWidget);
      expect(find.text('2'), findsOneWidget, reason: 'three name him, one hidden; scoring m4 is not umpiring');
    });

    testWidgets('with nobody listed it says so and offers to list you', (tester) async {
      await pump(tester, const PeopleScreen(role: _umpire));
      expect(find.text('No umpires listed yet. Do you umpire matches? Be the first.'), findsOneWidget);
      expect(find.text('Do you umpire matches?'), findsOneWidget);
    });

    testWidgets('offline, the list says it could not load', (tester) async {
      people.offline = true;
      await pump(tester, const PeopleScreen(role: _scorer));
      expect(find.textContaining('Could not load scorers'), findsOneWidget);
    });

    testWidgets('signed out, List me asks to sign in', (tester) async {
      accounts = FakeAccounts();
      await pump(tester, const PeopleScreen(role: _scorer));
      await tap(tester, find.byKey(const ValueKey('person-offer')));
      expect(find.text('Sign in from Settings to list yourself.'), findsOneWidget);
    });

    testWidgets('listing yourself needs only a town, and keeps your name and number choice', (tester) async {
      await publish('m1', _me);
      await pump(tester, const PeopleScreen(role: _scorer));
      await tap(tester, find.byKey(const ValueKey('person-offer')));
      expect(find.text('List me as a scorer'), findsOneWidget);
      expect(find.text('Say which town or city you are in'), findsOneWidget);
      expect(find.text('Your 1 match scored is counted from the matches you score while signed in. '
          'Scoring more raises the number.'), findsOneWidget);

      await type(tester, 'person-town', 'Kochi');
      await type(tester, 'person-places', 'Aluva, Kakkanad');
      await type(tester, 'person-fee', '300');
      await type(tester, 'person-note', 'Weekends');
      await tap(tester, find.text('Teams can WhatsApp me'));
      expect(find.text(_number), findsOneWidget, reason: "the scorer's own number to start with");
      expect(tester.takeException(), isNull);
      await tap(tester, find.text('Save and show me'));

      final saved = people.scorers['me']!;
      expect(saved.name, 'Asha');
      expect(saved.town, 'Kochi');
      expect(saved.places, 'Aluva, Kakkanad');
      expect(saved.fee, 300);
      expect(saved.note, 'Weekends');
      expect(saved.whatsApp, _number);
      expect(people.umpires, isEmpty, reason: 'listed as a scorer only');
      expect(find.text('You are listed. Teams can find you now.'), findsOneWidget);
      expect(find.text("You're listed"), findsOneWidget);
    });

    testWidgets('listing yourself as an umpire says how umpiring is counted', (tester) async {
      await pump(tester, const PeopleScreen(role: _umpire));
      await tap(tester, find.byKey(const ValueKey('person-offer')));
      expect(find.text('List me as an umpire'), findsOneWidget);
      expect(find.textContaining('where the scorer picked you as umpire'), findsOneWidget);
      expect(find.text('Leave it empty if you umpire for free.'), findsOneWidget);
      await type(tester, 'person-town', 'Kochi');
      await tap(tester, find.text('Save and show me'));
      expect(people.umpires['me']!.town, 'Kochi');
      expect(people.scorers, isEmpty);
    });

    testWidgets('a bad WhatsApp number stops the save until fixed or unticked', (tester) async {
      await pump(tester, const PeopleScreen(role: _scorer));
      await tap(tester, find.byKey(const ValueKey('person-offer')));
      await type(tester, 'person-town', 'Kochi');
      await tap(tester, find.text('Teams can WhatsApp me'));
      await type(tester, 'person-whatsapp', '12');
      expect(find.text('Type a WhatsApp number, or untick it'), findsOneWidget);
      await tap(tester, find.text('Save and show me'));
      expect(people.scorers, isEmpty);
      await tap(tester, find.text('Teams can WhatsApp me'));
      await tap(tester, find.text('Save and show me'));
      expect(people.scorers['me']!.whatsApp, isNull);
    });

    testWidgets("a scorer's page: numbers from real matches, WhatsApp, share and report", (tester) async {
      final ravi = _listing(_ravi, 'Kochi', places: 'Aluva', fee: 300, whatsApp: _number, note: 'Weekends');
      await people.save(ravi);
      await publish('m1', _ravi, at: _now.subtract(const Duration(days: 9)));
      await publish('m2', _ravi, at: _now.subtract(const Duration(days: 2)));
      await pump(tester, PersonPageScreen(listing: ravi));

      expect(find.text('Matches scored'), findsWidgets);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('2d'), findsOneWidget, reason: 'the latest of the two');
      expect(find.text('Kochi · Aluva'), findsOneWidget);
      expect(find.text('Weekends'), findsOneWidget);
      expect(find.byType(MatchCard), findsNWidgets(2));
      expect(find.byTooltip('Change my listing'), findsNothing, reason: 'not theirs');
      expect(find.text("I didn't umpire this"), findsNothing);
      expect(tester.takeException(), isNull);

      await tap(tester, find.text('WhatsApp to ask'));
      expect(links.opened.single.host, 'wa.me');
      expect(links.opened.single.path, '/919876543210');
      expect(links.opened.single.queryParameters['text'], contains('score our match'));

      await tap(tester, find.byTooltip('Share'));
      expect(shares.text, contains('Ravi Kumar, cricket scorer'));

      await tap(tester, find.text('Something wrong with this listing? Report it'));
      await tap(tester, find.text('Not a real scorer'));
      await tap(tester, find.text('Send report'));
      expect(grounds.reports.single.kind, 'scorer');
      expect(grounds.reports.single.targetId, 'ravi');
      expect(grounds.reports.single.reason, 'Not a real scorer');
    });

    testWidgets("overs scored add up every innings of the server's cards", (tester) async {
      final ravi = _listing(_ravi, 'Kochi');
      await people.save(ravi);
      final at = _now.subtract(const Duration(days: 1));
      List<MatchEvent> over(String bowler, String id) => [
            BowlerChanged(id: '$id-b', at: at, bowlerId: bowler),
            for (var i = 0; i < 6; i++) BallBowled(id: '$id-$i', at: at, runsOffBat: 0),
          ];
      // Two full overs, then one ball of the chase: 2.1 overs.
      final first = [
        OpenersSelected(id: 'o1', at: at, strikerId: 'a1', nonStrikerId: 'a2'),
        ...over('b1', 'x'),
        ...over('b2', 'y'),
        OpenersSelected(id: 'o2', at: at, strikerId: 'b1', nonStrikerId: 'b2'),
        BowlerChanged(id: 'c', at: at, bowlerId: 'a1'),
        BallBowled(id: 'z', at: at, runsOffBat: 1),
      ];
      // Two full overs: 2 overs.
      final second = [
        OpenersSelected(id: 'o1', at: at, strikerId: 'a1', nonStrikerId: 'a2'),
        ...over('b1', 'x'),
        ...over('b2', 'y'),
      ];
      for (final (id, events) in [('m1', first), ('m2', second)]) {
        final base = _match(id, at: at);
        await cloudMatches.publish(
          MatchRecord(setup: base.setup, events: events, createdAt: base.createdAt, updatedAt: at),
          _ravi,
        );
      }
      await pump(tester, PersonPageScreen(listing: ravi));
      expect(find.widgetWithText(HeaderTile, '2'), findsOneWidget, reason: 'two matches');
      expect(find.widgetWithText(HeaderTile, '4'), findsOneWidget, reason: '4.1 overs, whole overs shown');
      expect(cloudMatches.cardQueries, [(MatchesOf.scorer, 'ravi')]);
    });

    testWidgets('an umpire hides a match they did not umpire, and can show it again', (tester) async {
      final mine = _listing(_me, 'Kochi', role: _umpire);
      await people.save(mine);
      const named = [Umpire(name: 'Asha', uid: 'me')];
      await publish('m1', _ravi, umpires: named, at: _now.subtract(const Duration(days: 3)));
      await publish('m2', _ravi, umpires: named, at: _now.subtract(const Duration(days: 1)));
      await pump(tester, PersonPageScreen(listing: mine));
      expect(find.text('Matches umpired'), findsWidgets);
      expect(find.text('2'), findsOneWidget);
      expect(find.byType(MatchCard), findsNWidgets(2));

      await tap(tester, find.byKey(const ValueKey('hide:m2')));
      expect(people.umpires['me']!.hiddenMatchIds, ['m2']);
      expect(find.text('Hidden. It no longer counts.'), findsOneWidget);
      expect(find.byType(MatchCard), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('3d'), findsOneWidget, reason: 'the hidden match is not the last any more');

      await tap(tester, find.text('1 hidden match · Show them again'));
      expect(people.umpires['me']!.hiddenMatchIds, isEmpty);
      expect(find.byType(MatchCard), findsNWidgets(2));
    });

    testWidgets('someone else cannot hide matches from an umpire', (tester) async {
      final ravi = _listing(_ravi, 'Kochi', role: _umpire);
      await people.save(ravi);
      await publish('m1', _me, umpires: const [Umpire(name: 'Ravi Kumar', uid: 'ravi')]);
      await pump(tester, PersonPageScreen(listing: ravi));
      expect(find.byType(MatchCard), findsOneWidget);
      expect(find.text("I didn't umpire this"), findsNothing);
      await tap(tester, find.text('Something wrong with this listing? Report it'));
      expect(find.text('Not a real umpire'), findsOneWidget);
    });

    testWidgets('without a number there is no WhatsApp button, and no matches says so', (tester) async {
      final ravi = _listing(_ravi, 'Kochi');
      await people.save(ravi);
      await pump(tester, PersonPageScreen(listing: ravi));
      expect(find.text('WhatsApp to ask'), findsNothing);
      expect(find.text('No matches scored in BNP Scorer yet.'), findsOneWidget);
      expect(find.text('Free'), findsOneWidget);
    });

    testWidgets('a listing changes and can be taken down by its owner', (tester) async {
      final mine = _listing(_me, 'Kochi', fee: 300);
      await people.save(mine);
      await pump(tester, PersonPageScreen(listing: mine));
      expect(find.text('Something wrong with this listing? Report it'), findsNothing, reason: 'their own');

      await tap(tester, find.byTooltip('Change my listing'));
      expect(find.text('My scorer listing'), findsOneWidget);
      await type(tester, 'person-fee', '');
      await tap(tester, find.text('Save'));
      expect(people.scorers['me']!.fee, isNull, reason: 'now free');
      expect(find.text('Free'), findsOneWidget);

      await tap(tester, find.byTooltip('Change my listing'));
      await tap(tester, find.text('Take my listing down'));
      await tap(tester, find.text('Take it down'));
      expect(people.scorers, isEmpty);
      expect(find.text('This scorer is no longer listed.'), findsOneWidget);
    });

    testWidgets('changing an umpire listing keeps the matches they hid', (tester) async {
      final mine = _listing(_me, 'Kochi', role: _umpire, hidden: ['m9']);
      await people.save(mine);
      await pump(tester, PersonPageScreen(listing: mine));
      await tap(tester, find.byTooltip('Change my listing'));
      await type(tester, 'person-note', 'Evenings');
      await tap(tester, find.text('Save'));
      expect(people.umpires['me']!.hiddenMatchIds, ['m9']);
      expect(people.umpires['me']!.note, 'Evenings');
    });

    testWidgets('offline, saving says so and keeps the form', (tester) async {
      await pump(tester, const PeopleScreen(role: _scorer));
      await tap(tester, find.byKey(const ValueKey('person-offer')));
      await type(tester, 'person-town', 'Kochi');
      people.offline = true;
      await tap(tester, find.text('Save and show me'));
      expect(find.textContaining('Could not save your listing'), findsOneWidget);
      expect(find.text('List me as a scorer'), findsOneWidget);
    });

    group('New match umpires', () {
      testWidgets('picks a listed umpire and types a second name, then the field is full', (tester) async {
        await people.save(_listing(_ravi, 'Kochi', role: _umpire));
        await pump(tester, const NewMatchScreen());
        await typeTeam(tester, 'Home', 'Lions', ['A1', 'A2']);
        await typeTeam(tester, 'Away', 'Tigers', ['B1', 'B2']);

        await type(tester, 'umpire-name', 'rav');
        expect(find.text('Listed umpire · Kochi'), findsOneWidget);
        await tap(tester, find.byKey(const ValueKey('umpire-pick:ravi')));
        expect(find.text('Ravi Kumar ✓'), findsOneWidget);
        expect(find.textContaining('gets this match on their page'), findsOneWidget);

        await type(tester, 'umpire-name', 'Suresh P');
        await tap(tester, find.byKey(const ValueKey('umpire-typed')));
        expect(find.text('Suresh P'), findsOneWidget);
        expect(find.byKey(const ValueKey('umpire-name')), findsNothing, reason: 'two is the most');
        expect(tester.takeException(), isNull);
        await tapStart(tester);

        final umpires = matches.records.values.single.setup.umpires;
        expect([for (final u in umpires) u.name], ['Ravi Kumar', 'Suresh P']);
        expect(umpires.first.uid, 'ravi');
        expect(umpires.last.uid, isNull);
      });

      testWidgets('a listed umpire picked once is not offered again, and a removed one comes back', (tester) async {
        await people.save(_listing(_ravi, 'Kochi', role: _umpire));
        await pump(tester, const NewMatchScreen());
        await type(tester, 'umpire-name', 'rav');
        await tap(tester, find.byKey(const ValueKey('umpire-pick:ravi')));
        await type(tester, 'umpire-name', 'rav');
        expect(find.byKey(const ValueKey('umpire-pick:ravi')), findsNothing);
        await tap(tester, find.byTooltip('Remove Ravi Kumar'));
        expect(find.text('Ravi Kumar ✓'), findsNothing);
      });

      testWidgets('suggestions scroll up into view, not left under the keyboard', (tester) async {
        await people.save(_listing(_ravi, 'Kochi', role: _umpire));
        // A short screen, as when the keyboard takes the bottom half.
        await pump(tester, const NewMatchScreen(), height: 1500);
        final field = find.byKey(const ValueKey('umpire-name'));
        await tester.scrollUntilVisible(field, 100, scrollable: find.byType(Scrollable).first);
        await tester.enterText(field, 'rav');
        await settle(tester);
        expect(find.byKey(const ValueKey('umpire-typed')).hitTestable(), findsOneWidget);
        expect(find.byKey(const ValueKey('umpire-pick:ravi')).hitTestable(), findsOneWidget);
      });

      testWidgets('Done on the keyboard adds a typed name', (tester) async {
        await pump(tester, const NewMatchScreen());
        await type(tester, 'umpire-name', 'Suresh P');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await settle(tester);
        expect(find.text('Suresh P'), findsOneWidget);
      });

      testWidgets('a match with no umpires is saved without them', (tester) async {
        await pump(tester, const NewMatchScreen());
        await typeTeam(tester, 'Home', 'Lions', ['A1', 'A2']);
        await typeTeam(tester, 'Away', 'Tigers', ['B1', 'B2']);
        await tapStart(tester);
        expect(matches.records.values.single.setup.umpires, isEmpty);
      });
    });

    testWidgets("the Result tab says who umpired, and a listed umpire's name opens their page", (tester) async {
      await people.save(_listing(_ravi, 'Kochi', role: _umpire));
      final record = _match('m1', umpires: const [Umpire(name: 'Ravi Kumar', uid: 'ravi'), Umpire(name: 'Suresh P')]);
      final state = ScoringEngine.replay(record.setup, record.events);
      await pump(
        tester,
        Scaffold(body: MatchResultTab(state: state, onInnings: (_) {}, onOvers: () {}, onCharts: () {})),
      );
      expect(find.text('Umpires'), findsOneWidget);
      expect(find.text('Suresh P'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tap(tester, find.byKey(const ValueKey('match-umpire:ravi')));
      expect(find.byType(PersonPageScreen), findsOneWidget);
      expect(find.text('Umpire · Kochi'), findsOneWidget);
    });
  });
}
