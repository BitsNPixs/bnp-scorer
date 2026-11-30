import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/pavilion_places.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/format.dart';
import '../ui/inputs.dart';
import '../widgets/scoring_sheets.dart';
import '../widgets/stat_widgets.dart';
import 'grounds_screen.dart';
import 'place_edit_screen.dart';
import 'place_page_screen.dart';

/// How long typing must pause before the search asks the cloud.
const _pause = Duration(milliseconds: 400);

/// The picture for a kind of place, where it has no photo.
IconData placeIcon(PlaceKind kind) => switch (kind) {
      PlaceKind.academy => Icons.school_rounded,
      PlaceKind.box => Icons.grid_on_rounded,
    };

/// The line under a place's name: its town, and when it is open.
String placeLine(Place place) => [place.town, ?place.timings].join(' · ');

/// The Pavilion's academies, or box cricket and nets: search by name or
/// town, narrow by what they offer, open one, or add your own.
class PlacesScreen extends ConsumerStatefulWidget {
  const PlacesScreen({super.key, required this.kind});

  final PlaceKind kind;

  @override
  ConsumerState<PlacesScreen> createState() => _PlacesScreenState();
}

class _PlacesScreenState extends ConsumerState<PlacesScreen> {
  final _search = TextEditingController();
  Timer? _timer;
  String _asked = '';

  /// Null shows every place.
  PlaceTag? _tag;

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
      showMessage(context, 'Sign in from Settings to add one.');
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PlaceEditScreen(kind: widget.kind)));
    if (mounted) ref.invalidate(placeSearchProvider);
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final results = ref.watch(placeSearchProvider((kind, _asked)));
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: Text(kind.title)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add_rounded),
        label: Text(kind.add),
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
          OptionChips<PlaceTag?>(
            options: [null, ...kind.filters],
            labelOf: (t) => t?.label ?? 'All',
            selected: _tag,
            color: Theme.of(context).colorScheme.primary,
            onSelected: (t) => setState(() => _tag = t),
          ),
          const SizedBox(height: 12),
          ...switch (results) {
            AsyncData(:final value) => () {
                final shown = [for (final p in value) if (_tag == null || p.tags.contains(_tag)) p];
                if (shown.isEmpty) {
                  return [
                    StatsEmpty(
                      message: _asked.isEmpty && _tag == null
                          ? kind.empty
                          : 'Nothing matches. Try another name or town, or add it.',
                    ),
                  ];
                }
                return [for (final p in shown) PlaceCard(place: p)];
              }(),
            AsyncError() => [
                Text('Could not load them. Check your connection and try again.', style: TextStyle(color: muted)),
              ],
            _ => const [Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))],
          },
        ],
      ),
    );
  }
}

/// One place in the list: a photo with what it offers, its name, where and
/// when, and its price.
class PlaceCard extends StatelessWidget {
  const PlaceCard({super.key, required this.place});

  final Place place;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final tags = [for (final t in place.tags) t.label].take(3).join(' · ');
    final fee = place.fee;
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
          key: ValueKey('place:${place.id}'),
          onTap: () => openPlace(context, place),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Stack(
                children: [
                  GroundPhoto(url: place.photoUrls.firstOrNull, height: 110, icon: placeIcon(place.kind)),
                  if (tags.isNotEmpty)
                    Positioned(
                      left: 10,
                      right: 10,
                      bottom: 10,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                          child: Text(
                            tags,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12),
                          ),
                        ),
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
                            place.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            placeLine(place),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    if (fee != null) ...[
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          // The score font has no ₹, so the sign goes with the label.
                          Text(rupees(fee).replaceFirst('₹', ''),
                              style: scoreStyle(22, color: scheme.primary, weight: FontWeight.w800)),
                          Text('₹ ${place.kind.feeUnit}', style: text.bodySmall),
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
