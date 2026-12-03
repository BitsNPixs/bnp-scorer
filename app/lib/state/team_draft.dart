import 'package:cricket_engine/cricket_engine.dart';

import '../data/ids.dart';
import '../data/team_repository.dart';
import 'team_history.dart';

/// How many players a picked team puts out when it has no last match.
const playingSize = 11;

/// One side of New match while it is being picked: the team, who plays, who
/// sits out, and the captain and keeper for this match. The parent builds
/// the [Team] from it when the match starts.
class TeamDraft {
  TeamDraft();

  /// Empty until a team is picked or named.
  String name = '';

  /// Where the team plays, from the saved team or typed for a new one.
  String? city;

  /// Who plays, in squad order.
  final players = <String>[];

  /// Saved squad members, or names added here, left out of this match.
  final sittingOut = <String>[];

  /// This match's captain and keeper, by name; null when nobody is marked.
  String? captain;
  String? keeper;

  /// Set when the team came from the saved list or a past match. Reusing its
  /// ids keeps a team and its players the same across matches.
  Team? _saved;
  var _savedPlayers = <String, Player>{};

  /// Players added by mobile number: their shared id, by the name shown here.
  final _byNumber = <String, String>{};

  /// Saved squad ids the captain linked to a player added by number, so the
  /// squad takes the shared id ([mergeIntoSquad]'s `sameAs`).
  final replacedIds = <String, String>{};

  bool get isPicked => name.trim().isNotEmpty;

  /// Everyone who could play, in squad order: playing or sitting out.
  List<String> get squad => [...players, ...sittingOut];

  /// The ids of everyone picked so far, by number or from the saved squad.
  Set<String> get pickedIds => {
        for (final p in players) ?(_byNumber[p] ?? _savedPlayers[p]?.id),
      };

  String? get savedTeamId => _saved?.id;

  /// The saved team's logo, shown while picking.
  String? get logoUrl => _saved?.logoUrl;

  bool isSaved(String player) => _savedPlayers.containsKey(player);

  /// The id a squad member had in the saved team, if any.
  String? savedIdOf(String player) => _savedPlayers[player]?.id;

  /// The squad names who played the team's latest match, or null when it has
  /// none on this phone.
  Set<String>? lastXiIn(TeamHistory? history) {
    if (history == null || savedTeamId == null) return null;
    return {
      for (final p in squad)
        if (history.lastXi.contains(savedIdOf(p))) p,
    };
  }

  /// A copy to change on the picking screens, kept apart until Done.
  TeamDraft copy() => TeamDraft()..copyFrom(this);

  void copyFrom(TeamDraft other) {
    name = other.name;
    city = other.city;
    players
      ..clear()
      ..addAll(other.players);
    sittingOut
      ..clear()
      ..addAll(other.sittingOut);
    captain = other.captain;
    keeper = other.keeper;
    _saved = other._saved;
    _savedPlayers = {...other._savedPlayers};
    _byNumber
      ..clear()
      ..addAll(other._byNumber);
    replacedIds
      ..clear()
      ..addAll(other.replacedIds);
  }

  /// Puts a player found by number in the team under [name]: their own name,
  /// or the name of the squad member the captain said they are.
  void addByNumber(String name, String id) {
    final old = _savedPlayers[name];
    if (old != null && old.id != id) replacedIds[old.id] = id;
    _byNumber[name] = id;
    sittingOut.remove(name);
    if (!players.contains(name)) players.add(name);
  }

  /// Adds a player by name to those playing, bringing them back from the
  /// bench if they sat out.
  void addPlayer(String player) {
    sittingOut.remove(player);
    players.add(player);
  }

  /// Tops the eleven up with stand-ins (Player 1, Player 2, ...) for a quick
  /// game; stand-ins are never saved to the squad.
  void fillTo(int size) {
    var n = 1;
    while (players.length < size) {
      final candidate = placeholderPlayerName(n);
      if (!squad.contains(candidate)) players.add(candidate);
      n++;
    }
  }

  /// Puts [player] in or out of the eleven. [order] is the squad order to
  /// keep the playing list in.
  void setPlaying(String player, bool playing, List<String> order) {
    if (playing) {
      sittingOut.remove(player);
      if (!players.contains(player)) players.add(player);
    } else {
      players.remove(player);
      if (!sittingOut.contains(player)) sittingOut.add(player);
      if (captain == player) captain = null;
      if (keeper == player) keeper = null;
    }
    _sortBy(order);
  }

  /// Exactly [picked] play, everyone else in the squad sits out.
  void playOnly(Set<String> picked, List<String> order) {
    final everyone = squad;
    players
      ..clear()
      ..addAll(everyone.where(picked.contains));
    sittingOut
      ..clear()
      ..addAll(everyone.where((p) => !picked.contains(p)));
    if (!picked.contains(captain)) captain = null;
    if (!picked.contains(keeper)) keeper = null;
    _sortBy(order);
  }

  void _sortBy(List<String> order) {
    int at(String p) {
      final i = order.indexOf(p);
      return i < 0 ? order.length : i;
    }

    players.sort((a, b) => at(a).compareTo(at(b)));
    sittingOut.sort((a, b) => at(a).compareTo(at(b)));
  }

  void _useIdsOf(Team team) {
    _saved = team;
    _savedPlayers = {for (final p in team.players) p.name: p};
  }

  /// Treats a typed name as the saved team of that name. [otherTeamId] may
  /// already be playing as that team, and a team cannot play itself.
  void linkByName(List<Team> saved, String? otherTeamId) {
    if (savedTeamId != null) return;
    final typed = name.trim().toLowerCase();
    final match = saved.where((t) => t.name.toLowerCase() == typed && t.id != otherTeamId);
    if (match.isNotEmpty) _useIdsOf(match.first);
  }

  /// Fills the side from [team]. Those in [lastXi] (player ids) play when at
  /// least two of them are still in the squad; otherwise the first eleven
  /// do. Everyone else sits out.
  void load(Team team, {Set<String> lastXi = const {}}) {
    _useIdsOf(team);
    _byNumber.clear();
    replacedIds.clear();
    name = team.name;
    city = team.city;
    final again = team.players.where((p) => lastXi.contains(p.id)).length >= 2;
    final names = [for (final p in team.players) p.name];
    final playing = again
        ? [for (final p in team.players) if (lastXi.contains(p.id)) p.name]
        : names.take(playingSize).toList();
    players
      ..clear()
      ..addAll(playing);
    sittingOut
      ..clear()
      ..addAll(names.where((n) => !playing.contains(n)));
    String? nameOf(String? id) => id == null ? null : team.playerById(id)?.name;
    captain = nameOf(team.captainId);
    keeper = nameOf(team.keeperId);
    if (!players.contains(captain)) captain = null;
    if (!players.contains(keeper)) keeper = null;
  }

  /// A new team with nobody in it yet, called [teamName], playing in
  /// [teamCity] when given.
  void startNew(String teamName, {String? teamCity}) {
    _saved = null;
    _savedPlayers = {};
    _byNumber.clear();
    replacedIds.clear();
    name = teamName.trim();
    city = (teamCity?.trim().isEmpty ?? true) ? null : teamCity!.trim();
    players.clear();
    sittingOut.clear();
    captain = null;
    keeper = null;
  }

  Team build() {
    // Taken out as used, so a repeated name still gets its own id.
    final known = {..._savedPlayers};
    Player playerFor(String name) {
      final saved = known.remove(name);
      final shared = _byNumber[name];
      if (shared == null) return saved ?? Player(id: newId(), name: name);
      return Player(id: shared, name: name, role: saved?.role);
    }

    String? linked(String? id) => replacedIds[id] ?? id;
    final built = [for (final p in players) playerFor(p)];
    String? idOf(String? name) => built.where((p) => p.name == name).firstOrNull?.id;
    return Team(
      id: savedTeamId ?? newId(),
      name: name.trim(),
      players: built,
      captainId: idOf(captain),
      viceCaptainId: linked(_saved?.viceCaptainId),
      keeperId: idOf(keeper),
      logoUrl: _saved?.logoUrl,
      city: city,
    );
  }
}

/// The most overs one bowler may bowl when New match's limit is on: a fifth
/// of the innings, rounded up.
int maxBowlerOversFor(int overs) => (overs / 5).ceil();

/// Why New match cannot start yet, in words for the Start button, or null
/// when it can: both teams named, and differently; two players a side at
/// least; and, with [limitBowlerOvers], enough bowlers in the smaller side
/// to bowl the [overs] at [maxBowlerOversFor] each.
String? startBlocker({
  required String teamA,
  required String teamB,
  required int playersA,
  required int playersB,
  required int overs,
  required bool limitBowlerOvers,
}) {
  final a = teamA.trim();
  final b = teamB.trim();
  if (a.isEmpty || b.isEmpty) return 'Pick both teams';
  if (a.toLowerCase() == b.toLowerCase()) return 'Team names must be different';
  if (playersA < 2 || playersB < 2) return 'Add at least 2 players per team';
  if (limitBowlerOvers) {
    final each = maxBowlerOversFor(overs);
    final fewest = playersA < playersB ? playersA : playersB;
    if (fewest * each < overs) return 'Too few bowlers for $each overs each: add players or remove the limit';
  }
  return null;
}
