import 'package:bnp_scorer/data/accounts.dart';
import 'package:bnp_scorer/data/app_settings.dart';
import 'package:bnp_scorer/data/gift_claims.dart';
import 'package:bnp_scorer/data/hall_of_fame.dart';
import 'package:bnp_scorer/data/push_registration.dart';
import 'package:bnp_scorer/state/providers.dart';
import 'package:bnp_scorer/theme/app_theme.dart';
import 'package:bnp_scorer/widgets/gift_claim_sheet.dart';
import 'package:bnp_scorer/widgets/hall_of_fame.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

const _winner = Scorer(uid: 'u1', name: 'Siddiq Noor Mohamed', phone: '+919876543210');
const _settle = Duration(milliseconds: 400);

HallEntry entry({
  String id = 'a1',
  HatTrickKind kind = HatTrickKind.sixes,
  String player = 'p1',
  String name = 'Siddiq Noor Mohamed',
  String gift = 'an SS bat',
  DateTime? at,
  bool claimed = false,
  bool giftSent = false,
}) =>
    HallEntry(
      awardId: id,
      kind: kind,
      playerId: player,
      playerName: name,
      teamName: 'Team B',
      opponentName: 'Team C',
      matchId: 'm1',
      gift: gift,
      over: 8,
      approvedAt: at ?? DateTime.utc(2026, 12, 1, 11),
      claimed: claimed,
      giftSent: giftSent,
    );

void main() {
  setUpAll(() => AppFonts.useGoogleFonts = false);

  group('a Hall of fame entry', () {
    test('reads what the Function stores, and skips what it cannot read', () {
      final e = HallEntry.fromJson({
        'awardId': 'a1',
        'kind': 'wickets',
        'playerId': 'p1',
        'playerName': 'Arjun Patel',
        'teamName': 'Team C',
        'opponentName': 'Team B',
        'matchId': 'm1',
        'over': 2,
        'gift': 'a ₹2,000 voucher',
        'approvedAt': '2026-11-29T10:00:00.000Z',
        'claimed': true,
        'giftSent': false,
      })!;
      expect((e.kind, e.playerName, e.gift, e.over, e.claimed, e.giftSent), (
        HatTrickKind.wickets,
        'Arjun Patel',
        'a ₹2,000 voucher',
        2,
        true,
        false,
      ));
      expect(e.approvedAt, DateTime.utc(2026, 11, 29, 10));
      expect(HallEntry.fromJson({'awardId': 'a', 'kind': 'fours', 'playerId': 'p'}), isNull);
      expect(HallEntry.fromJson({'awardId': 'a', 'kind': 'sixes', 'playerId': ''}), isNull);
    });

    test('is worded for a card', () {
      expect(hallWon(entry()), 'Won an SS bat');
      expect(hallWon(entry(gift: ' ')), 'Won a gift');
      expect(hallWhere(entry()), startsWith('Team B v Team C · '));
    });
  });

  group('news', () {
    late ProviderContainer container;
    late FakeDeviceNotifications device;
    late FakePushMessages push;
    late SharedPreferences prefs;

    Future<void> start({Map<String, Object> stored = const {}, bool allowed = false, bool grant = true}) async {
      SharedPreferences.setMockInitialValues(stored);
      prefs = await SharedPreferences.getInstance();
      device = FakeDeviceNotifications(allowedNow: allowed, grant: grant);
      push = FakePushMessages();
      container = ProviderContainer(
        overrides: [
          appSettingsProvider.overrideWithValue(AppSettings(prefs)),
          deviceNotificationsProvider.overrideWithValue(device),
          accountsProvider.overrideWithValue(FakeAccounts()),
          pushMessagesProvider.overrideWithValue(push),
          pushDevicesProvider.overrideWithValue(FakePushDevices()),
        ],
        retry: (_, _) => null,
      );
      addTearDown(container.dispose);
    }

    test('a phone that already allows notifications starts with it on, without asking', () async {
      await start(allowed: true);
      container.listen(newsSyncProvider, (_, _) {});
      await container.read(newsSyncProvider.future);
      await pumpEventQueue();
      expect(push.topics, {PushRegistration.newsTopic});
      expect(AppSettings(prefs).newsOn, isTrue);
      expect(device.prompts, 0);
    });

    test('any other phone is left undecided, for the offer', () async {
      await start();
      container.listen(newsSyncProvider, (_, _) {});
      await container.read(newsSyncProvider.future);
      expect(push.topics, isEmpty);
      expect(container.read(newsProvider), isNull);
    });

    test('turned off stays off, and on rejoins on each launch', () async {
      await start(stored: {AppSettings.newsKey: 'off'}, allowed: true);
      container.listen(newsSyncProvider, (_, _) {});
      await container.read(newsSyncProvider.future);
      expect(push.topics, isEmpty);

      await start(stored: {AppSettings.newsKey: 'on'});
      container.listen(newsSyncProvider, (_, _) {});
      await container.read(newsSyncProvider.future);
      expect(push.topics, {PushRegistration.newsTopic});
    });

    test('turning it on asks permission then; a refusal leaves it undecided', () async {
      await start(grant: false);
      expect(await container.read(newsProvider.notifier).set(true), notificationsOffMessage);
      expect(container.read(newsProvider), isNull);
      expect(push.topics, isEmpty);

      await start();
      expect(await container.read(newsProvider.notifier).set(true), isNull);
      expect(device.prompts, 1);
      expect(push.topics, {PushRegistration.newsTopic});
      expect(await container.read(newsProvider.notifier).set(false), isNull);
      expect(push.topics, isEmpty);
      expect(push.enabled, isFalse, reason: 'no account registered: no token kept');
    });

    test('signing out keeps the news token; with news off it is deleted', () async {
      final devices = FakePushDevices();
      SharedPreferences.setMockInitialValues({AppSettings.newsKey: 'on'});
      final settings = AppSettings(await SharedPreferences.getInstance());
      await settings.setPushRegistered(true);
      final push = FakePushMessages();
      final registration = PushRegistration(push: push, devices: devices, settings: settings, platform: 'android');
      await registration.setNews(true);
      await registration.forget();
      expect(push.topics, {PushRegistration.newsTopic}, reason: 'news needs no account');

      await settings.setNewsOn(false);
      await settings.setPushRegistered(true);
      await registration.forget();
      expect(push.enabled, isFalse);
      expect(push.topics, isEmpty);
    });
  });

  group('on screen', () {
    late FakeCloudHallOfFame hall;
    late FakeGiftClaims claims;
    late FakePushMessages push;
    late FakeDeviceNotifications device;
    late SharedPreferences prefs;

    Future<void> pump(WidgetTester tester, Widget child, {Scorer? signedIn = _winner, Map<String, Object> stored = const {}}) async {
      tester.view
        ..physicalSize = const Size(1080, 2400)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues(stored);
      prefs = await SharedPreferences.getInstance();
      push = FakePushMessages();
      device = FakeDeviceNotifications();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appSettingsProvider.overrideWithValue(AppSettings(prefs)),
          accountsProvider.overrideWithValue(FakeAccounts(signedIn: signedIn)),
          cloudHallOfFameProvider.overrideWithValue(hall),
          giftClaimsProvider.overrideWithValue(claims),
          pushMessagesProvider.overrideWithValue(push),
          deviceNotificationsProvider.overrideWithValue(device),
        ],
        child: MaterialApp(theme: AppTheme.dark(), home: Scaffold(body: SingleChildScrollView(child: child))),
      ));
      await tester.pump(_settle);
    }

    setUp(() {
      hall = FakeCloudHallOfFame();
      claims = FakeGiftClaims();
    });

    testWidgets('the Hall of fame strip shows nothing until there is someone in it', (tester) async {
      await pump(tester, const HallOfFameStrip());
      expect(find.text('HALL OF FAME'), findsNothing);
      hall.put(entry());
      hall.put(entry(id: 'a2', kind: HatTrickKind.wickets, player: 'p2', name: 'Arjun Patel', gift: 'a ₹2,000 voucher', at: DateTime.utc(2026, 11, 29)));
      await tester.pump(_settle);
      expect(find.text('HALL OF FAME'), findsOneWidget);
      expect(find.byType(HallCard), findsNWidgets(2));
      expect(find.text('Won an SS bat'), findsOneWidget);
      // Newest first.
      expect(tester.getTopLeft(find.text('Siddiq Noor Mohamed')).dx, lessThan(tester.getTopLeft(find.text('Arjun Patel')).dx));
      expect(tester.takeException(), isNull);
    });

    testWidgets('See all lists every entry', (tester) async {
      hall.put(entry());
      await pump(tester, const HallOfFameStrip());
      await tester.tap(find.text('See all'));
      await tester.pumpAndSettle();
      expect(find.text('Hall of fame'), findsOneWidget);
      expect(find.byType(HallCard), findsOneWidget);
    });

    testWidgets('the news offer shows once: Not now hides it for good', (tester) async {
      await pump(tester, const NewsOffer());
      expect(find.text('Hear about hat-trick heroes'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pump();
      expect(find.text('Hear about hat-trick heroes'), findsNothing);
      expect(AppSettings(prefs).newsOn, isFalse);
      expect(push.topics, isEmpty);
    });

    testWidgets('Turn on asks permission and joins news', (tester) async {
      await pump(tester, const NewsOffer());
      await tester.tap(find.text('Turn on'));
      await tester.pump();
      await tester.pump();
      expect(device.prompts, 1);
      expect(push.topics, {PushRegistration.newsTopic});
      expect(find.text('Hear about hat-trick heroes'), findsNothing);
    });

    testWidgets('the switch in Settings turns news on and off', (tester) async {
      await pump(tester, const NewsSwitch(), stored: {AppSettings.newsKey: 'on'});
      final tile = find.widgetWithText(SwitchListTile, 'BNP Scorer news');
      expect(tester.widget<SwitchListTile>(tile).value, isTrue);
      await tester.tap(tile);
      await tester.pump();
      expect(AppSettings(prefs).newsOn, isFalse);
      expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    });

    testWidgets('the winner sees YOU WON! and claims with a full address', (tester) async {
      hall.put(entry());
      await pump(tester, const WinsCard(playerId: 'p1', name: 'Siddiq Noor Mohamed'));
      expect(find.text('YOU WON!'), findsOneWidget);
      expect(find.textContaining('An SS bat from BNP Scorer'), findsOneWidget);
      await tester.tap(find.text('Claim your gift'));
      await tester.pumpAndSettle();
      expect(find.text('Claim an SS bat'), findsOneWidget);
      expect(find.text('+919876543210'), findsOneWidget, reason: 'the confirmed number, not typed');

      Finder field(String label) => find.widgetWithText(TextField, label);
      Future<void> send() async {
        await tester.ensureVisible(find.text('Send claim'));
        await tester.tap(find.text('Send claim'));
        await tester.pumpAndSettle();
      }

      await send();
      expect(find.text('Add your house and street.'), findsOneWidget);
      await tester.enterText(field('House and street'), '12, Church Street');
      await tester.enterText(field('Town or city'), 'Marthandam');
      await tester.enterText(field('PIN code'), '62916');
      await send();
      expect(find.text('The PIN code is six digits.'), findsOneWidget);
      expect(claims.sent, isEmpty);

      await tester.enterText(field('PIN code'), '629165');
      await tester.ensureVisible(find.text('Call'));
      await tester.tap(find.text('Call'));
      await tester.pump();
      await send();
      expect(claims.sent.single.awardId, 'a1');
      expect(claims.sent.single.reach, ReachBy.call);
      expect(claims.sent.single.address.toJson(), {
        'line1': '12, Church Street',
        'line2': null,
        'town': 'Marthandam',
        'pin': '629165',
        'state': null,
      });
      expect(find.text('Claim sent. BNP will be in touch.'), findsOneWidget);
    });

    testWidgets('a refusal from the server is shown in the sheet', (tester) async {
      hall.put(entry());
      claims.failWith = 'Only the player who won can claim this gift.';
      await pump(tester, const WinsCard(playerId: 'p1', name: 'Siddiq'));
      await tester.tap(find.text('Claim your gift'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'House and street'), '1 Main Road');
      await tester.enterText(find.widgetWithText(TextField, 'Town or city'), 'Nagercoil');
      await tester.enterText(find.widgetWithText(TextField, 'PIN code'), '629001');
      await tester.ensureVisible(find.text('Send claim'));
      await tester.tap(find.text('Send claim'));
      await tester.pumpAndSettle();
      expect(find.text('Only the player who won can claim this gift.'), findsOneWidget);
    });

    testWidgets('without a confirmed number, the claim asks for one first', (tester) async {
      hall.put(entry());
      await pump(tester, const WinsCard(playerId: 'p1', name: 'Siddiq'), signedIn: const Scorer(uid: 'u1', name: 'Siddiq'));
      await tester.tap(find.text('Claim your gift'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm your mobile number first, so BNP can reach you.'), findsOneWidget);
      await tester.ensureVisible(find.text('Send claim'));
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Send claim')).onPressed, isNull);
    });

    testWidgets('once claimed it says BNP will be in touch; once sent, on its way', (tester) async {
      hall.put(entry(claimed: true));
      await pump(tester, const WinsCard(playerId: 'p1', name: 'Siddiq'));
      expect(find.text('Claimed: BNP will be in touch.'), findsOneWidget);
      expect(find.text('Change delivery details'), findsOneWidget);
      hall.put(entry(claimed: true, giftSent: true));
      await tester.pump(_settle);
      expect(find.text('ON ITS WAY'), findsOneWidget);
      expect(find.text('Claim your gift'), findsNothing);
    });

    testWidgets('a player with no wins sees nothing', (tester) async {
      hall.put(entry(player: 'p2'));
      await pump(tester, const WinsCard(playerId: 'p1', name: 'Siddiq'));
      expect(find.text('YOU WON!'), findsNothing);
    });
  });

  test('a callable error gives its words, or a general line', () {
    expect(HttpGiftClaims.errorMessageOf('{"error":{"message":"This gift has already been sent.","status":"FAILED_PRECONDITION"}}'),
        'This gift has already been sent.');
    expect(HttpGiftClaims.errorMessageOf('<html>'), 'Could not send your claim. Try again.');
  });
}
