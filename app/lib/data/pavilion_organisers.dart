import 'package:cricket_engine/cricket_engine.dart';

import 'cloud_cups.dart';
import 'cloud_teams.dart';

/// The owner id a deleted account's cups are left under (the Function
/// `deleteMyAccount`, `cloud/functions/src/account.ts`). Never listed as an
/// organiser: nobody is behind it any more.
const deletedOwnerUid = 'deleted';

/// Someone who runs cups, as their published cups show them: nothing is
/// listed or typed, so every number is real (Pavilion rule).
class Organiser {
  Organiser({required this.uid, required this.name, required List<PublishedTournament> cups})
      : cups = List.unmodifiable(cups);

  final String uid;
  final String name;

  /// Most recent first: the latest game played or planned, else when made.
  final List<PublishedTournament> cups;

  /// The towns their cups name, most cups first.
  late final List<String> towns = () {
    final counts = <String, int>{};
    for (final c in cups) {
      if (c.tournament.city case final city?) counts[city] = (counts[city] ?? 0) + 1;
    }
    return (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).map((e) => e.key).toList();
  }();

  /// Teams entered across their cups.
  int get teams => cups.fold(0, (sum, c) => sum + c.tournament.teams.length);

  /// When their latest cup was last on, or is next on.
  DateTime get lastActive => activeOf(cups.first.tournament);

  /// Words for search: their name and towns.
  late final List<String> searchTokens = searchTokensFor([name, ...towns]);
}

/// A cup's latest day: its last scheduled game, or when it was made.
DateTime activeOf(Tournament t) => t.dateRange?.last ?? t.createdAt;

/// Cups newest first, by [activeOf].
List<PublishedTournament> newestCupsFirst(Iterable<PublishedTournament> cups) =>
    cups.toList()..sort((a, b) => activeOf(b.tournament).compareTo(activeOf(a.tournament)));

/// One [Organiser] per account in [cups], the most recently active first.
/// Cups of deleted accounts are left out.
List<Organiser> organisersOf(Iterable<PublishedTournament> cups) {
  final byOwner = <String, List<PublishedTournament>>{};
  for (final c in cups) {
    if (c.ownerUid == deletedOwnerUid) continue;
    byOwner.putIfAbsent(c.ownerUid, () => []).add(c);
  }
  final organisers = [
    for (final MapEntry(key: uid, value: theirs) in byOwner.entries)
      () {
        final sorted = newestCupsFirst(theirs);
        // The name on their latest cup, in case they changed it.
        return Organiser(uid: uid, name: sorted.first.ownerName, cups: sorted);
      }(),
  ];
  return organisers..sort((a, b) => b.lastActive.compareTo(a.lastActive));
}

/// Organisers whose name or town matches [query]; all of them for a blank one.
List<Organiser> searchOrganisers(List<Organiser> organisers, String query) =>
    query.trim().isEmpty ? organisers : [for (final o in organisers) if (tokensMatch(o.searchTokens, query)) o];
