import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/team_repository.dart';
import '../widgets/surface_panel.dart';
import '../widgets/leave_team_sheet.dart';
import '../data/cloud_teams.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/format.dart';
import '../widgets/avatars.dart';
import '../widgets/match_card.dart';
import '../widgets/stat_widgets.dart';
import 'player_profile_screen.dart';
import 'scoring_screen.dart';
import 'team_edit_screen.dart';
import 'team_stats_screen.dart';
import 'watch_match_screen.dart';

/// Opens a team's page: one found by search, or one on this phone.
Future<void> openTeamPage(BuildContext context, Team team, {String? ownerName}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => TeamPageScreen(team: team, ownerName: ownerName),
  ),
);

/// Anyone's team, read-only: who keeps it, its squad (each player opens
/// their profile), its record and top players, and its matches, from this
/// phone and everyone's published matches. A team not on this phone can be
/// added to it, as a linked copy, to play with.
class TeamPageScreen extends ConsumerWidget {
  const TeamPageScreen({super.key, required this.team, this.ownerName});

  /// The team as found; the copy on this phone, once there, wins.
  final Team team;

  /// Who keeps the team, for a team found by search.
  final String? ownerName;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final sharing = ref.read(teamSharingProvider);
    if (sharing == null) return;
    // The latest copy, with its owner; the team as found if it cannot be read.
    final asFound = PublishedTeam(team: team, ownerUid: '', ownerName: ownerName ?? 'A captain');
    PublishedTeam latest;
    try {
      latest = await ref.read(publishedTeamProvider(team.id).future) ?? asFound;
    } on Object {
      latest = asFound;
    }
    try {
      await sharing.addTeam(latest);
    } on Object catch (e) {
      if (context.mounted) showMessage(context, 'Could not add the team: $e', isError: true);
      return;
    }
    if (!context.mounted) return;
    ref.invalidate(savedTeamsProvider);
    showMessage(context, 'Added ${team.name} to your teams.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedTeamsProvider).value ?? const <Team>[];
    final onPhone = saved.where((t) => t.id == team.id).firstOrNull;
    // The signed-in player, when the published squad has them and someone
    // else keeps the team: they may leave it.
    final me = ref.watch(myLiveProfileProvider);
    final published = ref.watch(publishedTeamProvider(team.id)).value;
    final justLeft = ref.watch(leftTeamsProvider).contains(team.id);
    final member = me != null &&
        published != null &&
        !justLeft &&
        published.team.hasPlayer(me.id) &&
        published.ownerUid != ref.watch(scorerProvider).value?.uid;
    final latest = onPhone ?? published?.team ?? team;
    // Left a moment ago: off the squad here before the server's copy says so.
    final shown = justLeft && me != null ? withoutPlayers(latest, {me.id}) : latest;
    final sharing = ref.watch(teamSharingProvider);
    final copyOf = sharing?.linkedOwnerOf(team.id);
    final keeper = onPhone == null ? ownerName : copyOf;
    final byLine = [?shown.city, if (keeper != null) 'by $keeper' else if (onPhone != null) 'Your team'].join(' · ');
    final text = Theme.of(context).textTheme;

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(shown.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  TeamBadge(name: shown.name, size: 56, logoUrl: shown.logoUrl),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          shown.name.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: scoreStyle(24, weight: FontWeight.w800),
                        ),
                        Text(
                          [plural(shown.players.length, 'player'), if (byLine.isNotEmpty) byLine].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (member)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: _MemberStrip(onLeave: () => leaveTeam(context, ref, team: published, me: me)),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: SizedBox(
                width: double.infinity,
                child: onPhone != null
                    ? OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => TeamEditScreen(team: onPhone)),
                        ),
                        icon: const Icon(Icons.edit_rounded, size: 18),
                        label: const Text('Edit team'),
                      )
                    : sharing == null
                        ? const SizedBox.shrink()
                        : FilledButton.icon(
                            onPressed: () => _add(context, ref),
                            icon: const Icon(Icons.group_add_rounded, size: 18),
                            label: const Text('Add to my teams'),
                          ),
              ),
            ),
            const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [Tab(text: 'Squad'), Tab(text: 'Stats'), Tab(text: 'Matches')],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _Squad(team: shown, youId: member ? me.id : null),
                  _Stats(teamId: team.id),
                  _Matches(teamId: team.id),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "You're in this team", with the way out, for a player on its squad.
class _MemberStrip extends StatelessWidget {
  const _MemberStrip({required this.onLeave});

  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return SurfacePanel(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          Icon(Icons.check_circle_outline_rounded, color: scheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "You're in this team",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  'You hear when it plays',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: scheme.error, minimumSize: const Size(0, 44)),
            onPressed: onLeave,
            child: const Text('Leave team'),
          ),
        ],
      ),
    );
  }
}

class _Squad extends StatelessWidget {
  const _Squad({required this.team, this.youId});

  final Team team;

  /// The signed-in player's own id, when they are on this squad.
  final String? youId;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
    children: [
      for (final player in team.players)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: PlayerAvatar(name: player.name),
          title: Text(player.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            [
              if (player.id == youId) 'You',
              if (player.id == team.captainId) 'Captain',
              if (player.id == team.viceCaptainId) 'Vice-captain',
              if (player.id == team.keeperId) 'Wicket-keeper',
              ?player.role?.label,
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => openPlayer(context, player.id),
        ),
    ],
  );
}

/// The note under a list when the cloud could not be read.
Widget _cloudNote(BuildContext context) => Padding(
  padding: const EdgeInsets.only(top: 8),
  child: Text(
    'Only this phone\'s matches: everyone\'s could not be read.',
    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
  ),
);

class _Stats extends ConsumerWidget {
  const _Stats({required this.teamId});

  final String teamId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (ref.watch(teamMatchesProvider(teamId))) {
    AsyncData(:final value) => () {
      final book = computeStats(value.matches.map((m) => m.state));
      final stats = book.teams.where((t) => t.teamId == teamId).firstOrNull;
      if (stats == null) return const StatsEmpty(message: 'No finished matches for this team yet.');
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [...teamStatsSections(context, book, stats), if (value.cloudMissed) _cloudNote(context)],
      );
    }(),
    AsyncError() => const StatsEmpty(message: 'Could not load this team\'s matches.'),
    _ => const Center(child: CircularProgressIndicator()),
  };
}

class _Matches extends ConsumerWidget {
  const _Matches({required this.teamId});

  final String teamId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (ref.watch(teamMatchesProvider(teamId))) {
    AsyncData(:final value) =>
      value.matches.isEmpty
          ? const StatsEmpty(message: 'No matches for this team yet.')
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final m in value.matches.reversed) ...[
                  MatchCard(
                    summary: (record: m.record, state: m.state),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            m.onPhone ? ScoringScreen(matchId: m.record.id) : WatchMatchScreen(matchId: m.record.id),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (value.cloudMissed) _cloudNote(context),
              ],
            ),
    AsyncError() => const StatsEmpty(message: 'Could not load this team\'s matches.'),
    _ => const Center(child: CircularProgressIndicator()),
  };
}
