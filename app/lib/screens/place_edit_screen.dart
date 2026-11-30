import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/pavilion_places.dart';
import '../data/phone_numbers.dart';
import '../data/photo_store.dart';
import '../state/providers.dart';
import '../ui/feedback.dart';
import '../ui/inputs.dart';
import '../widgets/surface_panel.dart';
import 'grounds_screen.dart';
import 'place_page_screen.dart';
import 'places_screen.dart';

/// Adds an academy or box cricket place to the Pavilion, or lets its owner
/// change it. Only the name and town are needed; they are fixed once it is
/// added (or a photo is), since they make its id.
class PlaceEditScreen extends ConsumerStatefulWidget {
  const PlaceEditScreen({super.key, required this.kind, this.place});

  final PlaceKind kind;

  /// Null to add a new place.
  final Place? place;

  @override
  ConsumerState<PlaceEditScreen> createState() => _PlaceEditScreenState();
}

class _PlaceEditScreenState extends ConsumerState<PlaceEditScreen> {
  late final _name = TextEditingController(text: widget.place?.name);
  late final _town = TextEditingController(text: widget.place?.town);
  late final _address = TextEditingController(text: widget.place?.address);
  late final _fee = TextEditingController(text: widget.place?.fee?.toString());
  late final _timings = TextEditingController(text: widget.place?.timings);
  late final _note = TextEditingController(text: widget.place?.note);
  late final _whatsApp = TextEditingController(text: widget.place?.whatsApp);
  late final Set<PlaceTag> _tags = {...?widget.place?.tags};
  late final List<String> _photos = [...?widget.place?.photoUrls];
  late bool _showWhatsApp = widget.place?.whatsApp != null;
  bool _busy = false;

  bool get _adding => widget.place == null;

  /// Name and town make the id, so they stay put once a photo hangs on it.
  bool get _nameFixed => !_adding || _photos.isNotEmpty;

  String get _id => widget.place?.id ?? placeIdOf(widget.kind, _name.text, _town.text);

  @override
  void initState() {
    super.initState();
    if (_whatsApp.text.isEmpty) _whatsApp.text = ref.read(accountsProvider).current?.phone ?? '';
    for (final c in [_name, _town, _whatsApp]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _town, _address, _fee, _timings, _note, _whatsApp]) {
      c.dispose();
    }
    super.dispose();
  }

  String? get _blocker {
    if (_name.text.trim().isEmpty) return 'Give it a name';
    if (_town.text.trim().isEmpty) return 'Say which town or city it is in';
    if (_showWhatsApp && normalizePhone(_whatsApp.text) == null) return 'Type a WhatsApp number, or untick it';
    return null;
  }

  static String? _optional(TextEditingController c) {
    final text = c.text.trim();
    return text.isEmpty ? null : text;
  }

  /// Tells the player it is already there, and opens it.
  Future<void> _alreadyThere(Place existing) async {
    final open = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Already added'),
        content: Text('${existing.name} in ${existing.town} is already in the Pavilion, added by ${existing.ownerName}.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Back')),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Open it')),
        ],
      ),
    );
    if (open != true || !mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => PlacePageScreen(place: existing)),
    );
  }

  Future<void> _addPhoto() async {
    if (_name.text.trim().isEmpty || _town.text.trim().isEmpty) {
      showMessage(context, 'Type the name and town first.');
      return;
    }
    final store = ref.read(photoStoreProvider);
    final cloud = ref.read(cloudPlacesProvider);
    if (store == null || cloud == null) return;
    if (_adding && _photos.isEmpty) {
      // Before the first photo fixes the name: is it already there?
      final Place? existing;
      try {
        existing = await cloud.byId(widget.kind, _id);
      } on Object catch (e) {
        if (mounted) showMessage(context, 'Could not check: $e', isError: true);
        return;
      }
      if (existing != null) {
        if (mounted) await _alreadyThere(existing);
        return;
      }
    }
    final bytes = await ref.read(devicePhotosProvider).pickPhoto();
    if (bytes == null || !mounted) return;
    setState(() => _busy = true);
    try {
      // Places keep their photos where grounds do; their ids never clash.
      final url = await store.uploadGroundPhoto(_id, _photos.length, bytes);
      if (mounted) setState(() => _photos.add(url));
    } on PhotoException catch (e) {
      if (mounted) showMessage(context, e.message, isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Removes the last photo, so the photos keep their slots 0, 1, 2.
  Future<void> _removeLastPhoto() async {
    final store = ref.read(photoStoreProvider);
    if (store == null || _photos.isEmpty) return;
    setState(() => _busy = true);
    try {
      await store.removeGroundPhoto(_id, _photos.length - 1);
      if (mounted) setState(() => _photos.removeLast());
    } on PhotoException catch (e) {
      if (mounted) showMessage(context, e.message, isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final scorer = ref.read(accountsProvider).current;
    final cloud = ref.read(cloudPlacesProvider);
    if (_blocker != null || scorer == null || cloud == null) return;
    final place = Place(
      kind: widget.kind,
      id: _id,
      name: widget.place?.name ?? _name.text.trim(),
      town: widget.place?.town ?? _town.text.trim(),
      ownerUid: widget.place?.ownerUid ?? scorer.uid,
      ownerName: widget.place?.ownerName ?? scorer.name,
      address: _optional(_address),
      tags: _tags,
      fee: int.tryParse(_fee.text.trim()),
      timings: _optional(_timings),
      note: _optional(_note),
      photoUrls: _photos,
      whatsApp: _showWhatsApp ? normalizePhone(_whatsApp.text) : null,
    );
    setState(() => _busy = true);
    try {
      if (_adding) {
        await cloud.add(place);
      } else {
        await cloud.update(place);
      }
    } on DuplicatePlace catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      await _alreadyThere(e.existing);
      return;
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, 'Could not save it: $e', isError: true);
      return;
    }
    if (!mounted) return;
    ref
      ..invalidate(placeSearchProvider)
      ..invalidate(placeProvider((place.kind, place.id)));
    showMessage(context, _adding ? 'Added ${place.name}. Players can find it now.' : 'Saved.');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final blocker = _blocker;
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant);
    final canPhoto = ref.watch(photoStoreProvider) != null;
    return Scaffold(
      appBar: AppBar(title: Text(_adding ? kind.add : 'Change details')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (canPhoto) ...[
            SizedBox(
              height: 90,
              child: Row(
                children: [
                  for (final (i, url) in _photos.indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            GroundPhoto(url: url, height: 90, icon: placeIcon(widget.kind)),
                            if (i == _photos.length - 1)
                              Align(
                                alignment: Alignment.topRight,
                                child: IconButton.filledTonal(
                                  tooltip: 'Remove this photo',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _busy ? null : _removeLastPhoto,
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (_photos.length < maxPlacePhotos) ...[
                    if (_photos.isNotEmpty) const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(90),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _busy ? null : _addPhoto,
                        icon: const Icon(Icons.add_a_photo_rounded),
                        label: Text(_photos.isEmpty ? 'Add photos (up to $maxPlacePhotos)' : 'Add',
                            maxLines: 2, textAlign: TextAlign.center),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            key: const ValueKey('place-name'),
            controller: _name,
            readOnly: _nameFixed,
            textCapitalization: TextCapitalization.words,
            inputFormatters: [LengthLimitingTextInputFormatter(maxPlaceText)],
            decoration: fieldDecoration(context, 'Name', icon: placeIcon(kind)),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('place-town'),
            controller: _town,
            readOnly: _nameFixed,
            textCapitalization: TextCapitalization.words,
            inputFormatters: [LengthLimitingTextInputFormatter(maxPlaceText)],
            decoration: fieldDecoration(context, 'Town or city', icon: Icons.location_city_rounded),
          ),
          if (_nameFixed) ...[
            const SizedBox(height: 4),
            Text('The name and town stay as they are. To change them, remove it and add it again.',
                style: muted.copyWith(fontSize: 12)),
          ],
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('place-address'),
            controller: _address,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [LengthLimitingTextInputFormatter(maxPlaceAddress)],
            decoration: fieldDecoration(context, 'Address or landmark (optional)', icon: Icons.place_outlined),
          ),
          const SizedBox(height: 14),
          Text(kind == PlaceKind.academy ? 'Who you coach, and what is there' : "What's there?",
              style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final t in kind.tags)
                FilterChip(
                  label: Text(t.label),
                  selected: _tags.contains(t),
                  onSelected: (on) => setState(() => on ? _tags.add(t) : _tags.remove(t)),
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('place-fee'),
            controller: _fee,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(7)],
            decoration: fieldDecoration(context, 'Fee, ₹ ${kind.feeUnit} (optional)', icon: Icons.currency_rupee_rounded),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('place-timings'),
            controller: _timings,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [LengthLimitingTextInputFormatter(maxPlaceText)],
            decoration: fieldDecoration(context, kind.timingsHint, icon: Icons.schedule_rounded),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('place-note'),
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [LengthLimitingTextInputFormatter(maxPlaceAddress)],
            decoration: fieldDecoration(context, 'A note for players (optional)', icon: Icons.notes_rounded),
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
                  title: Text(kind.whatsAppLabel),
                  subtitle: const Text('Anyone who taps it will see this number.'),
                ),
                if (_showWhatsApp)
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: TextField(
                      key: const ValueKey('place-whatsapp'),
                      controller: _whatsApp,
                      keyboardType: TextInputType.phone,
                      decoration: fieldDecoration(context, 'WhatsApp number', icon: Icons.chat_rounded),
                    ),
                  ),
              ],
            ),
          ),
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
                    : Text(_adding ? 'Add' : 'Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
