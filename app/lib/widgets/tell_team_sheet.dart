import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/providers.dart';
import '../ui/feedback.dart';
import '../ui/format.dart';
import 'scoring_sheets.dart';

/// Right after a published match starts: one message for the team's
/// WhatsApp group, with the link to its live page, so everyone can follow
/// with or without the app. Players with the app hear from it as well (the
/// `matchStarted` Function).
Future<void> showTellTeamSheet(BuildContext context, MatchSetup setup) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _TellTeamSheet(setup: setup),
    );

class _TellTeamSheet extends ConsumerWidget {
  const _TellTeamSheet({required this.setup});

  final MatchSetup setup;

  Future<void> _share(BuildContext context, WidgetRef ref, String message) async {
    try {
      await ref.read(deviceFilesProvider).shareText(message, subject: 'Match starting');
      if (context.mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (context.mounted) showMessage(context, 'Could not open sharing: $e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final message = matchStartingText(setup, matchPageLink(setup.id));
    return SheetBody(
      title: 'Tell the team',
      subtitle: 'One message to your WhatsApp group. Everyone can follow the score, with or without the app.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            key: const ValueKey('tellTeam:message'),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(6),
                topRight: Radius.circular(18),
                bottomLeft: Radius.circular(18),
                bottomRight: Radius.circular(18),
              ),
            ),
            child: Text(message, style: text.bodyMedium),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(Icons.notifications_active_outlined, size: 20, color: scheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Players who use BNP Scorer are told by the app as well.',
                  style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => _share(context, ref, message),
            icon: const Icon(Icons.send_rounded),
            label: const Text('Share on WhatsApp or any app'),
          ),
          const SizedBox(height: 4),
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Not now')),
        ],
      ),
    );
  }
}
