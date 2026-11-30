import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/phone_numbers.dart';
import '../data/pavilion_people.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/inputs.dart';
import '../widgets/surface_panel.dart';

/// Lists the signed-in person in the Pavilion as a scorer or umpire, or
/// changes or takes down their listing. Their name and photo come from their
/// account; only the town is needed.
class PersonEditScreen extends ConsumerStatefulWidget {
  const PersonEditScreen({super.key, required this.role, this.listing});

  final PavilionRole role;

  /// Null to list yourself for the first time.
  final PersonListing? listing;

  @override
  ConsumerState<PersonEditScreen> createState() => _PersonEditScreenState();
}

class _PersonEditScreenState extends ConsumerState<PersonEditScreen> {
  late final _town = TextEditingController(text: widget.listing?.town);
  late final _places = TextEditingController(text: widget.listing?.places);
  late final _fee = TextEditingController(text: widget.listing?.fee?.toString());
  late final _note = TextEditingController(text: widget.listing?.note);
  late final _whatsApp = TextEditingController(text: widget.listing?.whatsApp);
  late bool _showWhatsApp = widget.listing?.whatsApp != null;
  bool _busy = false;

  bool get _adding => widget.listing == null;

  @override
  void initState() {
    super.initState();
    if (_whatsApp.text.isEmpty) _whatsApp.text = ref.read(accountsProvider).current?.phone ?? '';
    for (final c in [_town, _whatsApp]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_town, _places, _fee, _note, _whatsApp]) {
      c.dispose();
    }
    super.dispose();
  }

  String? get _blocker {
    if (_town.text.trim().isEmpty) return 'Say which town or city you are in';
    if (_showWhatsApp && normalizePhone(_whatsApp.text) == null) return 'Type a WhatsApp number, or untick it';
    return null;
  }

  static String? _optional(TextEditingController c) {
    final text = c.text.trim();
    return text.isEmpty ? null : text;
  }

  Future<void> _save() async {
    final scorer = ref.read(accountsProvider).current;
    final cloud = ref.read(cloudPeopleProvider);
    if (_blocker != null || scorer == null || cloud == null) return;
    final listing = PersonListing(
      role: widget.role,
      uid: scorer.uid,
      name: scorer.name,
      town: _town.text.trim(),
      places: _optional(_places),
      fee: int.tryParse(_fee.text.trim()),
      note: _optional(_note),
      whatsApp: _showWhatsApp ? normalizePhone(_whatsApp.text) : null,
      photoUrl: ref.read(myProfileProvider).value?.photoUrl,
      hiddenMatchIds: widget.listing?.hiddenMatchIds ?? const [],
    );
    setState(() => _busy = true);
    try {
      await cloud.save(listing);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, 'Could not save your listing: $e', isError: true);
      return;
    }
    if (!mounted) return;
    ref
      ..invalidate(peopleSearchProvider)
      ..invalidate(personListingProvider((listing.role, listing.uid)));
    showMessage(context, _adding ? 'You are listed. Teams can find you now.' : 'Saved.');
    Navigator.of(context).pop();
  }

  Future<void> _takeDown() async {
    final listing = widget.listing;
    final cloud = ref.read(cloudPeopleProvider);
    if (listing == null || cloud == null) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Take your listing down?'),
        content: Text(
          'Teams will no longer find you under ${widget.role.title}. The matches you ${widget.role.did} stay as they are.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.wicket, minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Take it down'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await cloud.delete(listing.role, listing.uid);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, 'Could not take it down: $e', isError: true);
      return;
    }
    if (!mounted) return;
    ref
      ..invalidate(peopleSearchProvider)
      ..invalidate(personListingProvider((listing.role, listing.uid)));
    showMessage(context, 'Your listing is down.');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final blocker = _blocker;
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant);
    final me = ref.watch(accountsProvider).current;
    final role = widget.role;
    final counted = me == null ? null : ref.watch(matchesDoneProvider((role, me.uid))).value;
    final listing = widget.listing;
    final done = counted == null || listing == null ? counted : (counted - listing.hiddenMatchIds.length).clamp(0, counted);
    final counts = switch (role) {
      PavilionRole.scorer => 'the matches you score while signed in. Scoring more raises the number.',
      PavilionRole.umpire => 'published matches where the scorer picked you as umpire on New match.',
    };
    return Scaffold(
      appBar: AppBar(title: Text(_adding ? 'List me as ${role.aPerson}' : 'My ${role.person} listing')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          TextField(
            key: const ValueKey('person-town'),
            controller: _town,
            textCapitalization: TextCapitalization.words,
            inputFormatters: [LengthLimitingTextInputFormatter(maxPersonText)],
            decoration: fieldDecoration(context, 'Town or city', icon: Icons.location_city_rounded),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('person-places'),
            controller: _places,
            textCapitalization: TextCapitalization.words,
            inputFormatters: [LengthLimitingTextInputFormatter(maxPersonText)],
            decoration: fieldDecoration(context, 'Other places you go (optional)', icon: Icons.near_me_outlined),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('person-fee'),
            controller: _fee,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
            decoration: fieldDecoration(context, 'Charge a match, ₹ (optional)', icon: Icons.currency_rupee_rounded),
          ),
          const SizedBox(height: 4),
          Text('Leave it empty if you ${widget.role.doWord} for free.', style: muted.copyWith(fontSize: 12)),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('person-note'),
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [LengthLimitingTextInputFormatter(maxPersonNote)],
            decoration: fieldDecoration(context, 'A note for teams (optional)', icon: Icons.notes_rounded),
          ),
          const SizedBox(height: 12),
          SurfacePanel(
            padding: const EdgeInsets.fromLTRB(4, 4, 12, 12),
            child: Column(
              children: [
                CheckboxListTile(
                  value: _showWhatsApp,
                  onChanged: (v) => setState(() => _showWhatsApp = v ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Teams can WhatsApp me'),
                  subtitle: const Text('Anyone who taps it will see this number.'),
                ),
                if (_showWhatsApp)
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: TextField(
                      key: const ValueKey('person-whatsapp'),
                      controller: _whatsApp,
                      keyboardType: TextInputType.phone,
                      decoration: fieldDecoration(context, 'WhatsApp number', icon: Icons.chat_rounded),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            done == null
                ? 'Your matches ${role.did} are counted from $counts'
                : done == 1
                    ? 'Your 1 match ${role.did} is counted from $counts'
                    : 'Your $done matches ${role.did} are counted from $counts',
            style: muted.copyWith(fontSize: 12.5),
          ),
          if (!_adding) ...[
            const SizedBox(height: 16),
            Center(
              child: TextButton(
                onPressed: _busy ? null : _takeDown,
                style: TextButton.styleFrom(foregroundColor: AppColors.wicket),
                child: const Text('Take my listing down'),
              ),
            ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (blocker != null)
                Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(blocker, style: muted)),
              FilledButton(
                onPressed: blocker == null && !_busy ? _save : null,
                child: _busy
                    ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : Text(_adding ? 'Save and show me' : 'Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
