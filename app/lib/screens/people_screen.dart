import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/pavilion_people.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/format.dart';
import '../ui/inputs.dart';
import '../widgets/avatars.dart';
import '../widgets/scoring_sheets.dart';
import '../widgets/stat_widgets.dart';
import 'person_edit_screen.dart';
import 'person_page_screen.dart';

/// How long typing must pause before the search asks the cloud.
const _pause = Duration(milliseconds: 400);

/// Which people the list shows, by what they charge.
enum ChargeFilter {
  all('All'),
  free('Free'),
  paid('Paid');

  const ChargeFilter(this.label);

  final String label;

  bool shows(PersonListing listing) => switch (this) {
        all => true,
        free => listing.free,
        paid => !listing.free,
      };
}

/// Opens the form to list yourself as [role] (or change your listing).
/// Signed out, it asks to sign in first.
Future<void> openPersonForm(BuildContext context, WidgetRef ref, PavilionRole role, {PersonListing? listing}) async {
  if (ref.read(accountsProvider).current == null) {
    showMessage(context, 'Sign in from Settings to list yourself.');
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => PersonEditScreen(role: role, listing: listing)),
  );
}

/// How many matches a listing shows: those counted, less any they hid.
int? shownCount(int? counted, PersonListing listing) =>
    counted == null ? null : (counted - listing.hiddenMatchIds.length).clamp(0, counted);

/// The Pavilion's scorers or umpires: search by name or town, free or paid,
/// open one, or list yourself.
class PeopleScreen extends ConsumerStatefulWidget {
  const PeopleScreen({super.key, required this.role});

  final PavilionRole role;

  @override
  ConsumerState<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends ConsumerState<PeopleScreen> {
  final _search = TextEditingController();
  Timer? _timer;
  String _asked = '';
  ChargeFilter _filter = ChargeFilter.all;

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
    final role = widget.role;
    final results = ref.watch(peopleSearchProvider((role, _asked)));
    final me = ref.watch(accountsProvider).current;
    final mine = me == null ? null : ref.watch(personListingProvider((role, me.uid)));
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: Text(role.title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: fieldDecoration(context, 'Search by name or town', icon: Icons.search_rounded),
          ),
          const SizedBox(height: 10),
          OptionChips<ChargeFilter>(
            options: ChargeFilter.values,
            labelOf: (f) => f.label,
            selected: _filter,
            color: Theme.of(context).colorScheme.primary,
            onSelected: (f) => setState(() => _filter = f),
          ),
          const SizedBox(height: 12),
          // Waits for the own listing to load, so the offer does not flash.
          if (mine == null || mine is AsyncData<PersonListing?>) _Offer(role: role, listing: mine?.value),
          ...switch (results) {
            AsyncData(:final value) => () {
                final shown = [for (final p in value) if (_filter.shows(p)) p];
                if (shown.isEmpty) {
                  return [
                    StatsEmpty(
                      message: _asked.isEmpty && _filter == ChargeFilter.all
                          ? 'No ${role.person}s listed yet. Do you ${role.doWord} matches? Be the first.'
                          : 'No ${role.person} matches. Try another name or town.',
                    ),
                  ];
                }
                return [for (final p in shown) PersonCard(listing: p)];
              }(),
            AsyncError() => [
                Text('Could not load ${role.person}s. Check your connection and try again.',
                    style: TextStyle(color: muted)),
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
  const _Offer({required this.role, required this.listing});

  final PavilionRole role;

  /// The signed-in person's own listing, if they have one.
  final PersonListing? listing;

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
                    listed == null ? 'Do you ${role.doWord} matches?' : "You're listed",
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
              key: const ValueKey('person-offer'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.neon,
                foregroundColor: AppColors.night,
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: () async {
                if (listed != null) {
                  await openPerson(context, listed);
                } else {
                  await openPersonForm(context, ref, role);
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

/// One person in the list: photo, name, where, what they charge, and the
/// matches they really scored or umpired.
class PersonCard extends ConsumerWidget {
  const PersonCard({super.key, required this.listing});

  final PersonListing listing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final done = shownCount(ref.watch(matchesDoneProvider((listing.role, listing.uid))).value, listing);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: InkWell(
          key: ValueKey('${listing.role.person}:${listing.uid}'),
          borderRadius: BorderRadius.circular(18),
          onTap: () => openPerson(context, listing),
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
                        personPlaces(listing),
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
                          personCharge(listing),
                          style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w700, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
                if (done != null) ...[
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('$done', style: scoreStyle(26, color: scheme.primary, weight: FontWeight.w800)),
                      Text(done == 1 ? 'match' : 'matches', style: text.bodySmall),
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

/// Where someone is and goes: "Kochi · Aluva, Kakkanad".
String personPlaces(PersonListing listing) => [listing.town, ?listing.places].join(' · ');

/// What someone charges, in a player's words.
String personCharge(PersonListing listing) => switch (listing.fee) {
      null => 'Free',
      final fee => '${rupees(fee)} a match',
    };
