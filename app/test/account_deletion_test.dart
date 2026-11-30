import 'package:bnp_scorer/data/accounts.dart';
import 'package:bnp_scorer/data/app_settings.dart';
import 'package:bnp_scorer/screens/settings_screen.dart';
import 'package:bnp_scorer/state/providers.dart';
import 'package:bnp_scorer/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

const _settle = Duration(milliseconds: 400);
const _asha = Scorer(uid: 'u1', name: 'Asha Scorer');

void main() {
  setUpAll(() => AppFonts.useGoogleFonts = false);

  late FakeAccounts accounts;
  late FakeAccountDeletion deletion;
  late FakePhotoStore photos;

  setUp(() {
    accounts = FakeAccounts(signedIn: _asha);
    deletion = FakeAccountDeletion(accounts);
    photos = FakePhotoStore();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(_settle);
    }
  }

  Future<void> pump(WidgetTester tester, {bool withDeletion = true}) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appSettingsProvider.overrideWithValue(AppSettings(prefs)),
        accountsProvider.overrideWithValue(accounts),
        photoStoreProvider.overrideWithValue(photos),
        if (withDeletion) accountDeletionProvider.overrideWithValue(deletion),
      ],
      child: MaterialApp(theme: AppTheme.light(), home: const SettingsScreen()),
    ));
    await settle(tester);
    await tester.tap(find.text('My account'));
    await settle(tester);
  }

  Future<void> openDelete(WidgetTester tester) async {
    await tester.tap(find.text('Delete my account'));
    await settle(tester);
  }

  FilledButton button(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Delete my account forever'));

  testWidgets('says what goes and what stays, and waits for DELETE to be typed', (tester) async {
    await pump(tester);
    await openDelete(tester);
    expect(find.textContaining('Your sign-in, your player profile'), findsOneWidget);
    expect(find.textContaining('say "A scorer" instead of your name'), findsOneWidget);
    expect(find.textContaining('Everything on this phone'), findsOneWidget);
    expect(button(tester).onPressed, isNull);

    await tester.enterText(find.byKey(const ValueKey('delete-confirm')), 'delet');
    await tester.pump();
    expect(button(tester).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('delete-confirm')), 'delete');
    await tester.pump();
    expect(button(tester).onPressed, isNotNull, reason: 'any case');
    expect(tester.takeException(), isNull);
  });

  testWidgets('deleting removes the photos, then the account, signs out and goes back', (tester) async {
    await pump(tester);
    await openDelete(tester);
    await tester.enterText(find.byKey(const ValueKey('delete-confirm')), 'DELETE');
    await tester.pump();
    await tester.tap(find.text('Delete my account forever'));
    await settle(tester);

    expect(photos.removedAll, isTrue);
    expect(deletion.calls, 1);
    expect(accounts.current, isNull);
    expect(find.text('Your account is deleted. The matches on this phone stay here.'), findsOneWidget);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Use Google'), findsOneWidget, reason: 'signed out, back on Settings');
  });

  testWidgets('when the cloud cannot be reached, nothing is signed out and it can be tried again', (tester) async {
    deletion.fail = true;
    await pump(tester);
    await openDelete(tester);
    await tester.enterText(find.byKey(const ValueKey('delete-confirm')), 'DELETE');
    await tester.pump();
    await tester.tap(find.text('Delete my account forever'));
    await settle(tester);

    expect(find.textContaining('Could not reach BNP Scorer'), findsOneWidget);
    expect(accounts.current, isNotNull);
    expect(button(tester).onPressed, isNotNull, reason: 'try again');
  });

  testWidgets('if the photos cannot be removed, the account is not touched', (tester) async {
    photos.failWith = 'Could not reach the photo service.';
    await pump(tester);
    await openDelete(tester);
    await tester.enterText(find.byKey(const ValueKey('delete-confirm')), 'DELETE');
    await tester.pump();
    await tester.tap(find.text('Delete my account forever'));
    await settle(tester);

    expect(find.text('Could not reach the photo service.'), findsOneWidget);
    expect(deletion.calls, 0);
    expect(accounts.current, isNotNull);
  });

  testWidgets('without the cloud there is no Delete my account', (tester) async {
    await pump(tester, withDeletion: false);
    expect(find.text('Delete my account'), findsNothing);
  });
}
