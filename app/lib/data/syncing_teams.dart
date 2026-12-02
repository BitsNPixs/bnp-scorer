import 'dart:convert';

import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'accounts.dart';
import 'cloud_teams.dart';
import 'syncing_match_repository.dart';
import 'team_repository.dart';

/// A team's place in the cloud: shared invites, search, and copies of other
/// scorers' teams. Null without the cloud.
abstract interface class TeamSharing {
  /// True once this phone has shared the team's invite.
  bool isShared(String teamId);

  /// Publishes [team] so players can find it by its join code; from then on
  /// every save keeps the shared copy in step. Awaited, so the code works
  /// before the invite goes out. Throws when signed out or offline.
  Future<void> share(Team team);

  /// True when the owner keeps the team out of search.
  bool isHidden(String teamId);

  /// Keeps [team] out of search, or lists it again. A hidden team whose
  /// invite was shared stays readable by its join code.
  Future<void> setHidden(Team team, bool hidden);

  /// The owner's name when [teamId] is a copy of another scorer's team, or
  /// null for this scorer's own team.
  String? linkedOwnerOf(String teamId);

  /// Saves [found] to this phone's teams with its own team and player ids,
  /// so the players' careers stay one. Another scorer's team becomes a
  /// linked copy; the signed-in scorer's own team is simply theirs.
  Future<Team> addTeam(PublishedTeam found);

  /// Brings a linked copy up to date with its original, keeping players
  /// added on this phone. Null when the original is gone. Throws offline.
  Future<Team?> refreshLinked(String teamId);

  /// Drops the players who left this scorer's published teams from the
  /// squads on this phone, and notes their names for [leftNotes]. True when
  /// a squad changed. A team that cannot be read (offline) waits for the
  /// next run.
  Future<bool> applyLeaves();

  /// The players who left [teamId] since its captain last looked.
  List<String> leftNotes(String teamId);

  /// The captain has seen who left [teamId].
  Future<void> clearLeftNotes(String teamId);
}

/// Saved squads live on the phone. While a scorer is signed in, their own
/// teams are also published, listed in search unless hidden, like
/// [SyncingMatchRepository] does for matches. Copies of other scorers'
/// teams are never published: only an owner changes a team.
class SyncingTeamRepository implements TeamRepository, TeamSharing {
  SyncingTeamRepository(this._local, this._cloud, this._accounts, this._prefs);

  /// The teams this phone has shared.
  static const sharedKey = 'bnp_scorer.sharedTeamIds';

  /// The teams their owner keeps out of search.
  static const hiddenKey = 'bnp_scorer.hiddenTeamIds';

  /// Copies of other scorers' teams: a JSON map of team id to the owner's
  /// name and the player ids last taken from them (`{"owner": ..., "ids": [...]}`).
  static const linkedKey = 'bnp_scorer.linkedTeams';

  /// The accounts whose teams on this phone have been published once.
  static const publishedKey = 'bnp_scorer.teamsPublished';

  /// Who left each team, for its captain to see: a JSON map of team id to
  /// names.
  static const leftNotesKey = 'bnp_scorer.teamLeftNotes';

  final TeamRepository _local;
  final CloudTeams _cloud;
  final Accounts _accounts;
  final SharedPreferences _prefs;

  List<String> _list(String key) => _prefs.getStringList(key) ?? const [];

  Future<void> _setIn(String key, String id, bool member) async {
    final now = _list(key);
    if (now.contains(id) == member) return;
    await _prefs.setStringList(
      key,
      member
          ? [...now, id]
          : [
              for (final s in now)
                if (s != id) s,
            ],
    );
  }

  Map<String, Map<String, Object?>> get _linked {
    final raw = _prefs.getString(linkedKey);
    if (raw == null) return const {};
    try {
      return (jsonDecode(raw) as Map<String, Object?>).map((k, v) => MapEntry(k, v! as Map<String, Object?>));
    } on Object catch (e) {
      debugPrint('Unreadable linked teams: $e');
      return const {};
    }
  }

  /// Marks [team] as a copy of [owner]'s team, or as this scorer's own when
  /// [owner] is null.
  Future<void> _setLinked(Team team, String? owner) => _unlink(team.id, keep: owner == null ? null : {
        'owner': owner,
        'ids': [for (final p in team.players) p.id],
      });

  Future<void> _unlink(String id, {Map<String, Object?>? keep}) async {
    final next = {..._linked};
    if (keep == null) {
      next.remove(id);
    } else {
      next[id] = keep;
    }
    await _prefs.setString(linkedKey, jsonEncode(next));
  }

  @override
  bool isShared(String teamId) => _list(sharedKey).contains(teamId);

  @override
  bool isHidden(String teamId) => _list(hiddenKey).contains(teamId);

  @override
  String? linkedOwnerOf(String teamId) => _linked[teamId]?['owner'] as String?;

  /// Whether a save of [teamId] by [scorer] goes to the cloud.
  bool _publishes(String teamId, Scorer? scorer) =>
      scorer != null && linkedOwnerOf(teamId) == null && (!isHidden(teamId) || isShared(teamId));

  Future<void> _publish(Team team, Scorer scorer) => _cloud.publishTeam(team, scorer, listed: !isHidden(team.id));

  @override
  Future<void> share(Team team) async {
    final scorer = _accounts.current;
    if (scorer == null) throw const AccountsException('Sign in from Settings to invite players.');
    await _publish(team, scorer);
    await _setIn(sharedKey, team.id, true);
  }

  @override
  Future<void> setHidden(Team team, bool hidden) async {
    await _setIn(hiddenKey, team.id, hidden);
    final scorer = _accounts.current;
    if (scorer == null || linkedOwnerOf(team.id) != null) return;
    if (hidden && !isShared(team.id)) {
      sendInBackground(_cloud.unpublishTeam(team.id), 'Hiding team ${team.id}');
    } else {
      sendInBackground(_publish(team, scorer), 'Listing team ${team.id}');
    }
  }

  @override
  Future<Team> addTeam(PublishedTeam found) async {
    final team = found.team;
    final mine = found.ownerUid == _accounts.current?.uid;
    await _local.save(team);
    await _setLinked(team, mine ? null : found.ownerName);
    return team;
  }

  @override
  Future<Team?> refreshLinked(String teamId) async {
    final found = await _cloud.teamById(teamId);
    if (found == null) return null;
    final local = (await _local.loadAll()).where((t) => t.id == teamId).firstOrNull;
    final fromOwner = {...?(_linked[teamId]?['ids'] as List<Object?>?)?.whereType<String>()};
    final team = local == null ? found.team : refreshedCopy(local, found.team, fromOwner: fromOwner);
    await _local.save(team);
    await _setLinked(found.team, found.ownerName);
    return team;
  }

  /// Publishes every own team on this phone once for [scorer], so teams
  /// saved before search existed, or while signed out, can be found. A
  /// failure leaves it to run again next time.
  Future<void> publishAll(Scorer scorer) async {
    final done = _list(publishedKey);
    if (done.contains(scorer.uid)) return;
    try {
      for (final team in await _local.loadAll()) {
        if (_publishes(team.id, scorer)) await _publish(team, scorer);
      }
      await _prefs.setStringList(publishedKey, [...done, scorer.uid]);
    } on Object catch (e) {
      debugPrint('Publishing teams failed: $e');
    }
  }

  Map<String, List<String>> get _leftNotes {
    final raw = _prefs.getString(leftNotesKey);
    if (raw == null) return const {};
    try {
      return (jsonDecode(raw) as Map<String, Object?>)
          .map((k, v) => MapEntry(k, (v! as List<Object?>).whereType<String>().toList()));
    } on Object catch (e) {
      debugPrint('Unreadable notes of who left: $e');
      return const {};
    }
  }

  @override
  List<String> leftNotes(String teamId) => _leftNotes[teamId] ?? const [];

  @override
  Future<void> clearLeftNotes(String teamId) async {
    final next = {..._leftNotes}..remove(teamId);
    await _prefs.setString(leftNotesKey, jsonEncode(next));
  }

  @override
  Future<bool> applyLeaves() async {
    final scorer = _accounts.current;
    if (scorer == null) return false;
    var changed = false;
    for (final team in await _local.loadAll()) {
      if (!_publishes(team.id, scorer)) continue;
      try {
        final left = await _cloud.leaves(team.id);
        if (left.isEmpty) continue;
        final gone = {for (final l in left) l.playerId};
        final kept = withoutPlayers(team, gone);
        if (!identical(kept, team)) {
          // Saved (and so published) before the records go: until then the
          // server keeps the leavers off the published squad.
          await save(kept);
          final names = [
            for (final p in team.players)
              if (!kept.hasPlayer(p.id)) p.name,
          ];
          await _prefs.setString(leftNotesKey, jsonEncode({..._leftNotes, team.id: [...leftNotes(team.id), ...names]}));
          changed = true;
        }
        for (final l in left) {
          // One the squad could not lose (it would have one player) waits.
          if (!kept.hasPlayer(l.playerId)) await _cloud.dismissLeave(team.id, l.playerId);
        }
      } on Object catch (e) {
        debugPrint('Applying who left team ${team.id} failed: $e');
      }
    }
    return changed;
  }

  @override
  Future<List<Team>> loadAll() => _local.loadAll();

  @override
  Future<void> save(Team team) async {
    await _local.save(team);
    final scorer = _accounts.current;
    if (_publishes(team.id, scorer)) {
      sendInBackground(_publish(team, scorer!), 'Publishing team ${team.id}');
    }
  }

  @override
  Future<void> delete(String id) async {
    await _local.delete(id);
    final own = linkedOwnerOf(id) == null;
    await _setIn(sharedKey, id, false);
    await _setIn(hiddenKey, id, false);
    await _unlink(id);
    await clearLeftNotes(id);
    if (own && _accounts.current != null) sendInBackground(_cloud.unpublishTeam(id), 'Unpublishing team $id');
  }
}
