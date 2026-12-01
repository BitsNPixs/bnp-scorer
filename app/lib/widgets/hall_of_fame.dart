import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/hall_of_fame.dart';
import '../screens/player_profile_screen.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/format.dart';
import 'avatars.dart';
import 'hat_trick.dart';
import 'surface_panel.dart';

/// "Team B v Team C · 1 Dec": where and when, for a card.
String hallWhere(HallEntry entry) => [
      '${entry.teamName} v ${entry.opponentName}',
      if (entry.approvedAt != null) shortDate(entry.approvedAt!.toLocal()),
    ].join(' · ');

/// "Won an SS bat", or "Won a gift" when none was typed.
String hallWon(HallEntry entry) => entry.gift.trim().isEmpty ? 'Won a gift' : 'Won ${entry.gift.trim()}';

/// Matches › Everyone's Hall of fame: approved hat-tricks, newest first,
/// gold-edged. Nothing at all while there are none.
class HallOfFameStrip extends ConsumerWidget {
  const HallOfFameStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(hallOfFameProvider).value ?? const [];
    if (entries.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
          child: Row(
            children: [
              const Icon(Icons.emoji_events_rounded, color: AppColors.gold, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'HALL OF FAME',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: Theme.of(context).brightness == Brightness.dark ? AppColors.gold : const Color(0xFF8A6400),
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                ),
              ),
              TextButton(onPressed: () => openHallOfFame(context), child: const Text('See all')),
            ],
          ),
        ),
        SizedBox(
          height: 118,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: entries.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) => SizedBox(width: 220, child: HallCard(entry: entries[i])),
          ),
        ),
      ],
    );
  }
}

/// One Hall of fame entry: who, what, where, what they won. A tap opens the
/// player.
class HallCard extends StatelessWidget {
  const HallCard({super.key, required this.entry});

  final HallEntry entry;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // Night in both themes, like the app's other hero cards.
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('hall:${entry.awardId}'),
        borderRadius: BorderRadius.circular(18),
        onTap: () => openPlayer(context, entry.playerId),
        child: Ink(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF2A2410), Color(0xFF13110A)],
            ),
            border: Border.all(color: AppColors.gold, width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  PlayerAvatar(name: entry.playerName, radius: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.playerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 3),
                        HatTrickPill(entry.kind),
                      ],
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                hallWhere(entry),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall?.copyWith(color: Colors.white70),
              ),
              Text(
                hallWon(entry),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall?.copyWith(color: AppColors.gold, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> openHallOfFame(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HallOfFameScreen()));

/// Every Hall of fame entry the cloud keeps, newest first.
class HallOfFameScreen extends ConsumerWidget {
  const HallOfFameScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(hallOfFameProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Hall of fame')),
      body: entries.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => const Center(child: Text('Could not load the Hall of fame. Check your connection.')),
        data: (list) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Text(
              'BNP Scorer gives a gift for three sixes in a row or three wickets in a row. '
              'Each one here was checked by BNP before it was announced.',
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            if (list.isEmpty)
              const Padding(padding: EdgeInsets.only(top: 40), child: Center(child: Text('No hat-trick heroes yet.'))),
            for (final entry in list) ...[
              SizedBox(height: 118, child: HallCard(entry: entry)),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

/// The once-only offer of BNP Scorer news, for a phone that has not decided
/// and does not allow notifications yet. Android asks only on Turn on.
class NewsOffer extends ConsumerWidget {
  const NewsOffer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(newsProvider) != null || !ref.watch(pushRegistrationProvider).push.available) {
      return const SizedBox.shrink();
    }
    final text = Theme.of(context).textTheme;
    final notifier = ref.read(newsProvider.notifier);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: SurfacePanel(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.emoji_events_rounded, color: AppColors.gold),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hear about hat-trick heroes',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        'BNP Scorer gives gifts for three sixes or three wickets in a row. '
                        'Get a notification when someone wins.',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: notifier.decline,
                    child: const Text('Not now'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: () async {
                      final result = await notifier.set(true);
                      if (context.mounted && reportResult(context, result)) showMessage(context, 'News on');
                    },
                    child: const Text('Turn on'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Settings › Reminders and alerts: the BNP Scorer news switch, the one
/// alert that works signed out.
class NewsSwitch extends ConsumerWidget {
  const NewsSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(pushRegistrationProvider).push.available) return const SizedBox.shrink();
    return SurfacePanel(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: SwitchListTile(
        secondary: const Icon(Icons.emoji_events_rounded),
        title: const Text('BNP Scorer news'),
        subtitle: const Text('Hat-trick heroes and their gifts'),
        value: ref.watch(newsProvider) == true,
        onChanged: (on) async {
          final result = await ref.read(newsProvider.notifier).set(on);
          if (context.mounted) reportResult(context, result);
        },
      ),
    );
  }
}

/// The kinds in words, for a winner's card.
String winTitle(HatTrickKind kind) => kind == HatTrickKind.sixes ? 'hat-trick of sixes' : 'hat-trick of wickets';
