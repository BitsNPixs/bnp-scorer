import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'scoring_sheets.dart';

/// What the bottom bar's + makes.
enum CreateChoice { match, tournament, takeOver }

/// Asks what to create, from the bottom bar's +. With [canTakeOver] (a
/// build with the cloud), also offers to take over someone's live match.
/// Null when dismissed.
Future<CreateChoice?> showCreateSheet(BuildContext context, {bool canTakeOver = false}) =>
    showModalBottomSheet<CreateChoice>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SheetBody(
        title: 'Create',
        child: Column(
          children: [
            _CreateOption(
              icon: Icons.sports_cricket_rounded,
              title: 'New match',
              subtitle: 'Pick two teams and start scoring',
              onTap: () => Navigator.of(context).pop(CreateChoice.match),
            ),
            const SizedBox(height: 10),
            _CreateOption(
              icon: Icons.emoji_events_rounded,
              title: 'New tournament',
              subtitle: 'A league or a knockout cup, with the fixtures drawn for you',
              onTap: () => Navigator.of(context).pop(CreateChoice.tournament),
            ),
            if (canTakeOver) ...[
              const SizedBox(height: 10),
              _CreateOption(
                icon: Icons.swap_horiz_rounded,
                title: 'Take over a match',
                subtitle: 'Carry on scoring with the code from the scorer\'s phone',
                onTap: () => Navigator.of(context).pop(CreateChoice.takeOver),
              ),
            ],
          ],
        ),
      ),
    );

class _CreateOption extends StatelessWidget {
  const _CreateOption({required this.icon, required this.title, required this.subtitle, required this.onTap});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(18);
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: radius, side: BorderSide(color: scheme.outlineVariant)),
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: AppColors.neon, borderRadius: BorderRadius.circular(14)),
                child: Icon(icon, color: AppColors.night),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
