import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/cloud_teams.dart';
import '../data/player_directory.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import 'scoring_sheets.dart';
import 'surface_panel.dart';

/// "Arun R left the team", "Arun R and Bala K left the team", or "Arun R
/// and 2 others left the team": who left, for the team's captain.
String leftText(List<String> names) => switch (names.length) {
      0 => '',
      1 => '${names.single} left the team',
      2 => '${names.first} and ${names.last} left the team',
      _ => '${names.first} and ${names.length - 1} others left the team',
    };

/// On a team that the signed-in player [me] is in: asks whether to leave,
/// and leaves. Nobody approves it; the captain is told. True once they left.
Future<bool> leaveTeam(
  BuildContext context,
  WidgetRef ref, {
  required PublishedTeam team,
  required PlayerProfile me,
}) async {
  final cloud = ref.read(cloudTeamsProvider);
  if (cloud == null) return false;
  if (team.team.players.length <= minTeamPlayers) {
    showMessage(context, 'A team needs two players. Ask ${team.ownerName} to remove the team instead.');
    return false;
  }
  final sure = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => _LeaveTeamSheet(teamName: team.team.name, captain: team.ownerName),
  );
  if (sure != true || !context.mounted) return false;
  try {
    await cloud.leave(team.team.id, playerId: me.id, name: me.name);
  } on Object catch (e) {
    debugPrint('Leaving team ${team.team.id} failed: $e');
    if (context.mounted) {
      showMessage(context, 'Could not leave the team. Check your connection and try again.', isError: true);
    }
    return false;
  }
  ref.read(leftTeamsProvider.notifier).add(team.team.id);
  ref.invalidate(publishedTeamProvider(team.team.id));
  ref.invalidate(playerTeamsProvider(me.id));
  if (context.mounted) showMessage(context, 'You left ${team.team.name}.');
  return true;
}

class _LeaveTeamSheet extends StatelessWidget {
  const _LeaveTeamSheet({required this.teamName, required this.captain});

  final String teamName;
  final String captain;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    Widget line(IconData icon, String words, {bool strong = true}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: strong ? scheme.primary : scheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  words,
                  style: text.bodyMedium?.copyWith(color: strong ? scheme.onSurface : scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        );
    return SheetBody(
      title: 'Leave $teamName?',
      subtitle: 'You come off the squad now. $captain, who keeps the team, is told.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SurfacePanel(
            child: Column(
              children: [
                line(Icons.check_rounded, 'You are off its squad, for everyone'),
                line(Icons.check_rounded, 'No more alerts when this team plays'),
                line(Icons.info_outline_rounded, 'The matches you played for it stay in your career', strong: false),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            "Changed your mind later? Ask to join again with the team's code, or the captain can add you.",
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.wicket, foregroundColor: Colors.white),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Leave team'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Stay in the team'),
          ),
        ],
      ),
    );
  }
}
