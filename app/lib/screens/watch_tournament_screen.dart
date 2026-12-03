import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/providers.dart';
import 'tournament_screen.dart';
import 'watch_match_screen.dart';

/// Someone else's published tournament, read-only and live: the same tabs as
/// the organiser sees, without anything to set up, edit or pay. It shows the
/// page the server keeps, one document, never the matches' balls.
///
/// A cup published seconds ago has no page yet; the screen fills in by
/// itself when the server has made it.
class WatchTournamentScreen extends ConsumerWidget {
  const WatchTournamentScreen({super.key, required this.tournamentId});

  final String tournamentId;

  static const goneMessage = 'This tournament is no longer published.';
  static const unreadableMessage =
      'This tournament cannot be shown. It may come from a newer version of BNP Scorer.';

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(watchedCupProvider(tournamentId)).when(
            loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
            error: (_, _) => const ScreenMessage(icon: Icons.report_outlined, text: unreadableMessage),
            data: (watched) => switch (watched) {
              null => const ScreenMessage(icon: Icons.cloud_off_rounded, text: goneMessage),
              (:final page, :final organiser) => TournamentView(page: page, organiser: organiser),
            },
          );
}
