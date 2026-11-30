import 'dart:typed_data';

import 'package:bnp_scorer/data/accounts.dart';
import 'package:bnp_scorer/data/app_settings.dart';
import 'package:bnp_scorer/data/external_links.dart';
import 'package:bnp_scorer/data/grounds.dart';
import 'package:bnp_scorer/data/match_record.dart';
import 'package:bnp_scorer/screens/ground_page_screen.dart';
import 'package:bnp_scorer/screens/grounds_screen.dart';
import 'package:bnp_scorer/screens/new_match_screen.dart';
import 'package:bnp_scorer/screens/settings_screen.dart';
import 'package:bnp_scorer/state/providers.dart';
import 'package:bnp_scorer/theme/app_theme.dart';
import 'package:bnp_scorer/widgets/match_card.dart';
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
final _jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0]);

Ground _ground(String name, String town, {String owner = 'ravi', String? whatsApp, Set<Pitch> pitches = const {}}) =>
    Ground(
      id: groundIdOf(name, town),
      name: name,
      town: town,
      ownerUid: owner,
      ownerName: owner == 'me' ? 'Asha' : 'Ravi Kumar',
      pitches: pitches,
      whatsApp: whatsApp,
    );

void main() {
  setUpAll(() => AppFonts.useGoogleFonts = false);

  group('grounds', () {
    test('the same name and town make the same id, however typed', () {
      expect(groundIdOf('Anna Stadium', 'Nagercoil'), groundIdOf('  anna  STADIUM ', 'nagercoil'));
      expect(groundIdOf('Anna Stadium', 'Nagercoil'), isNot(groundIdOf('Anna Stadium', 'Madurai')));
      expect(groundIdOf('Anna Stadium', 'Nagercoil'), matches(RegExp(r'^[a-f0-9]{24}$')), reason: 'the photo service accepts it');
    });

    test('a ground survives a round trip, and unknown pitches are skipped', () {
      final ground = _ground('Anna Stadium', 'Nagercoil', whatsApp: _number, pitches: {Pitch.turf})
          .copyWith(facilities: {Facility.floodLights}, fee: () => 1500, photoUrls: ['https://x/img/g.img']);
      final back = Ground.fromJson(ground.toJson());
      expect(back.pitches, {Pitch.turf});
      expect(back.facilities, {Facility.floodLights});
      expect(back.fee, 1500);
      expect(back.whatsApp, _number);
      expect(back.photoUrls, ['https://x/img/g.img']);
      expect(Ground.fromJson({...ground.toJson(), 'pitches': ['turf', 'lava']}).pitches, {Pitch.turf});
      expect(_ground('A', 'B').toJson().containsKey('whatsApp'), isFalse);
    });

    test('a WhatsApp link carries the number as digits and the message', () {
      final link = whatsAppLink(_number, message: 'Is it free?');
      expect(link.toString(), 'https://wa.me/919876543210?text=Is+it+free%3F');
      expect(whatsAppLink(_number).query, isEmpty);
    });

    test('the share text names the ground and its pitch', () {
      final text = groundShareText(_ground('Anna Stadium', 'Nagercoil', pitches: {Pitch.turf}));
      expect(text, contains('Anna Stadium, Nagercoil'));
      expect(text, contains('Pitch: Turf'));
    });
  });

  group('on screen', () {
    late FakeCloudGrounds grounds;
    late FakeAccounts accounts;
    late FakePhotoStore photos;
    late FakeLinks links;
    late TextShares shares;
    late FakeCloudMatches cloudMatches;
    late InMemoryMatchRepository matches;

    setUp(() {
      grounds = FakeCloudGrounds();
      accounts = FakeAccounts(signedIn: _me);
      photos = FakePhotoStore();
      links = FakeLinks();
      shares = TextShares();
      cloudMatches = FakeCloudMatches();
      matches = InMemoryMatchRepository();
    });

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(_settle);
      }
    }

    Future<void> pump(WidgetTester tester, Widget home, {bool withGrounds = true}) async {
      tester.view
        ..physicalSize = const Size(1080, 6000)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appSettingsProvider.overrideWithValue(AppSettings(prefs)),
          if (withGrounds) cloudGroundsProvider.overrideWithValue(grounds),
          accountsProvider.overrideWithValue(accounts),
          photoStoreProvider.overrideWithValue(photos),
          devicePhotosProvider.overrideWithValue(FakeDevicePhotos(next: _jpeg)),
          externalLinksProvider.overrideWithValue(links),
          deviceFilesProvider.overrideWithValue(shares),
          cloudMatchesProvider.overrideWithValue(cloudMatches),
          matchRepositoryProvider.overrideWithValue(matches),
          teamRepositoryProvider.overrideWithValue(InMemoryTeamRepository()),
          tournamentRepositoryProvider.overrideWithValue(InMemoryTournamentRepository()),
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

    Future<void> type(WidgetTester tester, String hint, String value) async {
      await tester.enterText(find.widgetWithText(TextField, hint), value);
      await settle(tester);
    }

    testWidgets('Settings shows the Pavilion: Grounds, Scorers and Umpires work, the rest say SOON', (tester) async {
      await pump(tester, const SettingsScreen());
      expect(find.text('PAVILION'), findsOneWidget);
      expect(find.text('Grounds, scorers, umpires near you'), findsOneWidget);
      expect(find.text('SOON'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await tap(tester, find.text('Grounds'));
      expect(find.byType(GroundsScreen), findsOneWidget);
    });

    testWidgets('without the cloud there is no Pavilion', (tester) async {
      await pump(tester, const SettingsScreen(), withGrounds: false);
      expect(find.text('PAVILION'), findsNothing);
    });

    testWidgets('grounds are found by name or town, and narrowed by pitch', (tester) async {
      await grounds.add(_ground('Anna Stadium', 'Nagercoil', pitches: {Pitch.turf}));
      await grounds.add(_ground('Kottar Main Ground', 'Kottar', pitches: {Pitch.mud}));
      await pump(tester, const GroundsScreen());
      expect(find.text('Anna Stadium'), findsOneWidget);
      expect(find.text('Kottar Main Ground'), findsOneWidget);

      await tap(tester, find.widgetWithText(ChoiceChip, 'Mud'));
      expect(find.text('Anna Stadium'), findsNothing);
      await tap(tester, find.widgetWithText(ChoiceChip, 'All'));

      await type(tester, 'Search by name or town', 'nager');
      expect(find.text('Anna Stadium'), findsOneWidget);
      expect(find.text('Kottar Main Ground'), findsNothing);
      expect(find.text('Nagercoil · added by Ravi Kumar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('with no grounds yet, it says to add one', (tester) async {
      await pump(tester, const GroundsScreen());
      expect(find.textContaining('No grounds yet'), findsOneWidget);
    });

    testWidgets('signed out, adding a ground asks to sign in', (tester) async {
      accounts = FakeAccounts();
      await pump(tester, const GroundsScreen());
      await tap(tester, find.text('Add a ground'));
      expect(find.text('Sign in from Settings to add a ground.'), findsOneWidget);
    });

    testWidgets('a ground is added with its details, owned by whoever added it', (tester) async {
      await pump(tester, const GroundsScreen());
      await tap(tester, find.text('Add a ground'));
      expect(find.text('Give the ground a name'), findsOneWidget);
      await type(tester, 'Ground name', 'Anna Stadium');
      await type(tester, 'Town or city', 'Nagercoil');
      await tap(tester, find.widgetWithText(FilterChip, 'Turf'));
      await tap(tester, find.widgetWithText(FilterChip, 'Flood lights'));
      await type(tester, 'Fee per match, ₹ (optional)', '1500');
      await tap(tester, find.text('Show a WhatsApp button for bookings'));
      expect(find.text(_number), findsOneWidget, reason: "the scorer's own number to start with");
      expect(find.text('Anyone who taps it will see this number.'), findsOneWidget);
      await tap(tester, find.text('Add ground'));

      final saved = grounds.grounds[groundIdOf('Anna Stadium', 'Nagercoil')]!;
      expect(saved.ownerUid, 'me');
      expect(saved.pitches, {Pitch.turf});
      expect(saved.facilities, {Facility.floodLights});
      expect(saved.fee, 1500);
      expect(saved.whatsApp, _number);
      expect(find.text('Added Anna Stadium. Teams can find it now.'), findsOneWidget);
      expect(find.text('Anna Stadium'), findsOneWidget, reason: 'back on the list');
    });

    testWidgets('a WhatsApp number that cannot be one stops the save', (tester) async {
      await pump(tester, const GroundsScreen());
      await tap(tester, find.text('Add a ground'));
      await type(tester, 'Ground name', 'Anna Stadium');
      await type(tester, 'Town or city', 'Nagercoil');
      await tap(tester, find.text('Show a WhatsApp button for bookings'));
      await tester.enterText(find.byKey(const ValueKey('ground-whatsapp')), '123');
      await settle(tester);
      expect(find.text('Type a WhatsApp number, or untick it'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add ground')).onPressed, isNull);
    });

    testWidgets('the same ground cannot be added twice: it opens the one there', (tester) async {
      await grounds.add(_ground('Anna Stadium', 'Nagercoil'));
      await pump(tester, const GroundsScreen());
      await tap(tester, find.text('Add a ground'));
      await type(tester, 'Ground name', 'anna stadium');
      await type(tester, 'Town or city', 'NAGERCOIL');
      await tap(tester, find.text('Add ground'));

      expect(find.text('Already added'), findsOneWidget);
      expect(find.textContaining('added by Ravi Kumar'), findsOneWidget);
      expect(grounds.grounds, hasLength(1));
      await tap(tester, find.text('Open it'));
      expect(find.byType(GroundPageScreen), findsOneWidget);
    });

    testWidgets('photos go up one by one, and then the name and town stay', (tester) async {
      await pump(tester, const GroundsScreen());
      await tap(tester, find.text('Add a ground'));
      await type(tester, 'Ground name', 'Anna Stadium');
      await type(tester, 'Town or city', 'Nagercoil');
      await tap(tester, find.text('Add photos (up to 3)'));
      final id = groundIdOf('Anna Stadium', 'Nagercoil');
      expect(photos.groundPhotos.keys, ['$id-0']);
      expect(find.textContaining('The name and town stay as they are'), findsOneWidget);
      await tap(tester, find.text('Add'));
      expect(photos.groundPhotos.keys, ['$id-0', '$id-1']);
      await tap(tester, find.byTooltip('Remove this photo'));
      expect(photos.groundPhotos.keys, ['$id-0']);
      await tap(tester, find.text('Add ground'));
      expect(grounds.grounds[id]!.photoUrls, hasLength(1));
    });

    testWidgets('a photo is not added to a ground that is already there', (tester) async {
      await grounds.add(_ground('Anna Stadium', 'Nagercoil'));
      await pump(tester, const GroundsScreen());
      await tap(tester, find.text('Add a ground'));
      await type(tester, 'Ground name', 'Anna Stadium');
      await type(tester, 'Town or city', 'Nagercoil');
      await tap(tester, find.text('Add photos (up to 3)'));
      expect(find.text('Already added'), findsOneWidget);
      expect(photos.groundPhotos, isEmpty);
    });

    testWidgets("a ground's page: WhatsApp to book, share, and matches really played there", (tester) async {
      final anna = _ground('Anna Stadium', 'Nagercoil', whatsApp: _number, pitches: {Pitch.turf});
      await grounds.add(anna);
      final played = sampleRecord(id: 'p1');
      final atAnna = MatchRecord(
        setup: MatchSetup(
          id: played.setup.id,
          teamA: played.setup.teamA,
          teamB: played.setup.teamB,
          rules: played.setup.rules,
          tossWinnerId: played.setup.tossWinnerId,
          tossDecision: played.setup.tossDecision,
          venue: 'Anna Stadium',
          groundId: anna.id,
        ),
        events: played.events,
        createdAt: played.createdAt,
        updatedAt: played.updatedAt,
      );
      await cloudMatches.publish(atAnna, const Scorer(uid: 'x', name: 'X'));
      await pump(tester, GroundPageScreen(ground: anna));

      expect(find.text('1'), findsWidgets);
      expect(find.text('match here'), findsOneWidget);
      expect(find.byType(MatchCard), findsOneWidget);
      expect(find.byTooltip('Change details'), findsNothing, reason: 'not the owner');

      await tap(tester, find.text('WhatsApp to book'));
      expect(links.opened.single.host, 'wa.me');
      expect(links.opened.single.path, '/919876543210');

      await tap(tester, find.byTooltip('Share'));
      expect(shares.text, contains('Anna Stadium, Nagercoil'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('without a WhatsApp number there is no WhatsApp button', (tester) async {
      final anna = _ground('Anna Stadium', 'Nagercoil');
      await grounds.add(anna);
      await pump(tester, GroundPageScreen(ground: anna));
      expect(find.text('WhatsApp to book'), findsNothing);
      expect(find.textContaining('No matches here yet'), findsOneWidget);
    });

    testWidgets('a player reports a ground with a reason', (tester) async {
      final anna = _ground('Anna Stadium', 'Nagercoil');
      await grounds.add(anna);
      await pump(tester, GroundPageScreen(ground: anna));
      await tap(tester, find.text('Something wrong with this ground? Report it'));
      await tap(tester, find.widgetWithText(ChoiceChip, 'Not a real place'));
      await tester.enterText(find.widgetWithText(TextField, 'Tell us more (optional)'), 'It is a car park');
      await tap(tester, find.text('Send report'));
      expect(grounds.reports.single.reason, 'Not a real place: It is a car park');
      expect(grounds.reports.single.targetId, anna.id);
      expect(find.text('Thanks. We will look at it.'), findsOneWidget);
    });

    testWidgets('the owner changes details (not the name) and removes the ground', (tester) async {
      final mine = _ground('Anna Stadium', 'Nagercoil', owner: 'me');
      await grounds.add(mine);
      await pump(tester, GroundPageScreen(ground: mine));
      expect(find.textContaining('Report it'), findsNothing, reason: 'nobody reports their own');

      await tap(tester, find.byTooltip('Change details'));
      expect(tester.widget<TextField>(find.widgetWithText(TextField, 'Anna Stadium')).readOnly, isTrue);
      await tap(tester, find.widgetWithText(FilterChip, 'Cement'));
      await tap(tester, find.text('Save'));
      expect(grounds.grounds[mine.id]!.pitches, {Pitch.cement});

      await tap(tester, find.byTooltip('Remove ground'));
      await tap(tester, find.widgetWithText(FilledButton, 'Remove'));
      expect(grounds.grounds, isEmpty);
    });

    testWidgets('New match suggests registered grounds and links the match to the one picked', (tester) async {
      await grounds.add(_ground('Anna Stadium', 'Nagercoil'));
      await pump(tester, const NewMatchScreen());
      await typeTeam(tester, 'Home', 'Lions', ['A1', 'A2']);
      await typeTeam(tester, 'Away', 'Tigers', ['B1', 'B2']);

      final field = find.widgetWithText(TextField, 'Ground / venue (optional)');
      await tester.ensureVisible(field);
      await tester.enterText(field, 'anna');
      await settle(tester);
      await tap(tester, find.text('Anna Stadium · Nagercoil'));
      expect(find.textContaining("this match will show on the ground's page"), findsOneWidget);
      await tapStart(tester);

      final setup = matches.records.values.single.setup;
      expect(setup.venue, 'Anna Stadium');
      expect(setup.groundId, groundIdOf('Anna Stadium', 'Nagercoil'));
    });

    testWidgets('a ground typed by hand stays unlinked', (tester) async {
      await grounds.add(_ground('Anna Stadium', 'Nagercoil'));
      await pump(tester, const NewMatchScreen());
      await typeTeam(tester, 'Home', 'Lions', ['A1', 'A2']);
      await typeTeam(tester, 'Away', 'Tigers', ['B1', 'B2']);
      final field = find.widgetWithText(TextField, 'Ground / venue (optional)');
      await tester.ensureVisible(field);
      await tester.enterText(field, 'anna');
      await settle(tester);
      await tap(tester, find.text('Anna Stadium · Nagercoil'));
      await tester.enterText(field, 'Anna Stadium back field');
      await settle(tester);
      await tapStart(tester);
      expect(matches.records.values.single.setup.groundId, isNull);
    });
  });
}
