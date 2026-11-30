import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/providers.dart';
import '../state/team_draft.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/inputs.dart';
import '../widgets/add_by_number_sheet.dart';
import '../widgets/avatars.dart';
import '../widgets/paste_players_sheet.dart';

/// Opens the playing eleven for [draft], changed in place. Returns true when
/// the scorer taps Done. [lastXi] holds the names who played the team's
/// latest match, or is null when it has none on this phone.
Future<bool> showPlayingXi(BuildContext context, TeamDraft draft, {Set<String>? lastXi}) async {
  final done = await Navigator.of(context).push<bool>(
    MaterialPageRoute(builder: (_) => PlayingXiScreen(draft: draft, lastXi: lastXi)),
  );
  return done ?? false;
}

/// Who plays for one side: the squad as a checklist, captain and keeper
/// marked on the same rows, and ways to add players.
class PlayingXiScreen extends ConsumerStatefulWidget {
  const PlayingXiScreen({super.key, required this.draft, this.lastXi});

  final TeamDraft draft;
  final Set<String>? lastXi;

  @override
  ConsumerState<PlayingXiScreen> createState() => _PlayingXiScreenState();
}

class _PlayingXiScreenState extends ConsumerState<PlayingXiScreen> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode();

  /// The rows' order, fixed while the screen is open so ticks never move them.
  late final List<String> _order = widget.draft.squad;

  TeamDraft get _draft => widget.draft;

  @override
  void dispose() {
    _input.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  void _addToOrder(String player) {
    if (!_order.contains(player)) _order.add(player);
  }

  void _toggle(String player, bool playing) =>
      setState(() => _draft.setPlaying(player, playing, _order));

  void _toggleCaptain(String player) => setState(() {
        if (_draft.captain == player) {
          _draft.captain = null;
        } else {
          _draft.setPlaying(player, true, _order);
          _draft.captain = player;
        }
      });

  void _toggleKeeper(String player) => setState(() {
        if (_draft.keeper == player) {
          _draft.keeper = null;
        } else {
          _draft.setPlaying(player, true, _order);
          _draft.keeper = player;
        }
      });

  Set<String>? get _lastXiHere {
    final last = widget.lastXi;
    if (last == null) return null;
    final here = last.where(_order.contains).toSet();
    return here.length >= 2 ? here : null;
  }

  void _addTyped() {
    final name = _input.text.trim();
    if (name.isEmpty) return;
    setState(() {
      _addToOrder(name);
      _draft.addPlayer(name);
    });
    _input.clear();
    _inputFocus.requestFocus(); // keep typing the next name
  }

  /// Adds a list pasted from WhatsApp. A player sitting out comes back in.
  Future<void> _pasteList() async {
    final incoming = await showPastePlayersSheet(context, existing: _draft.players, showMarks: false);
    if (incoming == null || !mounted) return;
    setState(() {
      for (final p in incoming) {
        final benched = _draft.sittingOut.where((s) => s.toLowerCase() == p.name.toLowerCase()).firstOrNull;
        final name = benched ?? p.name;
        _addToOrder(name);
        _draft.setPlaying(name, true, _order);
      }
    });
  }

  /// Finds a player by number. One whose name is already in the squad may be
  /// the same person, and then takes that place.
  Future<void> _addByNumber() async {
    if (ref.read(accountsProvider).current == null) {
      showMessage(context, signInToAddByNumber);
      return;
    }
    final player = await showAddByNumberSheet(context, inTeam: _draft.pickedIds);
    if (player == null || !mounted) return;
    var name = player.name;
    final lower = name.toLowerCase();
    final clash = _draft.squad.where((n) => n.toLowerCase() == lower).firstOrNull;
    if (clash != null) {
      final same = await confirmSamePlayer(context, clash);
      if (same == null || !mounted) return;
      if (!same) {
        showMessage(context, 'There is already a $clash in the team. Rename one of them first.');
        return;
      }
      name = clash;
    }
    setState(() {
      _addToOrder(name);
      _draft.addByNumber(name, player.id);
      _draft.setPlaying(name, true, _order);
    });
  }

  void _fill() => setState(() {
        _draft.fillTo(playingSize);
        _draft.players.forEach(_addToOrder);
      });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final last = _lastXiHere;
    final playing = _draft.players.toSet();
    final sameAsLast = last != null && playing.length == last.length && playing.containsAll(last);
    final allIn = _draft.sittingOut.isEmpty && playing.isNotEmpty;
    final count = playing.length;
    final ready = count >= 2;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: Text(_draft.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('$count', style: scoreStyle(30, color: scheme.primary)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _order.length == count ? 'playing' : 'of ${_order.length}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleSmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
          if (_order.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (last != null)
                  ChoiceChip(
                    label: const Text('Same as last match'),
                    selected: sameAsLast,
                    onSelected: (_) => setState(() => _draft.playOnly(last, _order)),
                  ),
                ChoiceChip(
                  label: const Text('All'),
                  selected: allIn,
                  onSelected: (_) => setState(() => _draft.playOnly(_order.toSet(), _order)),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          if (_order.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'No players yet. Type their names below, paste a list, or fill with stand-ins.',
                style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          for (final player in _order)
            _PlayerRow(
              name: player,
              playing: playing.contains(player),
              note: last == null ? null : (last.contains(player) ? 'Played last match' : 'Sat out last match'),
              captain: _draft.captain == player,
              keeper: _draft.keeper == player,
              onToggle: (v) => _toggle(player, v),
              onCaptain: () => _toggleCaptain(player),
              onKeeper: () => _toggleKeeper(player),
            ),
          const SizedBox(height: 10),
          TextField(
            controller: _input,
            focusNode: _inputFocus,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _addTyped(),
            decoration: fieldDecoration(
              context,
              'Add player name',
              icon: Icons.person_add_alt_1_rounded,
              suffix: IconButton(
                tooltip: 'Add player',
                onPressed: _addTyped,
                icon: const Icon(Icons.add_circle_rounded),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: _pasteList,
                icon: const Icon(Icons.content_paste_rounded, size: 18),
                label: const Text('Paste a list'),
              ),
              if (ref.watch(playerDirectoryProvider) != null)
                TextButton.icon(
                  onPressed: _addByNumber,
                  icon: const Icon(Icons.phone_rounded, size: 18),
                  label: const Text('Add by number'),
                ),
              if (count < playingSize)
                TextButton.icon(
                  onPressed: _fill,
                  icon: const Icon(Icons.bolt_rounded, size: 18),
                  label: const Text('Fill to $playingSize'),
                ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: ready ? () => Navigator.of(context).pop(true) : null,
            child: Text(ready ? 'Done · $count players' : 'Pick at least 2 players'),
          ),
        ),
      ),
    );
  }
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow({
    required this.name,
    required this.playing,
    required this.note,
    required this.captain,
    required this.keeper,
    required this.onToggle,
    required this.onCaptain,
    required this.onKeeper,
  });

  final String name;
  final bool playing;
  final String? note;
  final bool captain;
  final bool keeper;
  final ValueChanged<bool> onToggle;
  final VoidCallback onCaptain;
  final VoidCallback onKeeper;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final note = this.note;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: playing ? scheme.primaryContainer.withValues(alpha: 0.45) : scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: playing ? scheme.primary.withValues(alpha: 0.35) : Colors.transparent),
        ),
        child: InkWell(
          key: ValueKey('playing:$name'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => onToggle(!playing),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
            child: Row(
              children: [
                Checkbox(value: playing, onChanged: (v) => onToggle(v ?? false)),
                Opacity(opacity: playing ? 1 : 0.55, child: PlayerAvatar(name: name, radius: 16)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: playing ? scheme.onSurface : scheme.onSurfaceVariant,
                        ),
                      ),
                      if (note != null)
                        Text(
                          note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                _RoleToggle(
                  key: ValueKey('captain:$name'),
                  label: 'C',
                  tooltip: 'Captain',
                  on: captain,
                  color: AppColors.neon,
                  onTap: onCaptain,
                ),
                const SizedBox(width: 6),
                _RoleToggle(
                  key: ValueKey('keeper:$name'),
                  label: 'WK',
                  tooltip: 'Wicket keeper',
                  on: keeper,
                  color: AppColors.four,
                  onTap: onKeeper,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A small C or WK box on a player's row.
class _RoleToggle extends StatelessWidget {
  const _RoleToggle({
    super.key,
    required this.label,
    required this.tooltip,
    required this.on,
    required this.color,
    required this.onTap,
  });

  final String label;
  final String tooltip;
  final bool on;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: on ? color : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: on ? color : scheme.outline),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 32,
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                  color: on ? AppColors.night : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
