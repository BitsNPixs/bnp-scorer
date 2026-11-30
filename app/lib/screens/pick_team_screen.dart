import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/providers.dart';
import '../state/team_draft.dart';
import '../state/team_history.dart';
import '../ui/feedback.dart';
import '../ui/format.dart';
import '../ui/inputs.dart';
import '../widgets/avatars.dart';
import '../widgets/join_team_sheet.dart';
import 'playing_xi_screen.dart';

/// Picks the team for one side of New match, then its eleven, and fills
/// [draft] once the scorer taps Done. Returns whether it did.
/// [side] names the slot ("Home" or "Away"); the team already on the other
/// side ([otherTeamId], [otherName]) cannot be picked again.
Future<bool> pickTeam(
  BuildContext context, {
  required TeamDraft draft,
  required String side,
  String? otherTeamId,
  String? otherName,
}) async {
  final done = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => PickTeamScreen(draft: draft, side: side, otherTeamId: otherTeamId, otherName: otherName),
    ),
  );
  return done ?? false;
}

/// Opens the eleven of a side already picked, and keeps the changes only on
/// Done. Returns whether it did.
Future<bool> editPlayingXi(BuildContext context, WidgetRef ref, TeamDraft draft) async {
  // Read straight from storage: nothing on New match keeps the provider alive.
  final histories = teamHistories(await ref.read(matchRepositoryProvider).loadAll());
  if (!context.mounted) return false;
  final working = draft.copy();
  final lastXi = working.lastXiIn(histories[working.savedTeamId]);
  final done = await showPlayingXi(context, working, lastXi: lastXi);
  if (done) draft.copyFrom(working);
  return done;
}

class PickTeamScreen extends ConsumerStatefulWidget {
  const PickTeamScreen({super.key, required this.draft, required this.side, this.otherTeamId, this.otherName});

  final TeamDraft draft;
  final String side;
  final String? otherTeamId;
  final String? otherName;

  @override
  ConsumerState<PickTeamScreen> createState() => _PickTeamScreenState();
}

class _PickTeamScreenState extends ConsumerState<PickTeamScreen> {
  final _search = TextEditingController();
  final _newName = TextEditingController();

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    _newName.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    _newName.dispose();
    super.dispose();
  }

  /// Fills a working copy from [team], opens its eleven, and on Done hands
  /// it back to New match.
  Future<void> _choose(Team team, Map<String, TeamHistory> histories) async {
    final history = histories[team.id];
    final working = TeamDraft()..load(team, lastXi: history?.lastXi ?? const {});
    await _openEleven(working, working.lastXiIn(history));
  }

  Future<void> _openEleven(TeamDraft working, Set<String>? lastXi) async {
    final done = await showPlayingXi(context, working, lastXi: lastXi);
    if (!done || !mounted) return;
    widget.draft.copyFrom(working);
    Navigator.of(context).pop(true);
  }

  /// A typed name that matches a saved team picks that team, so its players
  /// keep their ids and career stats.
  Future<void> _startNew(List<Team> saved, Map<String, TeamHistory> histories) async {
    final name = _newName.text.trim();
    if (name.isEmpty) return;
    if (name.toLowerCase() == widget.otherName?.trim().toLowerCase()) {
      showMessage(context, '$name is already the other team. Pick a different name.');
      return;
    }
    final same = saved.where((t) => t.name.toLowerCase() == name.toLowerCase() && t.id != widget.otherTeamId);
    if (same.isNotEmpty) {
      await _choose(same.first, histories);
      return;
    }
    await _openEleven(TeamDraft()..startNew(name), null);
  }

  Future<void> _join() async {
    final joined = await showJoinTeamSheet(context);
    if (joined != null && mounted) {
      showMessage(context, 'Asked to join $joined. Your captain adds you.');
    }
  }

  bool _matches(Team team) {
    final query = _search.text.trim().toLowerCase();
    return query.isEmpty || team.name.toLowerCase().contains(query);
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(savedTeamsProvider).value ?? const <Team>[];
    final histories = ref.watch(teamHistoryProvider).value ?? const <String, TeamHistory>{};
    final sharing = ref.watch(teamSharingProvider);
    DateTime? played(Team t) => histories[t.id]?.lastPlayed;

    // Most recently played first; teams never played follow, by name.
    final mine = [...saved]..sort((a, b) {
        final pa = played(a);
        final pb = played(b);
        if (pa != null && pb != null) return pb.compareTo(pa);
        if (pa != null) return -1;
        if (pb != null) return 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final byId = {for (final t in saved) t.id: t};
    final otherHistory = histories[widget.otherTeamId];
    // The latest squad when the team is still saved, else its copy from the match.
    final opponents = [
      for (final t in otherHistory?.opponents ?? const <Team>[])
        if (t.id != widget.otherTeamId) byId[t.id] ?? t,
    ];

    Widget tile(Team team) => _TeamTile(
          team: team,
          lastPlayed: played(team),
          shared: sharing?.isShared(team.id) ?? false,
          takenBy: team.id == widget.otherTeamId ? 'Playing as the other team' : null,
          onTap: () => _choose(team, histories),
        );

    Widget list(List<Team> teams, String empty) {
      final shown = teams.where(_matches).toList();
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: fieldDecoration(context, 'Search teams', icon: Icons.search_rounded),
          ),
          const SizedBox(height: 12),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                teams.isEmpty ? empty : 'No team called "${_search.text.trim()}".',
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          for (final team in shown) tile(team),
        ],
      );
    }

    final otherName = widget.otherName?.trim() ?? '';
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          scrolledUnderElevation: 0,
          title: Text('${widget.side} team'),
          actions: [
            if (ref.watch(cloudTeamsProvider) != null)
              IconButton(
                tooltip: 'Join a team',
                onPressed: _join,
                icon: const Icon(Icons.qr_code_scanner_rounded),
              ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [Tab(text: 'My teams'), Tab(text: 'Opponents'), Tab(text: 'New')],
          ),
        ),
        body: TabBarView(
          children: [
            list(mine, 'No saved teams yet. Teams are saved when they play: start one on the New tab.'),
            list(
              opponents,
              otherName.isEmpty
                  ? 'Pick the other team first to see the teams it has played.'
                  : '$otherName has no matches on this phone yet.',
            ),
            ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                TextField(
                  key: const ValueKey('new-team-name'),
                  controller: _newName,
                  autofocus: false,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => _startNew(saved, histories),
                  decoration: fieldDecoration(context, 'Team name', icon: Icons.shield_outlined),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _newName.text.trim().isEmpty ? null : () => _startNew(saved, histories),
                  child: const Text('Next: players'),
                ),
                const SizedBox(height: 12),
                Text(
                  'The team is saved when it plays, ready for next time. A saved name picks that team.',
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TeamTile extends StatelessWidget {
  const _TeamTile({
    required this.team,
    required this.lastPlayed,
    required this.shared,
    required this.takenBy,
    required this.onTap,
  });

  final Team team;
  final DateTime? lastPlayed;
  final bool shared;

  /// Why the team cannot be picked, or null when it can.
  final String? takenBy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final captain = team.playerById(team.captainId ?? '')?.name;
    final lastPlayed = this.lastPlayed;
    final details = takenBy ??
        [
          plural(team.players.length, 'player'),
          if (captain != null) 'C $captain',
        ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Opacity(
        opacity: takenBy == null ? 1 : 0.45,
        child: Material(
          color: scheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: scheme.outlineVariant),
          ),
          child: InkWell(
            key: ValueKey('team:${team.id}'),
            borderRadius: BorderRadius.circular(16),
            onTap: takenBy == null ? onTap : null,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  TeamBadge(name: team.name, size: 46, logoUrl: team.logoUrl),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          team.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          details,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        if (lastPlayed != null && takenBy == null)
                          Text(
                            'Played ${shortDate(lastPlayed)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                  if (shared) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        'SHARED',
                        style: text.labelSmall?.copyWith(
                          color: scheme.onPrimaryContainer,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                  if (takenBy == null) Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
