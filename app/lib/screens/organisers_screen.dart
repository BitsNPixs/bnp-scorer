import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/cloud_cups.dart';
import '../data/pavilion_organisers.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/format.dart';
import '../ui/inputs.dart';
import '../widgets/avatars.dart';
import '../widgets/cup_details.dart';
import '../widgets/stat_widgets.dart';
import '../widgets/surface_panel.dart';
import 'person_page_screen.dart';
import 'watch_tournament_screen.dart';

const _pause = Duration(milliseconds: 300);

/// "Marthandam, Nagercoil", or a plain line when no cup named a town.
String organiserTowns(Organiser organiser) =>
    organiser.towns.isEmpty ? 'Town not given' : organiser.towns.take(3).join(', ');

/// Their latest cup as a short tile value: "On now" while its games run,
/// "Soon" before the first, else how long ago it ended ("3d", "2w").
String latestCupText(Organiser organiser, DateTime now) {
  final latest = organiser.cups.first.tournament;
  final range = latest.dateRange;
  if (range != null && !now.isBefore(range.first) && !now.isAfter(range.last)) return 'On now';
  if (range != null && now.isBefore(range.first)) return 'Soon';
  return doneAgo(organiser.lastActive, now);
}

/// The Pavilion's Organisers: who runs cups, from the cups they published.
/// Nobody lists themselves: running a published cup is what puts you here.
class OrganisersScreen extends ConsumerStatefulWidget {
  const OrganisersScreen({super.key});

  @override
  ConsumerState<OrganisersScreen> createState() => _OrganisersScreenState();
}

class _OrganisersScreenState extends ConsumerState<OrganisersScreen> {
  final _search = TextEditingController();
  Timer? _timer;
  String _asked = '';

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
    final organisers = ref.watch(organisersProvider);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: const Text('Organisers')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: fieldDecoration(context, 'Search by name or town', icon: Icons.search_rounded),
          ),
          const SizedBox(height: 8),
          Text(
            'Everyone who runs a cup in BNP Scorer while signed in is here, with the cups they ran.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted),
          ),
          const SizedBox(height: 12),
          ...switch (organisers) {
            AsyncData(:final value) => () {
                final shown = searchOrganisers(value, _asked);
                if (shown.isEmpty) {
                  return [
                    StatsEmpty(
                      message: _asked.isEmpty
                          ? 'No cups published yet. Run one from + › New tournament, signed in.'
                          : 'No organiser matches. Try another name or town.',
                    ),
                  ];
                }
                return [for (final o in shown) OrganiserCard(organiser: o)];
              }(),
            AsyncError() => [
                Text('Could not load organisers. Check your connection and try again.', style: TextStyle(color: muted)),
              ],
            _ => const [Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))],
          },
        ],
      ),
    );
  }
}

/// One organiser in the list: who, where, and how many cups.
class OrganiserCard extends StatelessWidget {
  const OrganiserCard({super.key, required this.organiser});

  final Organiser organiser;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final cups = organiser.cups.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: scheme.outlineVariant)),
        child: InkWell(
          key: ValueKey('organiser:${organiser.uid}'),
          borderRadius: BorderRadius.circular(18),
          onTap: () => openOrganiser(context, organiser),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                PlayerAvatar(name: organiser.name, radius: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        organiser.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        organiserTowns(organiser),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      Text(
                        'Latest: ${organiser.cups.first.tournament.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('$cups', style: scoreStyle(26, color: scheme.primary, weight: FontWeight.w800)),
                    Text(cups == 1 ? 'cup' : 'cups', style: text.bodySmall),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens an organiser's page.
Future<void> openOrganiser(BuildContext context, Organiser organiser) => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => OrganiserPageScreen(organiser: organiser)),
    );

/// An organiser's page: their numbers and every cup they published, newest
/// first, each opening to watch. Read fresh by their account, so it holds
/// cups older than the list's window too.
class OrganiserPageScreen extends ConsumerWidget {
  const OrganiserPageScreen({super.key, required this.organiser});

  final Organiser organiser;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cups = ref.watch(organiserCupsProvider(organiser.uid));
    // Their own cups, read by account; until then, what the list knew.
    final shown = switch (cups.value) {
      final List<PublishedTournament> list when list.isNotEmpty =>
        Organiser(uid: organiser.uid, name: list.first.ownerName, cups: list),
      _ => organiser,
    };
    final now = ref.watch(clockProvider)();
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.nightRaised,
        foregroundColor: Colors.white,
        scrolledUnderElevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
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
                  child: PlayerAvatar(name: shown.name, radius: 42),
                ),
                const SizedBox(height: 10),
                Text(
                  shown.name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                ),
                Text(
                  'Organiser · ${organiserTowns(shown)}',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(child: HeaderTile(value: '${shown.cups.length}', label: 'Cups run')),
                    const SizedBox(width: 8),
                    Expanded(child: HeaderTile(value: '${shown.teams}', label: 'Teams')),
                    const SizedBox(width: 8),
                    Expanded(child: HeaderTile(value: latestCupText(shown, now), label: 'Latest cup')),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionLabel('Cups · ${shown.cups.length}'),
                const SizedBox(height: 8),
                for (final cup in shown.cups) _CupRow(published: cup),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CupRow extends StatelessWidget {
  const _CupRow({required this.published});

  final PublishedTournament published;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final t = published.tournament;
    final played = t.fixtures.where((f) => f.matchId != null).length;
    final facts = cupFacts(t);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: cardShape(context, radius: 16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('cup:${t.id}'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => WatchTournamentScreen(tournamentId: t.id)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                CupLogo(logoUrl: t.logoUrl, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                      Text(
                        '${t.teams.length} teams · $played of ${t.fixtures.length} played',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      if (facts.isNotEmpty)
                        Text(facts, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: text.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
