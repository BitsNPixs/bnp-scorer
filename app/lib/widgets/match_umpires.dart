import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/pavilion_people.dart';
import '../screens/person_page_screen.dart';
import '../state/providers.dart';
import '../ui/feedback.dart';
import 'surface_panel.dart';

/// Who umpired a match, on its Result tab. A listed umpire's name opens
/// their page in the Pavilion.
class MatchUmpires extends ConsumerWidget {
  const MatchUmpires({super.key, required this.umpires});

  final List<Umpire> umpires;

  Future<void> _open(BuildContext context, WidgetRef ref, Umpire umpire) async {
    final cloud = ref.read(cloudPeopleProvider);
    if (cloud == null) return;
    final PersonListing? listing;
    try {
      listing = await cloud.byUid(PavilionRole.umpire, umpire.uid!);
    } on Object {
      if (context.mounted) showMessage(context, 'Could not open it. Check your connection.', isError: true);
      return;
    }
    if (!context.mounted) return;
    if (listing == null) {
      showMessage(context, '${umpire.name} is no longer listed.');
      return;
    }
    await openPerson(context, listing);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final canOpen = ref.watch(cloudPeopleProvider) != null;
    final name = text.bodyLarge!.copyWith(fontWeight: FontWeight.w600);
    return SurfacePanel(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.sports_rounded, size: 18, color: scheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Text(umpires.length == 1 ? 'Umpire' : 'Umpires',
                  style: text.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final u in umpires)
                if (u.uid != null && canOpen)
                  // Built from the theme's text, so it keeps the app's font.
                  InkWell(
                    key: ValueKey('match-umpire:${u.uid}'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _open(context, ref, u),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(u.name, style: name.copyWith(color: scheme.primary)),
                          Icon(Icons.chevron_right_rounded, size: 20, color: scheme.primary),
                        ],
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                    child: Text(u.name, style: name),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}
