import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/external_links.dart';
import '../data/pavilion_people.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../widgets/avatars.dart';
import '../widgets/match_card.dart';
import '../widgets/stat_widgets.dart';
import '../widgets/surface_panel.dart';
import 'ground_page_screen.dart';
import 'people_screen.dart';
import 'scoring_screen.dart';
import 'watch_match_screen.dart';

/// How many of someone's matches their page lists, newest first.
const shownPersonMatches = 20;

/// Why a scorer's or umpire's listing is wrong, in a player's words.
List<String> personReportReasons(PavilionRole role) =>
    ['Wrong details', 'Not a real ${role.person}', 'Rude or fake', 'Something else'];

/// Opens someone's page in the Pavilion.
Future<void> openPerson(BuildContext context, PersonListing listing) => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PersonPageScreen(listing: listing)),
    );

/// How long ago, as a short tile value: "Today", "3d", "2w", "5mo", "1y".
String doneAgo(DateTime last, DateTime now) {
  final days = now.difference(last).inDays;
  if (days < 1) return 'Today';
  if (days < 7) return '${days}d';
  if (days < 30) return '${days ~/ 7}w';
  if (days < 365) return '${days ~/ 30}mo';
  return '${days ~/ 365}y';
}

/// The message Share sends about someone.
String personShareText(PersonListing listing, int? done) {
  final role = listing.role;
  return [
    '🏏 ${listing.name}, cricket ${role.person} · ${personPlaces(listing)}',
    if (done != null && done > 0) '$done ${done == 1 ? 'match' : 'matches'} ${role.did} on BNP Scorer',
    personCharge(listing),
    'Find ${role.person}s in BNP Scorer: Settings › Pavilion › ${role.title}',
  ].join('\n');
}

/// One scorer or umpire: big numbers from published matches, what they
/// charge, WhatsApp when they chose to show it, and the matches themselves.
/// They change or take down their own listing here, and an umpire hides a
/// match they did not umpire.
class PersonPageScreen extends ConsumerWidget {
  const PersonPageScreen({super.key, required this.listing});

  /// The listing as it was found; a fresh copy replaces it once read.
  final PersonListing listing;

  Future<void> _whatsApp(BuildContext context, WidgetRef ref, PersonListing listing) async {
    final opened = await ref.read(externalLinksProvider).open(
          whatsAppLink(
            listing.whatsApp!,
            message: 'Hi ${listing.name}, I found you on BNP Scorer. Can you ${listing.role.doWord} our match?',
          ),
        );
    if (!opened && context.mounted) showMessage(context, 'Could not open WhatsApp.', isError: true);
  }

  Future<void> _share(BuildContext context, WidgetRef ref, PersonListing listing, int? done) async {
    try {
      await ref.read(deviceFilesProvider).shareText(personShareText(listing, done), subject: listing.name);
    } on Object catch (e) {
      if (context.mounted) showMessage(context, 'Could not open sharing: $e', isError: true);
    }
  }

  /// Saves which matches are hidden; an empty list shows them all again.
  Future<void> _setHidden(BuildContext context, WidgetRef ref, PersonListing listing, List<String> hidden) async {
    final cloud = ref.read(cloudPeopleProvider);
    if (cloud == null) return;
    try {
      await cloud.save(listing.withHidden(hidden));
    } on Object catch (e) {
      if (context.mounted) showMessage(context, 'Could not save that: $e', isError: true);
      return;
    }
    ref.invalidate(personListingProvider((listing.role, listing.uid)));
    if (context.mounted) {
      showMessage(context, hidden.length > listing.hiddenMatchIds.length ? 'Hidden. It no longer counts.' : 'Shown again.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = listing.role;
    final key = (role, listing.uid);
    final latest = ref.watch(personListingProvider(key));
    if (latest case AsyncData(value: null)) {
      return Scaffold(appBar: AppBar(), body: Center(child: Text('This ${role.person} is no longer listed.')));
    }
    final shown = latest.value ?? listing;
    final mine = ref.watch(accountsProvider).current?.uid == shown.uid;
    final counted = ref.watch(matchesDoneProvider(key)).value;
    final matches = ref.watch(personMatchesProvider(key));
    final hidden = shown.hiddenMatchIds.toSet();
    final all = matches.value?.matches ?? const [];
    final found = [for (final m in all) if (!hidden.contains(m.record.id)) m];
    final now = ref.watch(clockProvider)();
    final scheme = Theme.of(context).colorScheme;

    // Every match read: count what is left; past that, the cloud's count
    // less the hidden ones.
    final readAll = counted != null && counted <= all.length;
    final done = readAll ? found.length : shownCount(counted, shown);
    final overs = [
      for (final m in found)
        for (final innings in m.state.innings) innings.legalBalls / innings.ballsPerOver,
    ].fold<double>(0, (a, b) => a + b).floor();
    final last = found.isEmpty ? null : found.map((m) => m.record.updatedAt).reduce((a, b) => a.isAfter(b) ? a : b);
    final canHide = mine && role == PavilionRole.umpire;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.nightRaised,
        foregroundColor: Colors.white,
        scrolledUnderElevation: 0,
        actions: [
          IconButton(
            tooltip: 'Share',
            icon: const Icon(Icons.share_rounded),
            onPressed: () => _share(context, ref, shown, done),
          ),
          if (mine)
            IconButton(
              tooltip: 'Change my listing',
              icon: const Icon(Icons.edit_rounded),
              onPressed: () async {
                await openPersonForm(context, ref, role, listing: shown);
                ref.invalidate(personListingProvider(key));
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
                Text('${role.personTitle} · ${shown.town}', style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(child: HeaderTile(value: done == null ? '–' : '$done', label: 'Matches ${role.did}')),
                    const SizedBox(width: 8),
                    Expanded(child: HeaderTile(value: '$overs${readAll || counted == null ? '' : '+'}', label: 'Overs ${role.did}')),
                    const SizedBox(width: 8),
                    Expanded(child: HeaderTile(value: last == null ? '–' : doneAgo(last, now), label: 'Last ${role.did}')),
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
                    ('Charges', personCharge(shown)),
                    ('Goes to', personPlaces(shown)),
                    if (shown.note case final note?) ('Note', note),
                  ],
                ),
                const SizedBox(height: 16),
                SectionLabel('Matches ${role.did}'),
                const SizedBox(height: 8),
                if (matches.isLoading && all.isEmpty)
                  const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
                else if (matches.value?.cloudMissed ?? false)
                  Text('Could not load the matches. Check your connection.',
                      style: TextStyle(color: scheme.onSurfaceVariant))
                else if (found.isEmpty)
                  Text(
                    switch ((mine, role)) {
                      (true, PavilionRole.scorer) => 'No matches yet. Matches you score while signed in show here.',
                      (true, PavilionRole.umpire) =>
                        'No matches yet. When a scorer picks you as umpire on New match, the match shows here.',
                      _ => 'No matches ${role.did} in BNP Scorer yet.',
                    },
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  )
                else
                  for (final m in found.reversed.take(shownPersonMatches)) ...[
                    MatchCard(
                      summary: (record: m.record, state: m.state),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              m.onPhone ? ScoringScreen(matchId: m.record.id) : WatchMatchScreen(matchId: m.record.id),
                        ),
                      ),
                    ),
                    if (canHide)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          key: ValueKey('hide:${m.record.id}'),
                          onPressed: shown.hiddenMatchIds.length >= maxHiddenMatches
                              ? null
                              : () => _setHidden(context, ref, shown, [...shown.hiddenMatchIds, m.record.id]),
                          icon: const Icon(Icons.visibility_off_outlined, size: 18),
                          label: const Text("I didn't umpire this"),
                        ),
                      ),
                    const SizedBox(height: 10),
                  ],
                if (canHide && hidden.isNotEmpty)
                  Center(
                    child: TextButton(
                      onPressed: () => _setHidden(context, ref, shown, const []),
                      child: Text(
                        '${hidden.length} hidden ${hidden.length == 1 ? 'match' : 'matches'} · Show them again',
                      ),
                    ),
                  ),
                if (!mine) ...[
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton(
                      onPressed: () => showReportSheet(
                        context,
                        ref,
                        kind: role.person,
                        targetId: shown.uid,
                        reasons: personReportReasons(role),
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
class HeaderTile extends StatelessWidget {
  const HeaderTile({super.key, required this.value, required this.label});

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
