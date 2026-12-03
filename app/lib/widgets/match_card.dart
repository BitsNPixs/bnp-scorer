import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:match_view/match_view.dart' show MatchNow, MatchStage, matchNow;

import '../data/cloud_matches.dart';

import '../screens/scoring_screen.dart';
import '../screens/watch_match_screen.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/format.dart';
import '../ui/motion.dart';
import 'avatars.dart';
import 'score_header.dart';
import 'surface_panel.dart';

/// The innings [teamId] has batted in (or is batting), or null before it
/// has faced a ball.
InningsState? inningsOf(MatchState state, String teamId) {
  for (final inn in state.innings) {
    if (inn.battingTeamId == teamId && (inn.legalBalls > 0 || inn.runs > 0 || inn.isComplete)) {
      return inn;
    }
  }
  return null;
}

/// [match] as a card on a team's, ground's or Pavilion person's page: one
/// on this phone opens for scoring, a published one read-only.
class FoundMatchCard extends ConsumerWidget {
  const FoundMatchCard({super.key, required this.match});

  final PlayerMatchCard match;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (match.summary case final summary?) {
      return MatchCard(
        summary: summary,
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ScoringScreen(matchId: match.id)));
          if (context.mounted) ref.invalidate(matchListProvider);
        },
      );
    }
    return MatchCard.published(
      card: match.card!,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => WatchMatchScreen(matchId: match.id)),
      ),
    );
  }
}

/// What a [MatchCard] draws, worked out the same way from a match replayed
/// on this phone ([MatchCardData.of]) and from the server's stored card of a
/// published match ([MatchCardData.ofCard]), so the two always look alike.
class MatchCardData {
  const MatchCardData({
    required this.date,
    required this.overs,
    required this.teams,
    required this.scores,
    required this.finished,
    required this.lastSaved,
    required this.status,
    this.venue,
    this.winnerId,
    this.battingId,
    this.progress,
  });

  /// From a match replayed on this phone.
  factory MatchCardData.of(MatchSummary summary) {
    final state = summary.state;
    final setup = state.setup;
    final current = state.current;
    final live = !state.isCompleted;
    return MatchCardData(
      date: summary.record.createdAt,
      overs: setup.rules.oversPerInnings,
      venue: setup.venue,
      teams: [for (final team in [setup.teamA, setup.teamB]) (id: team.id, name: team.name)],
      scores: {
        for (final team in [setup.teamA, setup.teamB])
          if (inningsOf(state, team.id) case final inn?) team.id: (score: scoreLine(inn), overs: inn.oversText),
      },
      finished: state.isCompleted,
      lastSaved: summary.record.updatedAt,
      status: matchStatus(state),
      winnerId: state.result?.winnerTeamId,
      battingId: live ? current.battingTeamId : null,
      progress: live && current.maxBalls > 0 ? current.legalBalls / current.maxBalls : null,
    );
  }

  /// From the server's card of a published match.
  factory MatchCardData.ofCard(PublishedCard card) {
    final current = card.innings.lastOrNull;
    final live = !card.finished;
    // Shown once a side has faced a ball, or its innings is behind it.
    bool begun(CardInnings inn) =>
        inn.runs > 0 ||
        card.ballsIn(inn) > 0 ||
        inn.number < (current?.number ?? 0) ||
        card.stage == MatchStage.inningsBreak;
    final scores = <String, ({String score, String overs})>{};
    for (final inn in card.innings) {
      if (begun(inn)) scores.putIfAbsent(inn.battingTeamId, () => (score: inn.score, overs: inn.overs));
    }
    return MatchCardData(
      date: card.createdAt,
      overs: card.oversPerInnings,
      venue: card.venue,
      teams: [for (final team in card.teams) (id: team.id, name: team.name)],
      scores: scores,
      finished: card.finished,
      lastSaved: card.lastSaved,
      status: card.status,
      winnerId: card.winnerTeamId,
      battingId: live ? current?.battingTeamId : null,
      progress: live && current != null ? _progressOf(card, current) : null,
    );
  }

  /// How much of [inn] is bowled. A Super Over is one over long.
  static double? _progressOf(PublishedCard card, CardInnings inn) {
    final most = (inn.number > 2 ? 1 : card.oversPerInnings) * card.ballsPerOver;
    return most > 0 ? card.ballsIn(inn) / most : null;
  }

  final DateTime date;
  final int overs;
  final String? venue;

  /// The two sides, home first.
  final List<({String id, String name})> teams;

  /// The score of each side that has batted, by team id.
  final Map<String, ({String score, String overs})> scores;
  final bool finished;
  final DateTime lastSaved;

  /// Where the match stands, in words.
  final String status;
  final String? winnerId;

  /// The side batting now, while the match is on.
  final String? battingId;

  /// How much of the current innings is bowled (0 to 1), while it is on.
  final double? progress;
}

/// One match on the home list: tap to open it, long-press to delete it.
class MatchCard extends ConsumerWidget {
  const MatchCard({super.key, required MatchSummary this.summary, this.tournamentName, this.scoredBy, this.onTap})
      : card = null;

  /// A published match from the server's card: opens with [onTap], which is
  /// needed, and cannot be deleted from here.
  const MatchCard.published({super.key, required PublishedCard this.card, required VoidCallback this.onTap})
      : summary = null,
        tournamentName = null,
        scoredBy = null;

  /// The match on this phone, or one replayed here. Null for [card].
  final MatchSummary? summary;

  /// The server's card of a published match. Null for [summary].
  final PublishedCard? card;
  final String? tournamentName;

  /// Who scores a published match, shown under its status.
  final String? scoredBy;

  /// Replaces opening the match for scoring, e.g. with watching someone
  /// else's match. Such a card cannot be deleted with a long press.
  final VoidCallback? onTap;

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => ScoringScreen(matchId: summary!.record.id)));
    if (context.mounted) ref.invalidate(matchListProvider);
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this match?'),
        content: Text(
          tournamentName == null
              ? 'The scorecard will be removed from this device.'
              : 'This is a $tournamentName match. Deleting it reopens its fixture and '
                    'changes the table and stats.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.wicket,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 44),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final repository = ref.read(matchRepositoryProvider);
    await repository.delete(summary!.record.id);
    if (!context.mounted) return;
    ref.invalidate(matchListProvider);
    showMessage(context, 'Match deleted');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = card == null ? MatchCardData.of(summary!) : MatchCardData.ofCard(card!);
    final scoredBy = this.scoredBy ?? card?.ownerName;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final date = data.date.toLocal();
    final winner = data.winnerId;
    final live = !data.finished;
    // Left unfinished hours ago: still laid out as a match in play, but not
    // called live.
    final stopped =
        matchNow(finished: data.finished, lastSaved: data.lastSaved, now: ref.watch(clockProvider)()) ==
            MatchNow.stopped;

    Widget teamLine(({String id, String name}) team) {
      final inn = data.scores[team.id];
      final emphasise = winner == team.id || data.battingId == team.id;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            PlayerAvatar(name: team.name, radius: 15),
            const SizedBox(width: 10),
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      team.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall?.copyWith(fontWeight: emphasise ? FontWeight.w800 : FontWeight.w500),
                    ),
                  ),
                  if (winner == team.id) ...[
                    const SizedBox(width: 6),
                    const Icon(Icons.emoji_events_rounded, size: 16, color: AppColors.four),
                  ],
                ],
              ),
            ),
            if (inn != null) ...[
              Text(
                inn.score,
                style: scoreStyle(
                  22,
                  color: emphasise ? scheme.onSurface : scheme.onSurfaceVariant,
                  weight: emphasise ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
              Text(' (${inn.overs})', style: text.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
            ] else
              Text('Yet to bat', style: text.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
          ],
        ),
      );
    }

    final panel = Material(
      color: scheme.surfaceContainerLowest,
      shape: cardShape(context, accent: live ? scheme.primary.withValues(alpha: 0.55) : null),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap ?? () => _open(context, ref),
        onLongPress: onTap == null ? () => _confirmDelete(context, ref) : null,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (stopped)
                    StatusTag(label: 'STOPPED', color: scheme.onSurfaceVariant)
                  else if (live)
                    const LivePill(onDark: false)
                  else
                    StatusTag(label: 'RESULT', color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      [shortDate(date), '${data.overs} ov', ?data.venue].join(' · '),
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              for (final team in data.teams) teamLine(team),
              if (data.progress case final progress?) ...[
                const SizedBox(height: 10),
                _OversProgress(value: progress),
              ],
              const SizedBox(height: 10),
              Text(
                data.status,
                style: text.bodySmall?.copyWith(
                  color: data.finished ? scheme.primary : scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (scoredBy != null) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(Icons.sports_cricket_rounded, size: 14, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Scored by $scoredBy',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (!live) return panel;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppColors.glow(scheme.primary, strength: 0.14, blur: 22),
      ),
      child: panel,
    );
  }
}

/// A small outlined label, e.g. "RESULT".
/// How much of the current innings is gone, filling as it loads.
class _OversProgress extends StatelessWidget {
  const _OversProgress({required this.value});

  final double value;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(99),
    child: Container(
      height: 6,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      alignment: Alignment.centerLeft,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: reduceMotion(context) ? value : 0, end: value.clamp(0, 1)),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => FractionallySizedBox(
          widthFactor: v,
          child: const DecoratedBox(
            decoration: BoxDecoration(gradient: AppColors.neonGradient),
            child: SizedBox.expand(),
          ),
        ),
      ),
    ),
  );
}
