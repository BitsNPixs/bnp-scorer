import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:match_view/match_view.dart' show MatchNow;

import '../data/cloud_matches.dart';
import '../data/pavilion_people.dart' show maxHiddenMatches;
import '../data/player_directory.dart';
import '../screens/ground_page_screen.dart' show showReportSheet;
import '../screens/scoring_screen.dart';
import '../screens/watch_match_screen.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/format.dart';
import 'avatars.dart';
import 'match_card.dart';
import 'score_header.dart';
import 'scoring_sheets.dart';
import 'surface_panel.dart';

/// The side of [setup] that picked [playerId], or null when neither did.
Team? sideOf(MatchSetup setup, String playerId) {
  for (final team in [setup.teamA, setup.teamB]) {
    if (team.players.any((p) => p.id == playerId)) return team;
  }
  return null;
}

/// Takes [matchId] off [me]'s profile, or puts it back, and says so. The
/// scorecard is untouched: only the player's own profile changes.
Future<void> setMatchHidden(
  BuildContext context,
  WidgetRef ref,
  PlayerProfile me,
  String matchId, {
  required bool hidden,
}) async {
  final directory = ref.read(playerDirectoryProvider);
  if (directory == null) return;
  final now = me.hiddenMatchIds;
  if (hidden && now.length >= maxHiddenMatches) {
    showMessage(context, 'You have taken $maxHiddenMatches matches off. Put one back first.', isError: true);
    return;
  }
  try {
    await directory.setHiddenMatches(me.id, [
      for (final id in now)
        if (id != matchId) id,
      if (hidden) matchId,
    ]);
    if (context.mounted) showMessage(context, hidden ? 'Taken off your profile.' : 'Back on your profile.');
  } on PlayerDirectoryException catch (e) {
    if (context.mounted) showMessage(context, e.message, isError: true);
  }
}

/// Why a published match is wrong, in a player's words.
const matchReportReasons = ['I was not in this match', 'Made-up match', 'Rude names or words', 'Something else'];

/// Tells BNP something is wrong with the published match [matchId]. An
/// admin looks at it, and can take the match down for everyone.
Future<void> reportMatch(BuildContext context, WidgetRef ref, String matchId) =>
    showReportSheet(context, ref, kind: 'match', targetId: matchId, reasons: matchReportReasons);

/// Asks [me] whether a match that names them is really theirs, and takes it
/// off their profile when it is not. Nobody approves being picked (the scorer
/// is at the ground and must not wait); this is the way to say it was wrong.
Future<void> showNotMeSheet(
  BuildContext context,
  WidgetRef ref, {
  required PlayerProfile me,
  required PublishedMatch match,
}) async {
  final team = sideOf(match.record.setup, me.id);
  final choice = await showModalBottomSheet<_NotMe>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => _NotMeSheet(scorer: match.ownerName, team: team?.name),
  );
  if (!context.mounted) return;
  switch (choice) {
    case _NotMe.takeOff:
      await setMatchHidden(context, ref, me, match.record.id, hidden: true);
    case _NotMe.report:
      await reportMatch(context, ref, match.record.id);
    case _NotMe.keep || null:
  }
}

enum _NotMe { takeOff, keep, report }

class _NotMeSheet extends StatelessWidget {
  const _NotMeSheet({required this.scorer, required this.team});

  final String scorer;
  final String? team;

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
      title: 'Not you in this match?',
      subtitle: '$scorer picked you${team == null ? '' : ' for $team'}. '
          'If you are not playing, take the match off your profile.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SurfacePanel(
            child: Column(
              children: [
                line(Icons.check_rounded, 'It leaves your profile and your career numbers'),
                line(Icons.check_rounded, 'No more alerts about this match'),
                line(Icons.info_outline_rounded, 'The scorecard stays as the scorer wrote it', strong: false),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'You can put it back any time from your profile, under Hidden matches.',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(_NotMe.takeOff),
            child: const Text('Take it off my profile'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(_NotMe.keep),
            child: const Text("I'm playing, keep it"),
          ),
          const SizedBox(height: 4),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            onPressed: () => Navigator.of(context).pop(_NotMe.report),
            child: const Text('Report this match'),
          ),
        ],
      ),
    );
  }
}

/// On a watched match that names the signed-in player: "Not me", or "Put
/// back" once they took it off. Nothing for anyone else.
class NotMeButton extends ConsumerWidget {
  const NotMeButton({super.key, required this.match});

  final PublishedMatch match;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(myLiveProfileProvider);
    if (me == null || sideOf(match.record.setup, me.id) == null) return const SizedBox.shrink();
    final hidden = me.hiddenMatchIds.contains(match.record.id);
    return TextButton(
      onPressed: () => hidden
          ? setMatchHidden(context, ref, me, match.record.id, hidden: false)
          : showNotMeSheet(context, ref, me: me, match: match),
      child: Text(hidden ? 'Put back' : 'Not me'),
    );
  }
}

/// On Matches: the live matches the signed-in player is picked in, each a
/// tap from watching it. Empty for everyone else.
class PlayingNowStrip extends ConsumerWidget {
  const PlayingNowStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(myLiveProfileProvider);
    final ids = ref.watch(myUnfinishedMatchesProvider).value ?? const <String>[];
    if (me == null) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final id in ids)
          if (!me.hiddenMatchIds.contains(id)) _PlayingCard(key: ValueKey('playing:$id'), matchId: id, me: me),
      ],
    );
  }
}

class _PlayingCard extends ConsumerWidget {
  const _PlayingCard({super.key, required this.matchId, required this.me});

  final String matchId;
  final PlayerProfile me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final match = ref.watch(publishedMatchProvider(matchId)).value;
    // The scorer's own match is on this phone already, under My matches.
    if (match == null || match.ownerUid == ref.watch(scorerProvider).value?.uid) return const SizedBox.shrink();
    final setup = match.record.setup;
    final team = sideOf(setup, me.id);
    final MatchState state;
    try {
      state = ScoringEngine.replay(setup, match.record.events);
    } on Object {
      return const SizedBox.shrink();
    }
    final live = nowOf((record: match.record, state: state), ref.watch(clockProvider)()) == MatchNow.live;
    if (team == null || !live) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    const soft = Color(0xCCFFFFFF);

    Widget teamLine(Team side) {
      final innings = inningsOf(state, side.id);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            TeamBadge(name: side.name, logoUrl: side.logoUrl, size: 30),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                side.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.titleSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
              ),
            ),
            if (innings != null) ...[
              Text(scoreLine(innings), style: scoreStyle(24, color: Colors.white)),
              Text(' (${innings.oversText})', style: text.labelMedium?.copyWith(color: soft)),
            ] else
              Text('Yet to bat', style: text.labelMedium?.copyWith(color: soft)),
          ],
        ),
      );
    }

    void watch() => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => WatchMatchScreen(matchId: matchId)),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Container(
        decoration: BoxDecoration(
          gradient: AppColors.heroGradient,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.neon, width: 1.5),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    "YOU'RE PLAYING",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.labelSmall?.copyWith(
                      color: AppColors.neon,
                      letterSpacing: 1.6,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const LivePill(),
              ],
            ),
            const SizedBox(height: 8),
            teamLine(setup.teamA),
            teamLine(setup.teamB),
            const SizedBox(height: 8),
            Text(
              ["You're in the ${team.name} eleven", '${match.ownerName} is scoring', ?setup.venue].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: text.bodySmall?.copyWith(color: soft),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: watch,
                    child: const Text('Watch live'),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Color(0x66FFFFFF)),
                  ),
                  onPressed: () => showNotMeSheet(context, ref, me: me, match: match),
                  child: const Text('Not me'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// On the signed-in player's own profile: the matches they took off it, each
/// a tap from going back on. Nothing when there are none.
class HiddenMatches extends ConsumerWidget {
  const HiddenMatches({super.key, required this.me});

  final PlayerProfile me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(hiddenMatchCardsProvider(me.id)).value ?? const <PlayerMatchCard>[];
    if (hidden.isEmpty) return const SizedBox.shrink();
    void open(PlayerMatchCard m) => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => m.summary != null ? ScoringScreen(matchId: m.id) : WatchMatchScreen(matchId: m.id),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const SectionTitle('Hidden matches'),
        const SizedBox(height: 4),
        Text(
          'You took these off your profile. They do not count in your career.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 10),
        for (final m in hidden) ...[
          if (m.summary case final summary?)
            MatchCard(summary: summary, onTap: () => open(m))
          else
            MatchCard.published(card: m.card!, onTap: () => open(m)),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: ValueKey('unhide:${m.id}'),
              onPressed: () => setMatchHidden(context, ref, me, m.id, hidden: false),
              icon: const Icon(Icons.undo_rounded, size: 18),
              label: const Text('Put it back'),
            ),
          ),
        ],
      ],
    );
  }
}
