import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/external_links.dart';
import '../data/scorers.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../widgets/avatars.dart';
import '../widgets/match_card.dart';
import '../widgets/stat_widgets.dart';
import '../widgets/surface_panel.dart';
import 'ground_page_screen.dart';
import 'scorers_screen.dart';
import 'scoring_screen.dart';
import 'watch_match_screen.dart';

/// How many of a scorer's matches their page lists, newest first.
const shownScoredMatches = 20;

/// Why a scorer's listing is wrong, in a player's words.
const scorerReportReasons = ['Wrong details', 'Not a real scorer', 'Rude or fake', 'Something else'];

/// Opens a scorer's page.
Future<void> openScorer(BuildContext context, ScorerListing listing) => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => ScorerPageScreen(listing: listing)),
    );

/// How long ago, as a short tile value: "Today", "3d", "2w", "5mo", "1y".
String scoredAgo(DateTime last, DateTime now) {
  final days = now.difference(last).inDays;
  if (days < 1) return 'Today';
  if (days < 7) return '${days}d';
  if (days < 30) return '${days ~/ 7}w';
  if (days < 365) return '${days ~/ 30}mo';
  return '${days ~/ 365}y';
}

/// The message Share sends about a scorer.
String scorerShareText(ScorerListing listing, int? scored) => [
      '🏏 ${listing.name}, cricket scorer · ${scorerPlaces(listing)}',
      if (scored != null && scored > 0) '$scored ${scored == 1 ? 'match' : 'matches'} scored on BNP Scorer',
      scorerCharge(listing),
      'Find scorers in BNP Scorer: Settings › Pavilion › Scorers',
    ].join('\n');

/// One scorer: big numbers from the matches they published, what they
/// charge, WhatsApp when they chose to show it, and the matches themselves.
/// The scorer changes or takes down their own listing here.
class ScorerPageScreen extends ConsumerWidget {
  const ScorerPageScreen({super.key, required this.listing});

  /// The listing as it was found; a fresh copy replaces it once read.
  final ScorerListing listing;

  Future<void> _whatsApp(BuildContext context, WidgetRef ref, ScorerListing listing) async {
    final opened = await ref.read(externalLinksProvider).open(
          whatsAppLink(
            listing.whatsApp!,
            message: 'Hi ${listing.name}, I found you on BNP Scorer. Can you score our match?',
          ),
        );
    if (!opened && context.mounted) showMessage(context, 'Could not open WhatsApp.', isError: true);
  }

  Future<void> _share(BuildContext context, WidgetRef ref, ScorerListing listing, int? scored) async {
    try {
      await ref.read(deviceFilesProvider).shareText(scorerShareText(listing, scored), subject: listing.name);
    } on Object catch (e) {
      if (context.mounted) showMessage(context, 'Could not open sharing: $e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final latest = ref.watch(scorerListingProvider(listing.uid));
    if (latest case AsyncData(value: null)) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('This scorer is no longer listed.')));
    }
    final shown = latest.value ?? listing;
    final mine = ref.watch(accountsProvider).current?.uid == shown.uid;
    final scored = ref.watch(matchesScoredProvider(shown.uid)).value;
    final matches = ref.watch(scorerMatchesProvider(shown.uid));
    final found = matches.value?.matches ?? const [];
    final now = ref.watch(clockProvider)();
    final scheme = Theme.of(context).colorScheme;

    final overs = [
      for (final m in found)
        for (final innings in m.state.innings) innings.legalBalls / innings.ballsPerOver,
    ].fold<double>(0, (a, b) => a + b).floor();
    // Only so many matches are read: past that, the overs are "at least".
    final moreThanRead = scored != null && scored > found.length;
    final last = found.isEmpty ? null : found.map((m) => m.record.updatedAt).reduce((a, b) => a.isAfter(b) ? a : b);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.nightRaised,
        foregroundColor: Colors.white,
        scrolledUnderElevation: 0,
        actions: [
          IconButton(
            tooltip: 'Share',
            icon: const Icon(Icons.share_rounded),
            onPressed: () => _share(context, ref, shown, scored),
          ),
          if (mine)
            IconButton(
              tooltip: 'Change my listing',
              icon: const Icon(Icons.edit_rounded),
              onPressed: () async {
                await openScorerForm(context, ref, listing: shown);
                ref.invalidate(scorerListingProvider(shown.uid));
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
            // Runs down from the bar's own colour, so bar and header are one.
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [AppColors.nightRaised, Color(0xFF0D1A0B)],
              ),
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: const BoxDecoration(color: AppColors.neon, shape: BoxShape.circle),
                  child: PlayerAvatar(name: shown.name, photoUrl: shown.photoUrl, radius: 42),
                ),
                const SizedBox(height: 10),
                Text(
                  shown.name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                ),
                Text('Scorer · ${shown.town}', style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(child: _Tile(value: scored == null ? '–' : '$scored', label: 'Matches scored')),
                    const SizedBox(width: 8),
                    Expanded(child: _Tile(value: '$overs${moreThanRead ? '+' : ''}', label: 'Overs scored')),
                    const SizedBox(width: 8),
                    Expanded(child: _Tile(value: last == null ? '–' : scoredAgo(last, now), label: 'Last scored')),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (shown.whatsApp != null) ...[
                  FilledButton.icon(
                    onPressed: () => _whatsApp(context, ref, shown),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                    icon: const Icon(Icons.chat_rounded),
                    label: const Text('WhatsApp to ask'),
                  ),
                  const SizedBox(height: 16),
                ],
                KeyValueTable(
                  title: 'About',
                  rows: [
                    ('Charges', scorerCharge(shown)),
                    ('Goes to', scorerPlaces(shown)),
                    if (shown.note case final note?) ('Note', note),
                  ],
                ),
                const SizedBox(height: 16),
                const SectionLabel('Matches scored'),
                const SizedBox(height: 8),
                if (matches.isLoading && found.isEmpty)
                  const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
                else if (matches.value?.cloudMissed ?? false)
                  Text('Could not load the matches. Check your connection.',
                      style: TextStyle(color: scheme.onSurfaceVariant))
                else if (found.isEmpty)
                  Text(
                    mine
                        ? 'No matches yet. Matches you score while signed in show here.'
                        : 'No matches scored in BNP Scorer yet.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  )
                else
                  for (final m in found.reversed.take(shownScoredMatches)) ...[
                    MatchCard(
                      summary: (record: m.record, state: m.state),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              m.onPhone ? ScoringScreen(matchId: m.record.id) : WatchMatchScreen(matchId: m.record.id),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                if (!mine) ...[
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton(
                      onPressed: () => showReportSheet(
                        context,
                        ref,
                        kind: 'scorer',
                        targetId: shown.uid,
                        reasons: scorerReportReasons,
                      ),
                      child: const Text('Something wrong with this listing? Report it'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A big number on the dark header.
class _Tile extends StatelessWidget {
  const _Tile({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(14)),
        child: Column(
          children: [
            Text(value, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: scoreStyle(28, color: AppColors.neon, weight: FontWeight.w800)),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ],
        ),
      );
}
