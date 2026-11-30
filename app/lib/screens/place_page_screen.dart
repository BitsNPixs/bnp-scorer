import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/external_links.dart';
import '../data/pavilion_places.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/format.dart';
import '../widgets/surface_panel.dart';
import 'ground_page_screen.dart';
import 'grounds_screen.dart';
import 'place_edit_screen.dart';
import 'places_screen.dart';

/// Opens a place's page.
Future<void> openPlace(BuildContext context, Place place) => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PlacePageScreen(place: place)),
    );

/// The message Share sends: the place, where, what it offers and its price.
String placeShareText(Place place) => [
      '🏏 ${place.name}, ${place.town}',
      if (place.tags.isNotEmpty) [for (final t in place.tags) t.label].join(' · '),
      if (place.fee case final fee?) '${rupees(fee)} ${place.kind.feeUnit}',
      ?place.timings,
      ?place.address,
      'Found on BNP Scorer',
    ].join('\n');

/// Why a place's listing is wrong, in a player's words.
const placeReportReasons = ['Wrong details', 'Closed or not real', 'Bad or rude photo', 'Something else'];

/// One academy or box cricket place: its photos, what it offers, price and
/// timings, a WhatsApp button when its owner chose to show one, and a way to
/// report it. Its owner can change or remove it.
class PlacePageScreen extends ConsumerWidget {
  const PlacePageScreen({super.key, required this.place});

  /// The place as it was found; a fresh copy replaces it once read.
  final Place place;

  Future<void> _whatsApp(BuildContext context, WidgetRef ref, Place place) async {
    final opened = await ref.read(externalLinksProvider).open(
          whatsAppLink(place.whatsApp!, message: place.kind.whatsAppMessage),
        );
    if (!opened && context.mounted) showMessage(context, 'Could not open WhatsApp.', isError: true);
  }

  Future<void> _share(BuildContext context, WidgetRef ref, Place place) async {
    try {
      await ref.read(deviceFilesProvider).shareText(placeShareText(place), subject: place.name);
    } on Object catch (e) {
      if (context.mounted) showMessage(context, 'Could not open sharing: $e', isError: true);
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Place place) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove ${place.name}?'),
        content: const Text('Players will no longer find it.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.wicket, minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (sure != true || !context.mounted) return;
    final photos = ref.read(photoStoreProvider);
    try {
      await ref.read(cloudPlacesProvider)!.delete(place.kind, place.id);
    } on Object catch (e) {
      if (context.mounted) showMessage(context, 'Could not remove it: $e', isError: true);
      return;
    }
    for (var slot = 0; slot < place.photoUrls.length; slot++) {
      // Best effort: a photo left behind is not shown anywhere.
      photos?.removeGroundPhoto(place.id, slot).catchError((Object _) {});
    }
    if (!context.mounted) return;
    ref.invalidate(placeSearchProvider);
    showMessage(context, 'Removed ${place.name}.');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final latest = ref.watch(placeProvider((place.kind, place.id)));
    if (latest case AsyncData(value: null)) {
      return Scaffold(appBar: AppBar(), body: Center(child: Text('This ${place.kind.one} has been removed.')));
    }
    final shown = latest.value ?? place;
    final mine = ref.watch(accountsProvider).current?.uid == shown.ownerUid;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final fee = shown.fee;
    final timings = shown.timings;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 220,
            foregroundColor: Colors.white,
            backgroundColor: AppColors.night,
            actions: [
              IconButton(
                tooltip: 'Share',
                icon: const Icon(Icons.share_rounded),
                onPressed: () => _share(context, ref, shown),
              ),
              if (mine) ...[
                IconButton(
                  tooltip: 'Change details',
                  icon: const Icon(Icons.edit_rounded),
                  onPressed: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => PlaceEditScreen(kind: shown.kind, place: shown)),
                    );
                    ref.invalidate(placeProvider((shown.kind, shown.id)));
                  },
                ),
                IconButton(
                  tooltip: 'Remove',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => _delete(context, ref, shown),
                ),
              ],
            ],
            flexibleSpace: FlexibleSpaceBar(
              titlePadding: const EdgeInsetsDirectional.only(start: 56, bottom: 14, end: 96),
              title: Text(
                shown.name.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: scoreStyle(20, color: Colors.white, weight: FontWeight.w800),
              ),
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (shown.photoUrls.length < 2)
                    GroundPhoto(url: shown.photoUrls.firstOrNull, height: 280, icon: placeIcon(shown.kind))
                  else
                    PageView(children: [for (final u in shown.photoUrls) GroundPhoto(url: u, height: 280, icon: placeIcon(shown.kind))]),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black38, Colors.transparent, Colors.black54],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            sliver: SliverList.list(
              children: [
                Text(
                  [shown.town, 'added by ${shown.ownerName}'].join(' · '),
                  style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
                if (shown.address case final address?) ...[
                  const SizedBox(height: 4),
                  SelectableText(address, style: text.bodyMedium),
                ],
                if (shown.whatsApp != null) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => _whatsApp(context, ref, shown),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.chat_rounded),
                    label: Text(shown.kind == PlaceKind.academy ? 'WhatsApp to ask' : 'WhatsApp to book'),
                  ),
                ],
                if (fee != null || timings != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (fee != null)
                        Expanded(
                          // The score font has no ₹, so the sign goes with the label.
                          child: _Fact(value: rupees(fee).replaceFirst('₹', ''), label: '₹ ${shown.kind.feeUnit}'),
                        ),
                      if (fee != null && timings != null) const SizedBox(width: 8),
                      if (timings != null)
                        Expanded(child: _Fact(value: timings, label: 'When', small: true)),
                    ],
                  ),
                ],
                if (shown.tags.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in shown.kind.tags)
                        if (shown.tags.contains(t)) Chip(label: Text(t.label), visualDensity: VisualDensity.compact),
                    ],
                  ),
                ],
                if (shown.note case final note?) ...[
                  const SizedBox(height: 12),
                  SurfacePanel(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SectionLabel('Note'),
                        const SizedBox(height: 6),
                        Text(note, style: text.bodyMedium),
                      ],
                    ),
                  ),
                ],
                if (!mine) ...[
                  const SizedBox(height: 16),
                  Center(
                    child: TextButton(
                      onPressed: () => showReportSheet(
                        context,
                        ref,
                        kind: shown.kind.collection,
                        targetId: shown.id,
                        reasons: placeReportReasons,
                      ),
                      child: Text('Something wrong with this ${shown.kind.one}? Report it'),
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

class _Fact extends StatelessWidget {
  const _Fact({required this.value, required this.label, this.small = false});

  final String value;
  final String label;

  /// Typed text such as opening hours, in the body font rather than the
  /// score font.
  final bool small;

  @override
  Widget build(BuildContext context) => SurfacePanel(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              maxLines: small ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: small
                  ? Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)
                  : scoreStyle(24, color: Theme.of(context).colorScheme.primary, weight: FontWeight.w800),
            ),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      );
}
