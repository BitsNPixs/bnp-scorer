import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/grounds.dart';
import '../data/phone_numbers.dart';
import '../data/photo_store.dart';
import '../state/providers.dart';
import '../ui/feedback.dart';
import '../ui/inputs.dart';
import '../widgets/surface_panel.dart';
import 'ground_page_screen.dart';
import 'grounds_screen.dart';

/// Adds a ground to the Pavilion, or lets its owner change it. Only the name
/// and town are needed; they are fixed once the ground is added (or a photo
/// is), since they make its id.
class GroundEditScreen extends ConsumerStatefulWidget {
  const GroundEditScreen({super.key, this.ground});

  /// Null to add a new ground.
  final Ground? ground;

  @override
  ConsumerState<GroundEditScreen> createState() => _GroundEditScreenState();
}

class _GroundEditScreenState extends ConsumerState<GroundEditScreen> {
  late final _name = TextEditingController(text: widget.ground?.name);
  late final _town = TextEditingController(text: widget.ground?.town);
  late final _address = TextEditingController(text: widget.ground?.address);
  late final _fee = TextEditingController(text: widget.ground?.fee?.toString());
  late final _whatsApp = TextEditingController(text: widget.ground?.whatsApp);
  late final Set<Pitch> _pitches = {...?widget.ground?.pitches};
  late final Set<Facility> _facilities = {...?widget.ground?.facilities};
  late final List<String> _photos = [...?widget.ground?.photoUrls];
  late bool _showWhatsApp = widget.ground?.whatsApp != null;
  bool _busy = false;

  bool get _adding => widget.ground == null;

  /// Name and town make the id, so they stay put once a photo hangs on it.
  bool get _nameFixed => !_adding || _photos.isNotEmpty;

  String get _id => widget.ground?.id ?? groundIdOf(_name.text, _town.text);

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
    for (final c in [_name, _town, _address, _fee, _whatsApp]) {
      c.dispose();
    }
    super.dispose();
  }

  String? get _blocker {
    if (_name.text.trim().isEmpty) return 'Give the ground a name';
    if (_town.text.trim().isEmpty) return 'Say which town or city it is in';
    if (_showWhatsApp && normalizePhone(_whatsApp.text) == null) return 'Type a WhatsApp number, or untick it';
    return null;
  }

  /// Tells the player the ground is already there, and opens it.
  Future<void> _alreadyThere(Ground existing) async {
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
      MaterialPageRoute<void>(builder: (_) => GroundPageScreen(ground: existing)),
    );
  }

  Future<void> _addPhoto() async {
    if (_name.text.trim().isEmpty || _town.text.trim().isEmpty) {
      showMessage(context, 'Type the name and town first.');
      return;
    }
    final store = ref.read(photoStoreProvider);
    final cloud = ref.read(cloudGroundsProvider);
    if (store == null || cloud == null) return;
    if (_adding && _photos.isEmpty) {
      // Before the first photo fixes the name: is the ground already there?
      final Ground? existing;
      try {
        existing = await cloud.byId(_id);
      } on Object catch (e) {
        if (mounted) showMessage(context, 'Could not check the ground: $e', isError: true);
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
    final cloud = ref.read(cloudGroundsProvider);
    if (_blocker != null || scorer == null || cloud == null) return;
    final address = _address.text.trim();
    final ground = Ground(
      id: _id,
      name: widget.ground?.name ?? _name.text.trim(),
      town: widget.ground?.town ?? _town.text.trim(),
      ownerUid: widget.ground?.ownerUid ?? scorer.uid,
      ownerName: widget.ground?.ownerName ?? scorer.name,
      address: address.isEmpty ? null : address,
      pitches: _pitches,
      facilities: _facilities,
      fee: int.tryParse(_fee.text.trim()),
      photoUrls: _photos,
      whatsApp: _showWhatsApp ? normalizePhone(_whatsApp.text) : null,
    );
    setState(() => _busy = true);
    try {
      if (_adding) {
        await cloud.add(ground);
      } else {
        await cloud.update(ground);
      }
    } on DuplicateGround catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      await _alreadyThere(e.existing);
      return;
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, 'Could not save the ground: $e', isError: true);
      return;
    }
    if (!mounted) return;
    ref
      ..invalidate(groundSearchProvider)
      ..invalidate(groundProvider(ground.id));
    showMessage(context, _adding ? 'Added ${ground.name}. Teams can find it now.' : 'Saved.');
    Navigator.of(context).pop();
  }

  Widget _choices<T>(String title, List<T> all, Set<T> chosen, String Function(T) label) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 14),
          Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final v in all)
                FilterChip(
                  label: Text(label(v)),
                  selected: chosen.contains(v),
                  onSelected: (on) => setState(() => on ? chosen.add(v) : chosen.remove(v)),
                ),
            ],
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final blocker = _blocker;
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant);
    final canPhoto = ref.watch(photoStoreProvider) != null;
    return Scaffold(
      appBar: AppBar(title: Text(_adding ? 'Add a ground' : 'Change ground')),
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
                            GroundPhoto(url: url, height: 90),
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
                  if (_photos.length < maxGroundPhotos) ...[
                    if (_photos.isNotEmpty) const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(90),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _busy ? null : _addPhoto,
                        icon: const Icon(Icons.add_a_photo_rounded),
                        label: Text(_photos.isEmpty ? 'Add photos (up to $maxGroundPhotos)' : 'Add',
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
            controller: _name,
            readOnly: _nameFixed,
            textCapitalization: TextCapitalization.words,
            inputFormatters: [LengthLimitingTextInputFormatter(maxGroundText)],
            decoration: fieldDecoration(context, 'Ground name', icon: Icons.stadium_rounded),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _town,
            readOnly: _nameFixed,
            textCapitalization: TextCapitalization.words,
            inputFormatters: [LengthLimitingTextInputFormatter(maxGroundText)],
            decoration: fieldDecoration(context, 'Town or city', icon: Icons.location_city_rounded),
          ),
          if (_nameFixed) ...[
            const SizedBox(height: 4),
            Text('The name and town stay as they are. To change them, remove the ground and add it again.',
                style: muted.copyWith(fontSize: 12)),
          ],
          const SizedBox(height: 8),
          TextField(
            controller: _address,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [LengthLimitingTextInputFormatter(maxGroundAddress)],
            decoration: fieldDecoration(context, 'Address or landmark (optional)', icon: Icons.place_outlined),
          ),
          _choices('Pitch', Pitch.values, _pitches, (p) => p.label),
          _choices("What's there?", Facility.values, _facilities, (f) => f.label),
          const SizedBox(height: 14),
          TextField(
            controller: _fee,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(7)],
            decoration: fieldDecoration(context, 'Fee per match, ₹ (optional)', icon: Icons.currency_rupee_rounded),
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
                  title: const Text('Show a WhatsApp button for bookings'),
                  subtitle: const Text('Anyone who taps it will see this number.'),
                ),
                if (_showWhatsApp)
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: TextField(
                      key: const ValueKey('ground-whatsapp'),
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
                child: Text(_adding ? 'Add ground' : 'Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
