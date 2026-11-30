import 'package:cricket_engine/cricket_engine.dart';

/// Storage boundary for saved squads, kept apart from matches. A match holds
/// its own copy of the teams, so editing a squad never changes past scorecards.
abstract interface class TeamRepository {
  /// Sorted by name. Unreadable records are skipped.
  Future<List<Team>> loadAll();

  Future<void> save(Team team);

  Future<void> delete(String id);
}

final _placeholderName = RegExp(r'^Player \d+$');

/// The stand-in name "Fill to 11" gives a player.
String placeholderPlayerName(int number) => 'Player $number';

/// The squad to store after [played] takes the field, or null if there is
/// nothing worth keeping. Everyone in the saved squad stays, including players
/// who sat this match out, and newcomers join at the end. A team typed with a
/// saved team's name is treated as that team. [sameAs] maps a squad
/// member's old id to the shared id of the player the captain linked them to
/// by mobile number; the member keeps their name and role, and captaincy and
/// the gloves follow.
Team? mergeIntoSquad(List<Team> saved, Team played, {Map<String, String> sameAs = const {}}) {
  final name = played.name.toLowerCase();
  final existing = saved.where((t) => t.id == played.id).firstOrNull ??
      saved.where((t) => t.name.toLowerCase() == name).firstOrNull;
  String? linked(String? id) => sameAs[id] ?? id;
  final squad = <Player>[
    for (final p in existing?.players ?? const <Player>[]) Player(id: linked(p.id)!, name: p.name, role: p.role),
  ];
  bool inSquad(Player p) => squad.any((s) => s.id == p.id || s.name == p.name);
  for (final player in played.players) {
    if (!_placeholderName.hasMatch(player.name) && !inSquad(player)) squad.add(player);
  }
  if (squad.length < 2) return null;
  return Team(
    id: existing?.id ?? played.id,
    name: played.name,
    players: squad,
    captainId: linked(existing?.captainId) ?? played.captainId,
    viceCaptainId: linked(existing?.viceCaptainId) ?? played.viceCaptainId,
    keeperId: linked(existing?.keeperId) ?? played.keeperId,
    logoUrl: existing?.logoUrl ?? played.logoUrl,
    city: existing?.city ?? played.city,
  );
}

/// A linked copy brought up to date with [original]: its squad, leaders,
/// name, city and logo, plus the players added on this phone. [fromOwner]
/// holds the ids the copy last took from the owner, so a player the owner
/// has since removed goes too; anyone else not in [original] (matched by id,
/// then name) was added here and stays.
Team refreshedCopy(Team copy, Team original, {Set<String> fromOwner = const {}}) {
  bool inOriginal(Player p) =>
      fromOwner.contains(p.id) || original.players.any((o) => o.id == p.id || o.name == p.name);
  return Team(
    id: original.id,
    name: original.name,
    players: [...original.players, ...copy.players.where((p) => !inOriginal(p))],
    captainId: original.captainId,
    viceCaptainId: original.viceCaptainId,
    keeperId: original.keeperId,
    logoUrl: original.logoUrl,
    city: original.city,
  );
}
