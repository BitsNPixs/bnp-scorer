import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/scorers.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/format.dart';
import '../ui/inputs.dart';
import '../widgets/avatars.dart';
import '../widgets/scoring_sheets.dart';
import '../widgets/stat_widgets.dart';
import 'scorer_edit_screen.dart';
import 'scorer_page_screen.dart';

/// How long typing must pause before the search asks the cloud.
const _pause = Duration(milliseconds: 400);

/// Which scorers the list shows, by what they charge.
enum ScorerFilter {
  all('All'),
  free('Free'),
  paid('Paid');

  const ScorerFilter(this.label);

  final String label;

  bool shows(ScorerListing listing) => switch (this) {
        all => true,
        free => listing.free,
        paid => !listing.free,
      };
}

/// Opens the form to list yourself (or change your listing). Signed out, it
/// asks to sign in first.
Future<void> openScorerForm(BuildContext context, WidgetRef ref, {ScorerListing? listing}) async {
  if (ref.read(accountsProvider).current == null) {
    showMessage(context, 'Sign in from Settings to list yourself.');
    return;
  }
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ScorerEditScreen(listing: listing)));
}

/// The Pavilion's scorers: search by name or town, free or paid, open one,
/// or list yourself.
class ScorersScreen extends ConsumerStatefulWidget {
  const ScorersScreen({super.key});

  @override
  ConsumerState<ScorersScreen> createState() => _ScorersScreenState();
}

class _ScorersScreenState extends ConsumerState<ScorersScreen> {
  final _search = TextEditingController();
  Timer? _timer;
  String _asked = '';
  ScorerFilter _filter = ScorerFilter.all;

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      _timer?.cancel();
      _timer = Timer(_pause, () {
        if (mounted) setState(() => _asked = _search.text.trim());
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final results = ref.watch(scorerSearchProvider(_asked));
    final me = ref.watch(accountsProvider).current;
    final mine = me == null ? null : ref.watch(scorerListingProvider(me.uid));
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: const Text('Scorers')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: fieldDecoration(context, 'Search by name or town', icon: Icons.search_rounded),
          ),
          const SizedBox(height: 10),
          OptionChips<ScorerFilter>(
            options: ScorerFilter.values,
            labelOf: (f) => f.label,
            selected: _filter,
            color: Theme.of(context).colorScheme.primary,
            onSelected: (f) => setState(() => _filter = f),
          ),
          const SizedBox(height: 12),
          // Waits for the own listing to load, so the offer does not flash.
          if (mine == null || mine is AsyncData<ScorerListing?>) _Offer(listing: mine?.value),
          ...switch (results) {
            AsyncData(:final value) => () {
                final shown = [for (final s in value) if (_filter.shows(s)) s];
                if (shown.isEmpty) {
                  return [
                    StatsEmpty(
                      message: _asked.isEmpty && _filter == ScorerFilter.all
                          ? 'No scorers listed yet. Score matches? Be the first.'
                          : 'No scorer matches. Try another name or town.',
                    ),
                  ];
                }
                return [for (final s in shown) ScorerCard(listing: s)];
              }(),
            AsyncError() => [
                Text('Could not load scorers. Check your connection and try again.', style: TextStyle(color: muted)),
              ],
            _ => const [Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))],
          },
        ],
      ),
    );
  }
}

/// "Do you score matches?" until you are listed; then a way back to your
/// listing.
class _Offer extends ConsumerWidget {
  const _Offer({required this.listing});

  /// The signed-in scorer's own listing, if they have one.
  final ScorerListing? listing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listed = listing;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: BoxDecoration(gradient: AppColors.heroGradient, borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    listed == null ? 'Do you score matches?' : "You're listed",
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    listed == null
                        ? 'List yourself so teams near you can ask you.'
                        : 'Teams can find you. Change your details any time.',
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            FilledButton(
              key: const ValueKey('scorer-offer'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.neon,
                foregroundColor: AppColors.night,
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: () async {
                if (listed != null) {
                  await openScorer(context, listed);
                } else {
                  await openScorerForm(context, ref);
                }
              },
              child: Text(listed == null ? 'List me' : 'See it'),
            ),
          ],
        ),
      ),
    );
  }
}

/// One scorer in the list: photo, name, where, what they charge, and the
/// matches they really scored.
class ScorerCard extends ConsumerWidget {
  const ScorerCard({super.key, required this.listing});

  final ScorerListing listing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final scored = ref.watch(matchesScoredProvider(listing.uid)).value;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: InkWell(
          key: ValueKey('scorer:${listing.uid}'),
          borderRadius: BorderRadius.circular(18),
          onTap: () => openScorer(context, listing),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                PlayerAvatar(name: listing.name, photoUrl: listing.photoUrl, radius: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        listing.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        scorerPlaces(listing),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          scorerCharge(listing),
                          style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w700, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
                if (scored != null) ...[
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('$scored', style: scoreStyle(26, color: scheme.primary, weight: FontWeight.w800)),
                      Text(scored == 1 ? 'match' : 'matches', style: text.bodySmall),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Where a scorer is and goes: "Kochi · Aluva, Kakkanad".
String scorerPlaces(ScorerListing listing) => [listing.town, ?listing.places].join(' · ');

/// What a scorer charges, in a player's words.
String scorerCharge(ScorerListing listing) => switch (listing.fee) {
      null => 'Free',
      final fee => '${rupees(fee)} a match',
    };
