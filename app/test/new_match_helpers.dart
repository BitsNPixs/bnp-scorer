import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Steps through New match's team slots the way a scorer does, for every
/// test that starts a match.

const _step = Duration(milliseconds: 400);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(_step);
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await _settle(tester);
}

/// Taps the Home or Away slot on New match.
Future<void> openSlot(WidgetTester tester, String side) =>
    _tap(tester, find.byKey(ValueKey('slot:$side'), skipOffstage: false));

/// Picks the saved team called [team] for [side] and taps Done on its
/// eleven, leaving it as it opened.
Future<void> pickSavedTeam(WidgetTester tester, String side, String team) async {
  await openSlot(tester, side);
  await _tap(tester, find.text(team));
  await tapDone(tester);
}

/// Taps Done on the playing eleven.
Future<void> tapDone(WidgetTester tester) => _tap(tester, find.textContaining('Done ·'));

/// Starts a new team called [name] for [side] from the picker's New tab and
/// leaves its eleven open.
Future<void> startNewTeam(WidgetTester tester, String side, String name) async {
  await openSlot(tester, side);
  await _tap(tester, find.text('New'));
  await tester.enterText(find.byKey(const ValueKey('new-team-name')), name);
  await tester.pump();
  await _tap(tester, find.text('Next: players'));
}

/// Types a player into the open eleven.
Future<void> typePlayer(WidgetTester tester, String name) async {
  final field = find.widgetWithText(TextField, 'Add player name');
  await tester.ensureVisible(field);
  await tester.enterText(field, name);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump(_step);
}

/// A new team for [side] with [players] typed in, Done tapped.
Future<void> typeTeam(WidgetTester tester, String side, String name, List<String> players) async {
  await startNewTeam(tester, side, name);
  for (final p in players) {
    await typePlayer(tester, p);
  }
  await tapDone(tester);
}

/// Taps Start match.
Future<void> tapStart(WidgetTester tester) => _tap(tester, find.text('Start match'));
