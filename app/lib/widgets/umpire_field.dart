import 'dart:async';

import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/pavilion_people.dart';
import '../state/providers.dart';
import '../ui/inputs.dart';
import 'avatars.dart';

/// How long typing must pause before asking the cloud.
const _pause = Duration(milliseconds: 400);

/// The longest umpire name a match keeps.
const maxUmpireName = 60;

/// New match's optional Umpires: up to [maxUmpires], each picked from the
/// umpires listed in the Pavilion (so the match counts on their page) or
/// typed as a name.
class UmpireField extends ConsumerStatefulWidget {
  const UmpireField({super.key, required this.umpires, required this.onChanged});

  final List<Umpire> umpires;
  final ValueChanged<List<Umpire>> onChanged;

  @override
  ConsumerState<UmpireField> createState() => _UmpireFieldState();
}

class _UmpireFieldState extends ConsumerState<UmpireField> {
  final _typed = TextEditingController();
  final _suggestionsKey = GlobalKey();
  Timer? _timer;
  Timer? _reveal;
  String _asked = '';

  /// How many listed umpires were last suggested; when it changes the list
  /// grows, so it is scrolled into view again.
  int _suggested = 0;

  @override
  void initState() {
    super.initState();
    _typed.addListener(() {
      setState(() {});
      _timer?.cancel();
      _timer = Timer(_pause, () {
        if (mounted) setState(() => _asked = _typed.text.trim());
        _showSuggestions();
      });
      _showSuggestions();
    });
  }

  /// Scrolls the suggestions up into view, so the keyboard does not hide
  /// them. Waits a moment: on each key the field first scrolls its own
  /// cursor into view, which would stop this scroll.
  void _showSuggestions() {
    _reveal?.cancel();
    _reveal = Timer(const Duration(milliseconds: 150), () {
      final target = _suggestionsKey.currentContext;
      if (!mounted || target == null || Scrollable.maybeOf(target) == null) return;
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 200),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _reveal?.cancel();
    _typed.dispose();
    super.dispose();
  }

  void _add(Umpire umpire) {
    _typed.clear();
    _asked = '';
    widget.onChanged([...widget.umpires, umpire]);
  }

  void _addTyped() {
    final name = _typed.text.trim();
    if (name.isEmpty || widget.umpires.length >= maxUmpires) return;
    _add(Umpire(name: name));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final chosen = widget.umpires;
    final typed = _typed.text.trim();
    final listedIds = {for (final u in chosen) ?u.uid};
    final canSearch = ref.watch(cloudPeopleProvider) != null && _asked.length >= 2;
    final found = canSearch
        ? [
            for (final p in ref.watch(peopleSearchProvider((PavilionRole.umpire, _asked))).value ?? const <PersonListing>[])
              if (!listedIds.contains(p.uid)) p,
          ].take(3).toList()
        : const <PersonListing>[];
    if (found.length != _suggested) {
      _suggested = found.length;
      WidgetsBinding.instance.addPostFrameCallback((_) => _showSuggestions());
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (chosen.isNotEmpty) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (i, u) in chosen.indexed)
                InputChip(
                  key: ValueKey('umpire:$i'),
                  avatar: PlayerAvatar(name: u.name, radius: 12),
                  label: Text(u.uid == null ? u.name : '${u.name} ✓', maxLines: 1, overflow: TextOverflow.ellipsis),
                  onDeleted: () => widget.onChanged([...chosen]..removeAt(i)),
                  deleteButtonTooltipMessage: 'Remove ${u.name}',
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (chosen.length < maxUmpires)
          TextField(
            key: const ValueKey('umpire-name'),
            controller: _typed,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            inputFormatters: [LengthLimitingTextInputFormatter(maxUmpireName)],
            onSubmitted: (_) => _addTyped(),
            decoration: fieldDecoration(
              context,
              chosen.isEmpty ? 'Umpires (optional)' : 'Second umpire (optional)',
              icon: Icons.sports_rounded,
            ),
          ),
        if (typed.isNotEmpty && chosen.length < maxUmpires) ...[
          const SizedBox(height: 6),
          Material(
            key: _suggestionsKey,
            color: scheme.surfaceContainerLow,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: scheme.outlineVariant),
            ),
            child: Column(
              children: [
                for (final p in found)
                  ListTile(
                    key: ValueKey('umpire-pick:${p.uid}'),
                    leading: PlayerAvatar(name: p.name, photoUrl: p.photoUrl),
                    title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('Listed umpire · ${p.town}', maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: Text('Add', style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w700)),
                    onTap: () => _add(Umpire(name: p.name, uid: p.uid)),
                  ),
                ListTile(
                  key: const ValueKey('umpire-typed'),
                  leading: const CircleAvatar(radius: 18, child: Icon(Icons.add_rounded)),
                  title: Text('Add "$typed" as a name', maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: _addTyped,
                ),
              ],
            ),
          ),
        ],
        if (listedIds.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text(
              'A listed umpire (✓) gets this match on their page once it is published.',
              style: text.bodySmall?.copyWith(color: scheme.primary),
            ),
          ),
      ],
    );
  }
}

