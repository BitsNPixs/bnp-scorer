import 'dart:typed_data';

import 'package:bnp_scorer/data/accounts.dart';
import 'package:bnp_scorer/data/app_settings.dart';
import 'package:bnp_scorer/data/pavilion_places.dart';
import 'package:bnp_scorer/screens/place_page_screen.dart';
import 'package:bnp_scorer/screens/places_screen.dart';
import 'package:bnp_scorer/screens/settings_screen.dart';
import 'package:bnp_scorer/state/providers.dart';
import 'package:bnp_scorer/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

const _settle = Duration(milliseconds: 400);
// A made-up number: never put a real one in a test.
const _number = '+919876543210';
const _me = Scorer(uid: 'me', name: 'Asha', phone: _number);
final _jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0]);

const _academy = PlaceKind.academy;
const _box = PlaceKind.box;

Place _place(
  PlaceKind kind,
  String name,
  String town, {
  String owner = 'ravi',
  Set<PlaceTag> tags = const {},
  int? fee,
  String? timings,
  String? whatsApp,
}) =>
    Place(
      kind: kind,
      id: placeIdOf(kind, name, town),
      name: name,
      town: town,
      ownerUid: owner,
      ownerName: owner == 'me' ? 'Asha' : 'Ravi Kumar',
      tags: tags,
      fee: fee,
      timings: timings,
      whatsApp: whatsApp,
    );

void main() {
  setUpAll(() => AppFonts.useGoogleFonts = false);

  group('places', () {
    test('the same kind, name and town make the same id, however typed', () {
      expect(placeIdOf(_box, 'Turf Arena', 'Kochi'), placeIdOf(_box, '  turf  ARENA ', 'kochi'));
      expect(placeIdOf(_box, 'Turf Arena', 'Kochi'), isNot(placeIdOf(_academy, 'Turf Arena', 'Kochi')));
      expect(placeIdOf(_box, 'Turf Arena', 'Kochi'), matches(RegExp(r'^[a-f0-9]{24}$')), reason: 'the photo service accepts it');
    });

    test('a place survives a round trip; tags of another kind or a newer app are skipped', () {
      final place = _place(_academy, 'KCA', 'Kakkanad',
          tags: {PlaceTag.kids, PlaceTag.turfWicket}, fee: 2500, timings: 'Mon, Wed 6-8 am', whatsApp: _number);
      final back = Place.fromJson(_academy, place.toJson());
      expect(back.tags, {PlaceTag.kids, PlaceTag.turfWicket});
      expect(back.fee, 2500);
      expect(back.timings, 'Mon, Wed 6-8 am');
      expect(back.whatsApp, _number);
      expect(
        Place.fromJson(_academy, {...place.toJson(), 'tags': ['kids', 'boxCricket', 'zorbing']}).tags,
        {PlaceTag.kids},
      );
      expect(_place(_box, 'A', 'B').toJson().containsKey('whatsApp'), isFalse);
    });

    test('each kind has its own tags and filters', () {
      expect(_academy.filters, [PlaceTag.kids, PlaceTag.teens, PlaceTag.adults]);
      expect(_box.filters, [PlaceTag.boxCricket, PlaceTag.nets]);
      expect(_academy.tags, contains(PlaceTag.physicalTraining));
      expect(_box.tags, isNot(contains(PlaceTag.kids)));
    });

    test('the share text names the place, what it offers and its price', () {
      final text = placeShareText(_place(_box, 'Turf Arena', 'Kochi', tags: {PlaceTag.boxCricket}, fee: 1200));
      expect(text, contains('Turf Arena, Kochi'));
      expect(text, contains('Box cricket'));
      expect(text, contains('₹1,200 an hour'));
    });
  });

  group('on screen', () {
    late FakeCloudPlaces places;
    late FakeCloudGrounds grounds;
    late FakeAccounts accounts;
    late FakePhotoStore photos;
    late FakeLinks links;
    late TextShares shares;

    setUp(() {
      places = FakeCloudPlaces();
      grounds = FakeCloudGrounds();
      accounts = FakeAccounts(signedIn: _me);
      photos = FakePhotoStore();
      links = FakeLinks();
      shares = TextShares();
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
          cloudPlacesProvider.overrideWithValue(places),
          cloudGroundsProvider.overrideWithValue(grounds),
          accountsProvider.overrideWithValue(accounts),
          photoStoreProvider.overrideWithValue(photos),
          devicePhotosProvider.overrideWithValue(FakeDevicePhotos(next: _jpeg)),
          externalLinksProvider.overrideWithValue(links),
          deviceFilesProvider.overrideWithValue(shares),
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

    testWidgets('Settings opens Academies and Box cricket & nets', (tester) async {
      await pump(tester, const SettingsScreen());
      await tap(tester, find.text('Academies'));
      expect(find.byType(PlacesScreen), findsOneWidget);
      expect(find.text('Add an academy'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      await tap(tester, find.text('Box cricket & nets'));
      expect(find.text('Add box cricket or nets'), findsOneWidget);
    });

    testWidgets('academies are found by town and narrowed by who they coach', (tester) async {
      await places.add(_place(_academy, 'Kerala Cricket Academy', 'Kakkanad',
          tags: {PlaceTag.kids, PlaceTag.teens}, fee: 2500, timings: 'Mon, Wed, Fri 6-8 am'));
      await places.add(_place(_academy, 'Sixer Coaching', 'Aluva', tags: {PlaceTag.adults}));
      await places.add(_place(_box, 'Turf Arena', 'Kakkanad'));
      await pump(tester, const PlacesScreen(kind: _academy));

      expect(find.text('Kerala Cricket Academy'), findsOneWidget);
      expect(find.text('Sixer Coaching'), findsOneWidget);
      expect(find.text('Turf Arena'), findsNothing, reason: 'box cricket is a list of its own');
      expect(find.text('Kakkanad · Mon, Wed, Fri 6-8 am'), findsOneWidget);
      expect(find.text('2,500'), findsOneWidget);
      expect(find.text('₹ a month'), findsOneWidget);

      await tap(tester, find.widgetWithText(ChoiceChip, 'Adults'));
      expect(find.text('Kerala Cricket Academy'), findsNothing);
      await tap(tester, find.widgetWithText(ChoiceChip, 'All'));
      await tester.enterText(find.widgetWithText(TextField, 'Search by name or town'), 'kakk');
      await settle(tester);
      expect(find.text('Kerala Cricket Academy'), findsOneWidget);
      expect(find.text('Sixer Coaching'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an empty list says what to add, in its own words', (tester) async {
      await pump(tester, const PlacesScreen(kind: _box));
      expect(find.textContaining('Run box cricket or nets? Add it'), findsOneWidget);
    });

    testWidgets('offline, the list says it could not load', (tester) async {
      places.offline = true;
      await pump(tester, const PlacesScreen(kind: _academy));
      expect(find.textContaining('Could not load them'), findsOneWidget);
    });

    testWidgets('signed out, adding asks to sign in', (tester) async {
      accounts = FakeAccounts();
      await pump(tester, const PlacesScreen(kind: _box));
      await tap(tester, find.text('Add box cricket or nets'));
      expect(find.text('Sign in from Settings to add one.'), findsOneWidget);
    });

    testWidgets('a place is added with its details and a photo, owned by whoever added it', (tester) async {
      await pump(tester, const PlacesScreen(kind: _box));
      await tap(tester, find.text('Add box cricket or nets'));
      expect(find.text('Give it a name'), findsOneWidget);
      await type(tester, 'place-name', 'Turf Arena');
      await type(tester, 'place-town', 'Kochi');
      await tap(tester, find.text('Add photos (up to 3)'));
      await tap(tester, find.widgetWithText(FilterChip, 'Box cricket'));
      await tap(tester, find.widgetWithText(FilterChip, 'Flood lights'));
      await type(tester, 'place-fee', '1200');
      await type(tester, 'place-timings', '6am-11pm');
      await tap(tester, find.text('Show a WhatsApp button for bookings'));
      expect(find.text(_number), findsOneWidget, reason: "the player's own number to start with");
      expect(tester.takeException(), isNull);
      await tap(tester, find.widgetWithText(FilledButton, 'Add'));

      final saved = places.places[_box]![placeIdOf(_box, 'Turf Arena', 'Kochi')]!;
      expect(saved.ownerUid, 'me');
      expect(saved.tags, {PlaceTag.boxCricket, PlaceTag.floodLights});
      expect(saved.fee, 1200);
      expect(saved.timings, '6am-11pm');
      expect(saved.whatsApp, _number);
      expect(saved.photoUrls, hasLength(1));
      expect(photos.groundPhotos.keys.single, '${saved.id}-0');
      expect(find.text('Added Turf Arena. Players can find it now.'), findsOneWidget);
    });

    testWidgets('the same place cannot be added twice: it opens the one there', (tester) async {
      await places.add(_place(_academy, 'Kerala Cricket Academy', 'Kakkanad'));
      await pump(tester, const PlacesScreen(kind: _academy));
      await tap(tester, find.text('Add an academy'));
      await type(tester, 'place-name', 'kerala cricket academy');
      await type(tester, 'place-town', 'KAKKANAD');
      await tap(tester, find.widgetWithText(FilledButton, 'Add'));
      expect(find.text('Already added'), findsOneWidget);
      await tap(tester, find.text('Open it'));
      expect(find.byType(PlacePageScreen), findsOneWidget);
      expect(places.places[_academy], hasLength(1));
    });

    testWidgets("a place's page: WhatsApp, share, and a report", (tester) async {
      final box = _place(_box, 'Turf Arena', 'Kochi',
          tags: {PlaceTag.boxCricket, PlaceTag.nets}, fee: 1200, timings: '6am-11pm', whatsApp: _number);
      await places.add(box);
      await pump(tester, PlacePageScreen(place: box));

      expect(find.text('1,200'), findsOneWidget);
      expect(find.text('₹ an hour'), findsOneWidget);
      expect(find.text('6am-11pm'), findsOneWidget);
      expect(find.text('Box cricket'), findsOneWidget);
      expect(find.byTooltip('Change details'), findsNothing, reason: 'not the owner');
      expect(tester.takeException(), isNull);

      await tap(tester, find.text('WhatsApp to book'));
      expect(links.opened.single.path, '/919876543210');
      expect(links.opened.single.queryParameters['text'], contains('Is a slot free?'));

      await tap(tester, find.byTooltip('Share'));
      expect(shares.text, contains('Turf Arena, Kochi'));

      await tap(tester, find.text('Something wrong with this place? Report it'));
      await tap(tester, find.text('Closed or not real'));
      await tap(tester, find.text('Send report'));
      expect(grounds.reports.single.kind, 'boxes');
      expect(grounds.reports.single.targetId, box.id);
    });

    testWidgets("an academy's WhatsApp asks about coaching", (tester) async {
      final academy = _place(_academy, 'KCA', 'Kakkanad', whatsApp: _number);
      await places.add(academy);
      await pump(tester, PlacePageScreen(place: academy));
      await tap(tester, find.text('WhatsApp to ask'));
      expect(links.opened.single.queryParameters['text'], contains('coaching'));
    });

    testWidgets('the owner changes details (not the name) and removes the place', (tester) async {
      final mine = _place(_box, 'Turf Arena', 'Kochi', owner: 'me', fee: 1200);
      await places.add(mine);
      await pump(tester, PlacePageScreen(place: mine));
      expect(find.text('Something wrong with this place? Report it'), findsNothing, reason: 'their own');

      await tap(tester, find.byTooltip('Change details'));
      expect(find.textContaining('The name and town stay as they are'), findsOneWidget);
      await type(tester, 'place-fee', '1500');
      await tap(tester, find.text('Save'));
      expect(places.places[_box]![mine.id]!.fee, 1500);
      expect(find.text('1,500'), findsOneWidget);

      await tap(tester, find.byTooltip('Remove'));
      await tap(tester, find.widgetWithText(FilledButton, 'Remove'));
      expect(places.places[_box], isEmpty);
    });

    testWidgets('a bad WhatsApp number stops the save', (tester) async {
      await pump(tester, const PlacesScreen(kind: _academy));
      await tap(tester, find.text('Add an academy'));
      await type(tester, 'place-name', 'KCA');
      await type(tester, 'place-town', 'Kakkanad');
      await tap(tester, find.text('Show a WhatsApp button for enquiries'));
      await type(tester, 'place-whatsapp', '12');
      expect(find.text('Type a WhatsApp number, or untick it'), findsOneWidget);
      await tap(tester, find.widgetWithText(FilledButton, 'Add'));
      expect(places.places[_academy], isEmpty);
    });

    testWidgets('offline, saving says so and keeps the form', (tester) async {
      await pump(tester, const PlacesScreen(kind: _academy));
      await tap(tester, find.text('Add an academy'));
      await type(tester, 'place-name', 'KCA');
      await type(tester, 'place-town', 'Kakkanad');
      places.offline = true;
      await tap(tester, find.widgetWithText(FilledButton, 'Add'));
      expect(find.textContaining('Could not save it'), findsOneWidget);
      expect(find.text('Add an academy'), findsOneWidget);
    });
  });
}
