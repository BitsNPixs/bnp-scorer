import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/grounds.dart';
import '../data/photo_store.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/inputs.dart';
import '../widgets/scoring_sheets.dart';
import '../widgets/stat_widgets.dart';
import 'ground_edit_screen.dart';
import 'ground_page_screen.dart';

/// How long typing must pause before the search asks the cloud.
const _pause = Duration(milliseconds: 400);

/// The Pavilion's grounds: search by name or town, pick a pitch, open one, or
/// add your own.
class GroundsScreen extends ConsumerStatefulWidget {
  const GroundsScreen({super.key});

  @override
  ConsumerState<GroundsScreen> createState() => _GroundsScreenState();
}

class _GroundsScreenState extends ConsumerState<GroundsScreen> {
  final _search = TextEditingController();
  Timer? _timer;
  String _asked = '';

  /// Null shows every pitch.
  Pitch? _pitch;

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

  Future<void> _add() async {
    if (ref.read(accountsProvider).current == null) {
      showMessage(context, 'Sign in from Settings to add a ground.');
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const GroundEditScreen()));
    if (mounted) ref.invalidate(groundSearchProvider);
  }

  @override
  Widget build(BuildContext context) {
    final results = ref.watch(groundSearchProvider(_asked));
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: const Text('Grounds')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add a ground'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        children: [
          TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: fieldDecoration(context, 'Search by name or town', icon: Icons.search_rounded),
          ),
          const SizedBox(height: 10),
          OptionChips<Pitch?>(
            options: const [null, ...Pitch.values],
            labelOf: (p) => p?.label ?? 'All',
            selected: _pitch,
            color: Theme.of(context).colorScheme.primary,
            onSelected: (p) => setState(() => _pitch = p),
          ),
          const SizedBox(height: 12),
          ...switch (results) {
            AsyncData(:final value) => () {
                final shown = [for (final g in value) if (_pitch == null || g.pitches.contains(_pitch)) g];
                if (shown.isEmpty) {
                  return [
                    StatsEmpty(
                      message: _asked.isEmpty && _pitch == null
                          ? 'No grounds yet. Add the one you play at, so teams can find it.'
                          : 'No ground matches. Try another name or town, or add it.',
                    ),
                  ];
                }
                return [for (final g in shown) _GroundCard(ground: g)];
              }(),
            AsyncError() => [
                Text('Could not load grounds. Check your connection and try again.', style: TextStyle(color: muted)),
              ],
            _ => const [Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))],
          },
        ],
      ),
    );
  }
}

class _GroundCard extends ConsumerWidget {
  const _GroundCard({required this.ground});

  final Ground ground;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final played = ref.watch(groundMatchesProvider(ground.id)).value?.matches.length;
    final tags = [
      for (final p in ground.pitches) p.label,
      if (ground.facilities.contains(Facility.floodLights)) Facility.floodLights.label,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: scheme.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: InkWell(
          key: ValueKey('ground:${ground.id}'),
          onTap: () => openGround(context, ground),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Stack(
                children: [
                  GroundPhoto(url: ground.photoUrls.firstOrNull, height: 120),
                  if (tags.isNotEmpty)
                    Positioned(
                      left: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                        child: Text(tags, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ground.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '${ground.town} · added by ${ground.ownerName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    if (played != null && played > 0) ...[
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text('$played', style: scoreStyle(22, color: scheme.primary, weight: FontWeight.w800)),
                          Text(played == 1 ? 'match' : 'matches', style: text.bodySmall),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A ground's (or place's) photo, or a pitch-green panel with [icon] when it
/// has none or the photo cannot load. Only photos from our own photo store
/// load.
class GroundPhoto extends StatelessWidget {
  const GroundPhoto({super.key, required this.url, required this.height, this.icon = Icons.stadium_rounded});

  final String? url;
  final double height;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      height: height,
      decoration: const BoxDecoration(gradient: AppColors.heroGradient),
      child: Center(child: Icon(icon, size: height / 3, color: AppColors.neon.withValues(alpha: 0.5))),
    );
    final trusted = trustedPhoto(url);
    if (trusted == null) return placeholder;
    return SizedBox(
      height: height,
      child: Image.network(trusted, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder),
    );
  }
}
