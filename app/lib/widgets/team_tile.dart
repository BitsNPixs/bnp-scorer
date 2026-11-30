import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';

import '../ui/format.dart';
import 'avatars.dart';

/// A team in a list: badge, name, squad and captain, where it plays, when
/// it last played and who owns it. A tile with [takenBy] cannot be tapped.
class TeamTile extends StatelessWidget {
  const TeamTile({
    super.key,
    required this.team,
    required this.onTap,
    this.lastPlayed,
    this.shared = false,
    this.takenBy,
    this.ownerName,
    this.tag,
  });

  final Team team;
  final DateTime? lastPlayed;
  final bool shared;

  /// The scorer who keeps the team, for a team found by search.
  final String? ownerName;

  /// A word on the right instead of SHARED, e.g. COPY.
  final String? tag;

  /// Why the team cannot be picked, or null when it can.
  final String? takenBy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final captain = team.playerById(team.captainId ?? '')?.name;
    final lastPlayed = this.lastPlayed;
    final details = takenBy ?? [plural(team.players.length, 'player'), if (captain != null) 'C $captain'].join(' · ');
    final where = [?team.city, if (ownerName case final o?) 'by $o'].join(' · ');
    final tag = this.tag ?? (shared ? 'SHARED' : null);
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
                        if (where.isNotEmpty && takenBy == null)
                          Text(
                            where,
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
                  if (tag != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(7)),
                      child: Text(
                        tag,
                        style: text.labelSmall?.copyWith(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w800),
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
