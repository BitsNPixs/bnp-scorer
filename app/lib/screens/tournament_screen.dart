import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:match_view/match_view.dart' show tournamentView;

import '../data/cup_page.dart';
import '../state/providers.dart';
import '../state/upcoming.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/format.dart';
import '../ui/motion.dart';
import '../widgets/avatars.dart';
import '../widgets/cup_details.dart';
import '../widgets/prizes_tab.dart';
import '../widgets/stat_widgets.dart';
import '../widgets/surface_panel.dart';
import '../widgets/upcoming.dart';
import 'new_match_screen.dart';
import 'scoring_screen.dart';
import 'stats_screen.dart';
import 'watch_match_screen.dart';

class TournamentScreen extends ConsumerWidget {
  const TournamentScreen({super.key, required this.tournamentId});

  final String tournamentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tournaments = ref.watch(tournamentsProvider);
    final progress =
        tournaments.value?.where((p) => p.tournament.id == tournamentId).firstOrNull;
    if (progress == null) {
      return Scaffold(
        appBar: AppBar(),
        body: tournaments.isLoading
            ? const Center(child: CircularProgressIndicator())
            : const StatsEmpty(message: 'This tournament is no longer here.'),
      );
    }
    return TournamentView.own(progress);
  }
}

/// One tournament's tabs, drawn from its [page] alone: the same finished
/// view (`tournamentView` in `packages/match_view`) whoever looks. The
/// organiser's phone makes it from its own matches ([TournamentView.own]),
/// which adds what only the organiser does: start a game, set up a round,
/// edit the details, record payments. Anyone else's comes from the server's
/// copy, with the [organiser]'s name: nothing can be started, set up or
/// edited, and payments are not there at all.
class TournamentView extends StatelessWidget {
  const TournamentView({super.key, required this.page, required String this.organiser}) : progress = null;

  TournamentView.own(TournamentProgress this.progress, {super.key})
      : page = parseCupPage(tournamentView(progress)),
        organiser = null;

  final CupPage page;

  /// Who runs it, when it is someone else's.
  final String? organiser;

  /// The organiser's own tournament; null when watching.
  final TournamentProgress? progress;

  @override
  Widget build(BuildContext context) {
    final progress = this.progress;
    final book = page.book;
    const noResults = StatsEmpty(message: 'Stats appear here once a match has finished.');
    // A cup has no table; a league without knockouts has no bracket.
    final hasTable = page.tables.isNotEmpty;
    final hasBracket = page.bracket.isNotEmpty;
    return DefaultTabController(
      length: 6 + (hasTable ? 1 : 0) + (hasBracket ? 1 : 0),
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: _CupTitle(page: page),
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              const Tab(text: 'Matches'),
              if (hasBracket) const Tab(text: 'Bracket'),
              if (hasTable) const Tab(text: 'Table'),
              const Tab(text: 'Prizes'),
              const Tab(text: 'Batting'),
              const Tab(text: 'Bowling'),
              const Tab(text: 'MVP'),
              const Tab(text: 'Boundaries'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _MatchesTab(page: page, progress: progress, organiser: organiser),
            if (hasBracket) _BracketTab(page: page, progress: progress),
            if (hasTable) _TableTab(page: page),
            PrizesTab(
              prizes: page.prizes,
              entryFee: page.entryFee,
              rules: page.rules,
              tournament: progress?.tournament,
            ),
            if (book.isEmpty) noResults else BattingTab(book: book),
            if (book.isEmpty) noResults else BowlingTab(book: book),
            if (book.isEmpty) noResults else MvpTab(book: book),
            if (book.isEmpty) noResults else BoundariesTab(book: book),
          ],
        ),
      ),
    );
  }
}

/// The cup's logo, name and, when known, its town, ball and dates.
class _CupTitle extends StatelessWidget {
  const _CupTitle({required this.page});

  final CupPage page;

  @override
  Widget build(BuildContext context) {
    final facts = cupFactsOf(city: page.city, ball: page.ballLabel, dates: page.dates);
    return Row(
      children: [
        CupLogo(logoUrl: page.logoUrl, size: 36),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(page.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              if (facts.isNotEmpty)
                Text(
                  facts,
                  key: const ValueKey('cup-facts'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MatchesTab extends ConsumerWidget {
  const _MatchesTab({required this.page, this.progress, this.organiser});

  final CupPage page;

  /// The organiser's own tournament; null when watching.
  final TournamentProgress? progress;

  /// Set when watching someone else's tournament.
  final String? organiser;

  Future<void> _scheduleNextRound(BuildContext context, WidgetRef ref, TournamentProgress progress) async {
    final repository = ref.read(tournamentRepositoryProvider);
    try {
      await repository.save(progress.tournament.withFixtures(progress.nextRound));
    } on Object catch (e) {
      if (context.mounted) showMessage(context, 'Could not add the next round: $e', isError: true);
      return;
    }
    if (context.mounted) ref.invalidate(tournamentsProvider);
  }

  Future<void> _correct(BuildContext context, WidgetRef ref, Tournament tournament, List<Fixture> fixtures) async {
    final repository = ref.read(tournamentRepositoryProvider);
    try {
      await repository.save(tournament.withCorrected(fixtures));
    } on Object catch (e) {
      if (context.mounted) showMessage(context, 'Could not update it: $e', isError: true);
      return;
    }
    if (context.mounted) ref.invalidate(tournamentsProvider);
  }

  /// "Set up the final: A v B", "Set up the quarter-finals", "Set up 3 games".
  String _nextRoundLabel(TournamentProgress progress) {
    final next = progress.nextRound;
    final tournament = progress.tournament;
    if (next.length == 1) {
      final game = next.single;
      final teams = '${tournament.teamById(game.teamAId).name} v ${tournament.teamById(game.teamBId).name}';
      if (game.isDecider) return 'Set up the Super Over: $teams';
      return game.id == finalFixtureId ? 'Set up the final: $teams' : 'Set up ${game.label}: $teams';
    }
    final rounds = {
      for (final f in next) tournament.bracket.where((g) => g.id == f.id).firstOrNull?.round,
    };
    if (rounds.length == 1 && rounds.single != null) {
      return 'Set up the ${_roundTitle(rounds.single!, next.length).toLowerCase()}';
    }
    return 'Set up ${next.length} games';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = this.progress;
    final watching = progress == null;
    final own = {for (final item in progress?.fixtures ?? const <FixtureProgress>[]) item.fixture.id: item};
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (organiser case final name?) ...[
          Row(
            children: [
              Icon(Icons.visibility_outlined, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Organised by $name. Results update as each match is scored.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (page.championName case final champion?) ...[
          _ChampionBanner(
            name: champion,
            bestPlayer: page.bestPlayer,
            prize: page.prizes.firstOrNull?.reward,
          ),
          const SizedBox(height: 12),
        ],
        if (progress != null)
          for (final fixture in progress.outdated) ...[
            _OutdatedFixture(
              fixture: fixture,
              tournament: progress.tournament,
              started: own[fixture.id]?.match != null,
              onUpdate: () => _correct(context, ref, progress.tournament, [fixture]),
            ),
            const SizedBox(height: 12),
          ],
        for (final fixture in page.fixtures) ...[
          _FixtureCard(
            fixture: fixture,
            watching: watching,
            liveStatus: fixture.live ? _liveStatus(ref, fixture, own[fixture.id]) : null,
            onTap: () => _openFixture(context, ref, fixture, progress?.tournament, own[fixture.id]),
            // Time, ground and invite, until it starts.
            onLongPress: progress != null && !fixture.started && own[fixture.id] != null
                ? () => showUpcomingSheet(
                      context,
                      ref,
                      UpcomingMatch.fixture(progress.tournament, own[fixture.id]!.fixture),
                    )
                : null,
          ),
          const SizedBox(height: 10),
        ],
        if (progress != null && progress.nextRound.isNotEmpty)
          FilledButton.icon(
            onPressed: () => _scheduleNextRound(context, ref, progress),
            icon: const Icon(Icons.emoji_events_rounded),
            label: Text(
              _nextRoundLabel(progress),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }
}

/// "Quarter-finals", or "Final" and "Round of 16" as they are.
String _roundTitle(String round, int games) => games == 1 || round.startsWith('Round of') ? round : '${round}s';

/// Where a game being played stands, in words: from the organiser's own
/// match ([own]), or live from the server's card of a watched one. Null
/// until that is read.
String? _liveStatus(WidgetRef ref, PageFixture fixture, FixtureProgress? own) {
  if (own?.match case final match?) return matchStatus(match);
  final matchId = fixture.matchId;
  return matchId == null ? null : ref.watch(publishedStatusProvider(matchId)).value;
}

/// Opens a fixture's match, or starts it through New match, filled in.
/// Watching (no [tournament] of one's own), a match begun opens read-only
/// and one not begun does nothing.
Future<void> _openFixture(
  BuildContext context,
  WidgetRef ref,
  PageFixture fixture,
  Tournament? tournament,
  FixtureProgress? item,
) async {
  final navigator = Navigator.of(context);
  if (tournament == null || item == null) {
    final matchId = fixture.matchId;
    if (matchId != null && fixture.started) {
      await navigator.push(MaterialPageRoute<void>(builder: (_) => WatchMatchScreen(matchId: matchId)));
    }
    return;
  }
  final match = item.match;
  if (match != null) {
    await navigator.push(
      MaterialPageRoute<void>(builder: (_) => ScoringScreen(matchId: match.setup.id)),
    );
  } else {
    await startFixtureMatch(context, ref, tournament, item.fixture);
  }
  if (context.mounted) ref.invalidate(matchListProvider);
}

/// Every knockout game, round by round, with the teams known so far and who
/// went through. A game that is set up opens like it does on Matches.
class _BracketTab extends ConsumerWidget {
  const _BracketTab({required this.page, this.progress});

  final CupPage page;

  /// The organiser's own tournament; null when watching.
  final TournamentProgress? progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = this.progress;
    final rounds = <String, List<PageGame>>{};
    for (final game in page.bracket) {
      (rounds[game.round] ??= []).add(game);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        for (final MapEntry(key: round, value: games) in rounds.entries) ...[
          SectionTitle(_roundTitle(round, games.length)),
          const SizedBox(height: 10),
          for (final game in games) ...[
            _BracketGameCard(
              game: game,
              fixture: page.fixtures.where((f) => f.id == game.id).firstOrNull,
              watching: progress == null,
              onOpen: (fixture) => _openFixture(
                context,
                ref,
                fixture,
                progress?.tournament,
                progress?.fixtures.where((f) => f.fixture.id == fixture.id).firstOrNull,
              ),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _BracketGameCard extends StatelessWidget {
  const _BracketGameCard({
    required this.game,
    required this.fixture,
    required this.onOpen,
    this.watching = false,
  });

  final PageGame game;

  /// The game once it is set up on Matches.
  final PageFixture? fixture;
  final bool watching;
  final ValueChanged<PageFixture> onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final item = fixture;
    final winner = game.winnerTeamId;
    final date = item?.scheduledAt;
    final status = switch (item) {
      null when game.a.teamId != null && game.b.teamId != null =>
        watching ? 'Teams known' : 'Ready: set up on Matches',
      null => null,
      _ when winner != null => null,
      _ when !item.started => date == null ? (watching ? 'Not started' : 'Tap to start') : fixtureDate(date),
      _ when item.finished => 'Super Over to come',
      _ => 'Live',
    };
    final isFinal = game.id == finalFixtureId;

    Widget side(PageSide from) {
      final known = from.teamId != null;
      final won = known && winner == from.teamId;
      final lost = known && winner != null && !won;
      final name = from.name;
      return Row(
        children: [
          if (known)
            TeamBadge(name: name, size: 28)
          else
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: scheme.outlineVariant),
              ),
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.bodyLarge?.copyWith(
                fontWeight: won ? FontWeight.w800 : FontWeight.w600,
                fontStyle: known ? null : FontStyle.italic,
                color: won ? scheme.primary : (known && !lost ? null : scheme.onSurfaceVariant),
              ),
            ),
          ),
          if (from.bye) ...[
            const SizedBox(width: 8),
            Text('bye', style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
          ],
          if (won) ...[
            const SizedBox(width: 8),
            Icon(
              isFinal ? Icons.emoji_events_rounded : Icons.check_circle_rounded,
              size: 20,
              color: isFinal ? AppColors.four : scheme.primary,
            ),
          ],
        ],
      );
    }

    return SurfacePanel(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: item == null ? null : () => onOpen(item),
        child: Container(
          decoration: isFinal
              ? const BoxDecoration(border: Border(left: BorderSide(color: AppColors.four, width: 4)))
              : null,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: SectionLabel(game.label)),
                  if (status != null) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        status,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelSmall?.copyWith(
                          color: status == 'Live' ? scheme.primary : scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              side(game.a),
              const SizedBox(height: 8),
              side(game.b),
            ],
          ),
        ),
      ),
    );
  }
}

/// A knockout game whose teams no longer follow from the results. Until it
/// starts it can be corrected. Once played, only its scorer can decide.
class _OutdatedFixture extends StatelessWidget {
  const _OutdatedFixture({
    required this.fixture,
    required this.tournament,
    required this.started,
    required this.onUpdate,
  });

  final Fixture fixture;
  final Tournament tournament;
  final bool started;
  final VoidCallback onUpdate;

  @override
  Widget build(BuildContext context) {
    final teams = '${tournament.teamById(fixture.teamAId).name} v '
        '${tournament.teamById(fixture.teamBId).name}';
    return SurfacePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel('Results changed'),
          const SizedBox(height: 6),
          Text(
            started
                ? '${fixture.label} was played by different teams. It should now be '
                    '$teams. Delete that match from Home to replay it.'
                : '${fixture.label} should now be $teams.',
          ),
          if (!started) ...[
            const SizedBox(height: 10),
            FilledButton(onPressed: onUpdate, child: Text('Update ${fixture.label}')),
          ],
        ],
      ),
    );
  }
}

class _TableTab extends StatelessWidget {
  const _TableTab({required this.page});

  final CupPage page;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final group in page.tables) ...[
            if (group.name case final name?) ...[
              SectionLabel(name),
              const SizedBox(height: 8),
            ],
            for (var i = 0; i < group.teams.length; i++) ...[
              teamRow(context, i + 1, group.teams[i]),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 12),
          ],
        ],
      );
}

class _ChampionBanner extends StatelessWidget {
  const _ChampionBanner({required this.name, this.bestPlayer, this.prize});

  final String name;
  final String? bestPlayer;

  /// The first prize, which is the winner's.
  final String? prize;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: AppColors.heroGradient,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.four.withValues(alpha: 0.45)),
          boxShadow: AppColors.glow(AppColors.four, strength: 0.18, blur: 24),
        ),
        child: Row(
          children: [
            const PopIn(child: Icon(Icons.emoji_events_rounded, size: 44, color: AppColors.four)),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'CHAMPIONS',
                    style: TextStyle(color: AppColors.four, letterSpacing: 2, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: scoreStyle(26, color: Colors.white),
                  ),
                  if (prize case final prize?) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Wins $prize',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppColors.four, fontWeight: FontWeight.w800),
                    ),
                  ],
                  if (bestPlayer case final player?) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Player of the Tournament: $player',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
}

/// Shown on a Super Over that no longer decides anything.
const _unneededText = 'Not needed: the result changed';

class _FixtureCard extends StatelessWidget {
  const _FixtureCard({
    required this.fixture,
    required this.onTap,
    required this.onLongPress,
    this.liveStatus,
    this.watching = false,
  });

  final bool watching;
  final PageFixture fixture;

  /// Where a game being played stands, once known.
  final String? liveStatus;
  final VoidCallback onTap;

  /// Sets the time and ground, or sends an invite.
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    // A Super Over left over from a corrected result
    // ([TournamentProgress.unneededDeciders]).
    final unneeded = fixture.unneeded;
    final date = fixture.scheduledAt;
    final when = [if (date != null) fixtureDate(date), ?fixture.venue].join(' · ');

    // One never started is not offered: starting it would decide nothing.
    final idle = unneeded && !fixture.started;
    return SurfacePanel(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: idle ? () => showMessage(context, _unneededText) : onTap,
        onLongPress: idle ? null : onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: SectionLabel(fixture.label)),
                  if (when.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        when,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${fixture.teamA} v ${fixture.teamB}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                switch (fixture) {
                  _ when unneeded => _unneededText,
                  PageFixture(:final result?) => result,
                  PageFixture(live: true) => liveStatus ?? 'Live',
                  _ => watching ? 'Not started' : 'Tap to start',
                },
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall?.copyWith(
                  color: fixture.finished && !unneeded ? scheme.primary : scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
