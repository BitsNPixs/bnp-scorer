import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/cloud_teams.dart';
import '../state/providers.dart';
import 'surface_panel.dart';
import 'team_tile.dart';

/// How long typing must pause before search asks the cloud.
const _pause = Duration(milliseconds: 400);

/// Teams anyone can find that match [query], under an "Everyone" heading,
/// leaving out those in [skipIds] (already on this phone). Shows nothing
/// without the cloud, for an empty query, or when nothing matches.
class EveryoneTeams extends ConsumerStatefulWidget {
  const EveryoneTeams({super.key, required this.query, required this.onTap, this.skipIds = const {}});

  final String query;
  final Set<String> skipIds;
  final ValueChanged<PublishedTeam> onTap;

  @override
  ConsumerState<EveryoneTeams> createState() => _EveryoneTeamsState();
}

class _EveryoneTeamsState extends ConsumerState<EveryoneTeams> {
  Timer? _timer;
  late String _asked = widget.query.trim();

  @override
  void didUpdateWidget(EveryoneTeams old) {
    super.didUpdateWidget(old);
    final query = widget.query.trim();
    if (query == _asked) return;
    _timer?.cancel();
    _timer = Timer(_pause, () {
      if (mounted) setState(() => _asked = query);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(cloudTeamsProvider) == null || _asked.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final note = TextStyle(color: scheme.onSurfaceVariant);
    final results = ref.watch(teamSearchProvider(_asked));
    final List<Widget> body = switch (results) {
      AsyncData(:final value) => [
        for (final found in value)
          if (!widget.skipIds.contains(found.team.id))
            TeamTile(team: found.team, ownerName: found.ownerName, onTap: () => widget.onTap(found)),
      ],
      AsyncError() => [Text('Could not search everyone\'s teams. Check your connection.', style: note)],
      _ => [
        const Padding(
          padding: EdgeInsets.all(12),
          child: Center(child: CircularProgressIndicator()),
        ),
      ],
    };
    return Column(
      key: const ValueKey('everyone-teams'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        const SectionLabel('Everyone'),
        const SizedBox(height: 8),
        if (body.isEmpty) Text('No other team matches "$_asked".', style: note) else ...body,
      ],
    );
  }
}
