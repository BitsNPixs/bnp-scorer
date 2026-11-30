import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/cloud_teams.dart';
import '../data/ids.dart';
import '../data/photo_store.dart';
import '../data/squad_import.dart';
import '../state/providers.dart';
import 'player_profile_screen.dart';
import 'team_page_screen.dart';
import '../ui/feedback.dart';
import '../ui/format.dart';
import '../ui/inputs.dart';
import '../widgets/add_by_number_sheet.dart';
import '../widgets/avatars.dart';
import '../widgets/paste_players_sheet.dart';
import '../widgets/scoring_sheets.dart';
import '../widgets/team_invite_sheet.dart';
import '../widgets/surface_panel.dart';

/// Creates a team, or edits a saved squad. Past matches keep their own copy of
/// the team, so nothing here changes an old scorecard.
class TeamEditScreen extends ConsumerStatefulWidget {
  const TeamEditScreen({super.key, this.team});

  /// Null for a new team.
  final Team? team;

  @override
  ConsumerState<TeamEditScreen> createState() => _TeamEditScreenState();
}

class _TeamEditScreenState extends ConsumerState<TeamEditScreen> {
  final _name = TextEditingController();
  final _city = TextEditingController();
  final _playerInput = TextEditingController();
  final _players = <Player>[];
  String? _captainId;
  String? _viceCaptainId;
  String? _keeperId;
  bool _saving = false;

  /// Fixed from the start, so a new team can have its logo before it is saved.
  late final String _teamId = widget.team?.id ?? newId();
  late String? _logoUrl = widget.team?.logoUrl;
  bool _logoBusy = false;

  /// Uploads or removes the logo at once; the team keeps it on Save.
  Future<void> _setLogo({required bool remove}) async {
    final store = ref.read(photoStoreProvider)!;
    final bytes = remove ? null : await ref.read(devicePhotosProvider).pickPhoto();
    if ((!remove && bytes == null) || !mounted) return;
    setState(() => _logoBusy = true);
    try {
      final url = remove ? null : await store.uploadTeamLogo(_teamId, bytes!);
      if (remove) await store.removeTeamLogo(_teamId);
      if (mounted) {
        setState(() {
          _logoUrl = url;
          _logoBusy = false;
        });
      }
    } on PhotoException catch (e) {
      if (!mounted) return;
      setState(() => _logoBusy = false);
      showMessage(context, e.message, isError: true);
    }
  }

  @override
  void initState() {
    super.initState();
    final team = widget.team;
    if (team != null) {
      _name.text = team.name;
      _city.text = team.city ?? '';
      _players.addAll(team.players);
      _captainId = team.captainId;
      _viceCaptainId = team.viceCaptainId;
      _keeperId = team.keeperId;
    }
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _city.dispose();
    _playerInput.dispose();
    super.dispose();
  }

  String? _blocker(List<Team> saved) {
    final name = _name.text.trim();
    if (name.isEmpty) return 'Give the team a name';
    if (saved.any((t) => t.id != widget.team?.id && t.name.toLowerCase() == name.toLowerCase())) {
      return 'There is already a team called $name';
    }
    if (_players.length < 2) return 'Add at least 2 players';
    return null;
  }

  void _addPlayer() {
    final name = _playerInput.text.trim();
    if (name.isEmpty) return;
    setState(() => _players.add(Player(id: newId(), name: name)));
    _playerInput.clear();
  }

  /// Adds a list pasted from WhatsApp; its (c), (vc) and (wk) marks apply.
  Future<void> _pasteList() async {
    final incoming = await showPastePlayersSheet(context, existing: _players.map((p) => p.name));
    if (incoming == null || !mounted) return;
    final update = addToSquad(
      players: _players,
      captainId: _captainId,
      viceCaptainId: _viceCaptainId,
      keeperId: _keeperId,
      incoming: incoming,
      newId: newId,
    );
    setState(() {
      _players
        ..clear()
        ..addAll(update.players);
      _captainId = update.captainId;
      _viceCaptainId = update.viceCaptainId;
      _keeperId = update.keeperId;
    });
    showMessage(context, 'Added ${plural(update.added, 'player')}.');
  }

  /// Finds a player by number. One with the name of a squad member may be
  /// that member, who then takes the shared id and keeps their jobs.
  Future<void> _addByNumber() async {
    if (ref.read(accountsProvider).current == null) {
      showMessage(context, signInToAddByNumber);
      return;
    }
    final found = await showAddByNumberSheet(context, inTeam: {for (final p in _players) p.id});
    if (found == null || !mounted) return;
    final lower = found.name.toLowerCase();
    final clash = _players.where((p) => p.name.toLowerCase() == lower).firstOrNull;
    if (clash != null) {
      final same = await confirmSamePlayer(context, clash.name);
      if (same == null || !mounted) return;
      if (same) {
        String? linked(String? id) => id == clash.id ? found.id : id;
        setState(() {
          _players[_players.indexOf(clash)] = Player(id: found.id, name: clash.name, role: clash.role);
          _captainId = linked(_captainId);
          _viceCaptainId = linked(_viceCaptainId);
          _keeperId = linked(_keeperId);
        });
        showMessage(context, '${clash.name} is linked to their number.');
        return;
      }
    }
    setState(() => _players.add(found.player));
    showMessage(context, 'Added ${found.name}.');
  }

  /// Shares the saved team so players can ask to join it, then shows its
  /// code and QR with a button to send the invite (WhatsApp, usually).
  Future<void> _invite(Team team) async {
    final sharing = ref.read(teamSharingProvider)!;
    if (ref.read(accountsProvider).current == null) {
      showMessage(context, 'Sign in from Settings to invite players.');
      return;
    }
    try {
      await sharing.share(team);
    } on Object catch (e) {
      if (mounted) showMessage(context, 'Could not share the team. Check your connection and try again.', isError: true);
      debugPrint('Sharing team ${team.id} failed: $e');
      return;
    }
    if (!mounted) return;
    setState(() {}); // the code and join requests now show
    await showTeamInviteSheet(context, teamId: team.id, teamName: team.name);
  }

  /// A player who asked to join comes into the squad under their profile id.
  Future<void> _acceptJoin(Team team, JoinRequest request) async {
    final cloud = ref.read(cloudTeamsProvider)!;
    if (!_players.any((p) => p.id == request.playerId)) {
      setState(() => _players.add(Player(id: request.playerId, name: request.name)));
    }
    showMessage(context, 'Added ${request.name}. Save to keep them.');
    try {
      await cloud.dismissJoin(team.id, request.playerId);
    } on Object catch (e) {
      debugPrint('Clearing a join request failed: $e');
    }
  }

  Future<void> _ignoreJoin(Team team, JoinRequest request) async {
    try {
      await ref.read(cloudTeamsProvider)!.dismissJoin(team.id, request.playerId);
    } on Object catch (e) {
      if (mounted) showMessage(context, 'Could not remove the request: $e', isError: true);
    }
  }

  void _replace(Player player, {String? name, PlayerRole? role}) {
    final i = _players.indexWhere((p) => p.id == player.id);
    setState(() {
      _players[i] = Player(id: player.id, name: name ?? player.name, role: role ?? player.role);
    });
  }

  void _remove(Player player) => setState(() {
        _players.removeWhere((p) => p.id == player.id);
        if (_captainId == player.id) _captainId = null;
        if (_viceCaptainId == player.id) _viceCaptainId = null;
        if (_keeperId == player.id) _keeperId = null;
      });

  /// Captain and vice-captain are different people.
  void _makeCaptain(Player player) => setState(() {
        _captainId = player.id;
        if (_viceCaptainId == player.id) _viceCaptainId = null;
      });

  void _makeViceCaptain(Player player) => setState(() {
        _viceCaptainId = player.id;
        if (_captainId == player.id) _captainId = null;
      });

  void _makeKeeper(Player player) => setState(() => _keeperId = player.id);

  Future<void> _rename(Player player) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(name: player.name),
    );
    if (name != null && name.isNotEmpty) _replace(player, name: name);
  }

  Future<void> _showPlayerActions(Player player) async {
    final action = await showModalBottomSheet<VoidCallback>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        void choose(VoidCallback action) => Navigator.of(sheetContext).pop(action);
        Widget tile(IconData icon, String label, VoidCallback action) => ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(icon),
              title: Text(label),
              onTap: () => choose(action),
            );
        return SheetBody(
          title: player.name,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('Role'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final role in PlayerRole.values)
                    ChoiceChip(
                      label: Text(role.label),
                      selected: player.role == role,
                      onSelected: (_) => choose(() => _replace(player, role: role)),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              tile(Icons.star_rounded, 'Make captain', () => _makeCaptain(player)),
              tile(Icons.star_half_rounded, 'Make vice-captain', () => _makeViceCaptain(player)),
              tile(Icons.sports_handball_rounded, 'Make wicket-keeper', () => _makeKeeper(player)),
              tile(Icons.edit_rounded, 'Rename', () => _rename(player)),
              tile(Icons.person_search_rounded, 'View profile', () => openPlayer(context, player.id)),
              tile(Icons.person_remove_rounded, 'Remove from squad', () => _remove(player)),
            ],
          ),
        );
      },
    );
    action?.call();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final team = Team(
      id: _teamId,
      name: _name.text.trim(),
      players: _players,
      captainId: _captainId,
      viceCaptainId: _viceCaptainId,
      keeperId: _keeperId,
      logoUrl: _logoUrl,
      city: _city.text.trim().isEmpty ? null : _city.text.trim(),
    );
    try {
      await ref.read(teamRepositoryProvider).save(team);
    } on Object catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showMessage(context, 'Could not save the team: $e', isError: true);
      }
      return;
    }
    if (!mounted) return;
    ref.invalidate(savedTeamsProvider);
    Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final team = widget.team;
    if (team == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete ${team.name}?'),
        content: const Text('Past matches keep their scorecards.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final repository = ref.read(teamRepositoryProvider);
    try {
      await repository.delete(team.id);
    } on Object catch (e) {
      if (mounted) showMessage(context, 'Could not delete the team: $e', isError: true);
      return;
    }
    if (!mounted) return;
    ref.invalidate(savedTeamsProvider);
    Navigator.of(context).pop();
  }

  bool _refreshing = false;

  /// Brings a linked copy up to date with its owner's team, keeping the
  /// players added here.
  Future<void> _refresh(Team team) async {
    setState(() => _refreshing = true);
    Team? fresh;
    try {
      fresh = await ref.read(teamSharingProvider)!.refreshLinked(team.id);
    } on Object catch (e) {
      if (mounted) {
        setState(() => _refreshing = false);
        showMessage(context, 'Could not refresh: $e', isError: true);
      }
      return;
    }
    if (!mounted) return;
    ref.invalidate(savedTeamsProvider);
    if (fresh == null) {
      setState(() => _refreshing = false);
      showMessage(context, 'The original team is no longer shared. This copy stays as it is.');
      return;
    }
    // Open the refreshed copy in place of this one.
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => TeamEditScreen(team: fresh)),
    );
  }

  Future<void> _setHidden(Team team, bool hidden) async {
    await ref.read(teamSharingProvider)!.setHidden(team, hidden);
    if (mounted) setState(() {});
  }

  /// [joined] is true for a verified player, false for one invited by number,
  /// and null for a name only on this phone.
  String _subtitle(Player player, bool? joined) => [
        if (joined == true) 'Verified',
        if (joined == false) 'Invited',
        if (player.id == _captainId) 'Captain',
        if (player.id == _viceCaptainId) 'Vice-captain',
        if (player.id == _keeperId) 'Wicket-keeper',
        ?player.role?.label,
      ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(savedTeamsProvider).value ?? const <Team>[];
    final blocker = _blocker(saved);
    final text = Theme.of(context).textTheme;
    final cloud = ref.watch(playerDirectoryProvider) != null;
    final sharing = ref.watch(teamSharingProvider);
    final savedTeam = widget.team;
    final shared = sharing != null && savedTeam != null && sharing.isShared(savedTeam.id);
    final copyOf = savedTeam == null ? null : sharing?.linkedOwnerOf(savedTeam.id);
    final signedIn = ref.watch(accountsProvider).current != null;
    final requests = shared ? ref.watch(teamJoinsProvider(savedTeam.id)).value ?? const <JoinRequest>[] : const <JoinRequest>[];
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.team == null ? 'New team' : 'Edit team'),
        actions: [
          if (savedTeam != null)
            IconButton(
              tooltip: 'Team page',
              onPressed: () => openTeamPage(context, savedTeam),
              icon: const Icon(Icons.insights_rounded),
            ),
          if (sharing != null && savedTeam != null && copyOf == null)
            IconButton(
              tooltip: 'Invite players',
              onPressed: () => _invite(savedTeam),
              icon: const Icon(Icons.share_rounded),
            ),
          if (widget.team != null)
            IconButton(
              tooltip: 'Delete team',
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: fieldDecoration(context, 'Team name', icon: Icons.groups_rounded),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _city,
            textCapitalization: TextCapitalization.words,
            inputFormatters: [LengthLimitingTextInputFormatter(maxCityLength)],
            decoration: fieldDecoration(context, 'Town or city (optional)', icon: Icons.location_city_rounded),
          ),
          if (copyOf != null) ...[
            const SizedBox(height: 12),
            SurfacePanel(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      "A copy of $copyOf's team. Refresh to bring in their changes; players you added stay.",
                      style: text.bodySmall,
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _refreshing ? null : () => _refresh(savedTeam!),
                    child: const Text('Refresh'),
                  ),
                ],
              ),
            ),
          ] else if (sharing != null && savedTeam != null && signedIn)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show in search'),
              subtitle: const Text('Anyone can find this team, see its squad and stats, and play it'),
              value: !sharing.isHidden(savedTeam.id),
              onChanged: (show) => _setHidden(savedTeam, !show),
            ),
          if (ref.watch(photoStoreProvider) != null && ref.watch(accountsProvider).current != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                TeamBadge(name: _name.text.isEmpty ? 'Team' : _name.text, size: 48, logoUrl: _logoUrl),
                const SizedBox(width: 8),
                Expanded(
                  child: Wrap(
                    spacing: 4,
                    children: [
                      TextButton.icon(
                        onPressed: _logoBusy ? null : () => _setLogo(remove: false),
                        icon: const Icon(Icons.image_rounded, size: 18),
                        label: Text(_logoUrl == null ? 'Add logo' : 'Change logo'),
                      ),
                      if (_logoUrl != null)
                        TextButton(
                          onPressed: _logoBusy ? null : () => _setLogo(remove: true),
                          child: const Text('Remove logo'),
                        ),
                    ],
                  ),
                ),
                if (_logoBusy) const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
              ],
            ),
          ],
          if (shared) ...[
            const SizedBox(height: 12),
            SurfacePanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionLabel('Join code · ${joinCodeOf(savedTeam.id)}'),
                  const SizedBox(height: 4),
                  Text(
                    requests.isEmpty
                        ? 'Nobody has asked to join yet. Players type this code under Teams, Join a team.'
                        : 'Asked to join',
                    style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                  for (final request in requests)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: PlayerAvatar(name: request.name),
                      title: Text(request.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(onPressed: () => _ignoreJoin(savedTeam, request), child: const Text('Ignore')),
                          TextButton(onPressed: () => _acceptJoin(savedTeam, request), child: const Text('Add')),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          SurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionLabel('Squad · ${_players.length}'),
                const SizedBox(height: 4),
                for (final player in _players)
                  Consumer(
                    builder: (context, ref, _) {
                      final profile = cloud ? ref.watch(playerProfileProvider(player.id)).value : null;
                      final subtitle = _subtitle(player, profile?.claimed);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: PlayerAvatar(name: player.name, photoUrl: profile?.photoUrl),
                        title: Text(player.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: subtitle.isEmpty
                            ? null
                            : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                        trailing: const Icon(Icons.more_horiz_rounded),
                        onTap: () => _showPlayerActions(player),
                      );
                    },
                  ),
                const SizedBox(height: 10),
                TextField(
                  controller: _playerInput,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addPlayer(),
                  decoration: fieldDecoration(
                    context,
                    'Add player name',
                    icon: Icons.person_add_alt_1_rounded,
                    suffix: IconButton(
                      tooltip: 'Add player',
                      onPressed: _addPlayer,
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
                    if (cloud)
                      TextButton.icon(
                        onPressed: _addByNumber,
                        icon: const Icon(Icons.phone_rounded, size: 18),
                        label: const Text('Add by number'),
                      ),
                  ],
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
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    blocker,
                    style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              FilledButton.icon(
                onPressed: blocker == null && !_saving ? _save : null,
                icon: const Icon(Icons.check_rounded),
                label: const Text('Save team'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.name});

  final String name;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _controller = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Rename player'),
        content: TextField(
          controller: _controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: fieldDecoration(context, 'Player name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      );
}
