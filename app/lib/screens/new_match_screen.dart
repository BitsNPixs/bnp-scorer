import 'dart:async';
import 'dart:math';

import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/grounds.dart';
import '../data/ids.dart';
import '../data/match_record.dart';
import '../data/scheduled_match.dart';
import '../data/team_repository.dart';
import '../state/providers.dart';
import '../state/team_draft.dart';
import '../state/team_history.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/format.dart';
import '../ui/inputs.dart';
import '../ui/pickers.dart';
import '../widgets/tell_team_sheet.dart';
import '../widgets/avatars.dart';
import '../widgets/ground_suggestions.dart';
import '../widgets/overs_picker.dart';
import '../widgets/surface_panel.dart';
import '../widgets/umpire_field.dart';
import 'pick_team_screen.dart';
import 'scoring_screen.dart';

/// A tournament fixture to start, with the squads to fill in.
class FixtureMatch {
  const FixtureMatch({
    required this.tournament,
    required this.fixture,
    required this.home,
    required this.away,
  });

  final Tournament tournament;
  final Fixture fixture;
  final Team home;
  final Team away;
}

/// A scheduled friendly about to start, with the latest saved squads.
class ScheduledStart {
  const ScheduledStart({required this.schedule, required this.home, required this.away});

  final ScheduledMatch schedule;
  final Team home;
  final Team away;
}

/// Opens New match filled in from a fixture, with the latest saved squads,
/// falling back to the squad the tournament started with if a team has since
/// been deleted.
Future<void> startFixtureMatch(BuildContext context, WidgetRef ref, Tournament tournament, Fixture fixture) async {
  final navigator = Navigator.of(context);
  final saved = await ref.read(teamRepositoryProvider).loadAll();
  Team latest(String id) => saved.where((t) => t.id == id).firstOrNull ?? tournament.teamById(id);
  await navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => NewMatchScreen(
        fixture: FixtureMatch(
          tournament: tournament,
          fixture: fixture,
          home: latest(fixture.teamAId),
          away: latest(fixture.teamBId),
        ),
      ),
    ),
  );
}

/// Opens New match filled in from a scheduled friendly, the same way.
Future<void> startScheduledMatch(BuildContext context, WidgetRef ref, ScheduledMatch schedule) async {
  final navigator = Navigator.of(context);
  final saved = await ref.read(teamRepositoryProvider).loadAll();
  Team latest(Team team) => saved.where((t) => t.id == team.id).firstOrNull ?? team;
  await navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => NewMatchScreen(
        scheduled: ScheduledStart(schedule: schedule, home: latest(schedule.teamA), away: latest(schedule.teamB)),
      ),
    ),
  );
}

class NewMatchScreen extends ConsumerStatefulWidget {
  const NewMatchScreen({super.key, this.fixture, this.scheduled});

  /// When set, the teams, overs and title come from the tournament.
  final FixtureMatch? fixture;

  /// When set, the teams, overs and ground come from a scheduled friendly,
  /// which is removed once its match starts.
  final ScheduledStart? scheduled;

  @override
  ConsumerState<NewMatchScreen> createState() => _NewMatchScreenState();
}

class _NewMatchScreenState extends ConsumerState<NewMatchScreen> {
  final _teamA = TeamDraft();
  final _teamB = TeamDraft();
  final _venue = TextEditingController();

  /// The registered ground picked from the suggestions, while the ground
  /// field still says its name.
  Ground? _ground;

  /// Who umpires, picked from the Pavilion or typed; optional.
  List<Umpire> _umpires = const [];
  int _overs = 10;
  int _tossWinner = 0;
  TossDecision _decision = TossDecision.bat;
  bool _wideCountsRun = true;
  bool _noBallCountsRun = true;
  bool _freeHit = true;
  bool _lastManStands = false;
  bool _limitBowlerOvers = false;
  bool _trackShots = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final fixture = widget.fixture;
    if (fixture != null) {
      _teamA.load(fixture.home);
      _teamB.load(fixture.away);
      _overs = fixture.fixture.isDecider ? 1 : fixture.tournament.oversPerInnings;
      _venue.text = fixture.tournament.titleOf(fixture.fixture);
    }
    final scheduled = widget.scheduled;
    if (scheduled != null) {
      _teamA.load(scheduled.home);
      _teamB.load(scheduled.away);
      _overs = scheduled.schedule.oversPerInnings;
      _venue.text = scheduled.schedule.venue ?? '';
    }
    final preset = fixture == null ? scheduled == null ? null : (scheduled.home, scheduled.away) : (fixture.home, fixture.away);
    if (preset != null) _playLastElevens(preset.$1, preset.$2);
  }

  /// A fixture or scheduled match opens with each team's eleven from its
  /// latest match, once the history has loaded, unless the scorer has
  /// already changed a side.
  Future<void> _playLastElevens(Team home, Team away) async {
    final Map<String, TeamHistory> histories;
    try {
      histories = teamHistories(await ref.read(matchRepositoryProvider).loadAll());
    } on Object catch (e) {
      debugPrint('Loading team history failed: $e');
      return;
    }
    if (!mounted || _sidesChanged) return;
    setState(() {
      _teamA.load(home, lastXi: histories[home.id]?.lastXi ?? const {});
      _teamB.load(away, lastXi: histories[away.id]?.lastXi ?? const {});
    });
  }

  @override
  void dispose() {
    _venue.dispose();
    super.dispose();
  }

  /// Set once the scorer picks a team or edits an eleven.
  bool _sidesChanged = false;

  /// Why the match cannot start yet, or null when it can.
  String? get _blocker {
    final a = _teamA.name.trim();
    final b = _teamB.name.trim();
    if (a.isEmpty || b.isEmpty) return 'Pick both teams';
    if (a.toLowerCase() == b.toLowerCase()) return 'Team names must be different';
    if (_teamA.players.length < 2 || _teamB.players.length < 2) {
      return 'Add at least 2 players per team';
    }
    if (_limitBowlerOvers) {
      final fewest = [_teamA.players.length, _teamB.players.length].reduce(min);
      if (fewest * _maxBowlerOvers < _overs) {
        return 'Too few bowlers for $_maxBowlerOvers overs each: add players or remove the limit';
      }
    }
    return null;
  }

  int get _maxBowlerOvers => (_overs / 5).ceil();

  /// One over, and the fixture already says who bats first.
  bool get _isSuperOver => widget.fixture?.fixture.isDecider ?? false;

  Future<void> _start() async {
    if (_blocker != null || _saving) return;
    setState(() => _saving = true);
    final savedTeams = ref.read(teamRepositoryProvider);
    final tournaments = widget.fixture == null ? null : ref.read(tournamentRepositoryProvider);
    await _linkTypedTeams(savedTeams);
    if (!mounted) return;
    final now = DateTime.now();
    final teamA = _teamA.build();
    final teamB = _teamB.build();
    final venue = _venue.text.trim();
    final setup = MatchSetup(
      id: newId(),
      teamA: teamA,
      teamB: teamB,
      rules: MatchRules(
        oversPerInnings: _overs,
        wideRuns: _wideCountsRun ? 1 : 0,
        noBallRuns: _noBallCountsRun ? 1 : 0,
        freeHitOnNoBall: _freeHit,
        lastManStands: _lastManStands,
        maxOversPerBowler: _limitBowlerOvers ? _maxBowlerOvers : null,
        superOver: _isSuperOver,
        trackShots: _trackShots,
      ),
      tossWinnerId: _tossWinner == 0 ? teamA.id : teamB.id,
      tossDecision: _decision,
      venue: venue.isEmpty ? null : venue,
      groundId: _ground?.name == venue ? _ground?.id : null,
      umpires: _umpires,
    );
    // A signed-in scorer publishes the match for everyone to follow.
    final publishedBy = ref.read(accountsProvider).current?.uid;
    try {
      await ref.read(matchRepositoryProvider).save(
            MatchRecord(setup: setup, events: const [], createdAt: now, updatedAt: now, publishedBy: publishedBy),
          );
    } on Object catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showMessage(context, 'Could not save the match: $e', isError: true);
      }
      return;
    }
    await _rememberTeams(savedTeams, [teamA, teamB]);
    if (widget.scheduled case final scheduled?) {
      try {
        await ref.read(scheduleRepositoryProvider).delete(scheduled.schedule.id);
      } on Object catch (e) {
        // The match has started; a schedule left behind can be cancelled.
        debugPrint('Removing the schedule failed: $e');
      }
      if (mounted) ref.invalidate(schedulesProvider);
    }
    final fixture = widget.fixture;
    String? linkError;
    if (fixture != null && tournaments != null) {
      try {
        await tournaments.save(fixture.tournament.withMatch(fixture.fixture.id, setup.id));
      } on Object catch (e) {
        linkError = 'Match saved, but not added to the tournament: $e';
      }
    }
    if (!mounted) return;
    ref.invalidate(matchListProvider);
    ref.invalidate(savedTeamsProvider);
    if (fixture != null) ref.invalidate(tournamentsProvider);
    if (linkError != null) showMessage(context, linkError, isError: true);
    final navigator = Navigator.of(context);
    unawaited(
      navigator.pushReplacement(MaterialPageRoute<void>(builder: (_) => ScoringScreen(matchId: setup.id))),
    );
    // Over the scoring screen: a published match has a page to send the team to.
    if (publishedBy != null) await showTellTeamSheet(navigator.context, setup);
  }

  /// Saves the teams, overs and ground for later, without a toss.
  Future<void> _scheduleForLater() async {
    if (_blocker != null || _saving) return;
    final startsAt = await pickDateTime(context);
    if (startsAt == null || !mounted) return;
    setState(() => _saving = true);
    final savedTeams = ref.read(teamRepositoryProvider);
    final schedules = ref.read(scheduleRepositoryProvider);
    await _linkTypedTeams(savedTeams);
    final teamA = _teamA.build();
    final teamB = _teamB.build();
    final venue = _venue.text.trim();
    try {
      await schedules.save(ScheduledMatch(
        id: newId(),
        teamA: teamA,
        teamB: teamB,
        oversPerInnings: _overs,
        startsAt: startsAt,
        createdAt: DateTime.now(),
        venue: venue.isEmpty ? null : venue,
        publishedBy: ref.read(accountsProvider).current?.uid,
      ));
    } on Object catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showMessage(context, 'Could not schedule the match: $e', isError: true);
      }
      return;
    }
    await _rememberTeams(savedTeams, [teamA, teamB]);
    if (!mounted) return;
    ref
      ..invalidate(schedulesProvider)
      ..invalidate(savedTeamsProvider);
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(content: Text('Scheduled for ${fixtureDate(startsAt)}')));
  }

  /// Career stats follow ids, so a team typed by hand must share the ids of the
  /// saved team with its name. Without saved teams it is simply a new team.
  Future<void> _linkTypedTeams(TeamRepository repository) async {
    final List<Team> saved;
    try {
      saved = await repository.loadAll();
    } on Object catch (e) {
      debugPrint('Loading saved teams failed: $e');
      return;
    }
    _teamA.linkByName(saved, _teamB.savedTeamId);
    _teamB.linkByName(saved, _teamA.savedTeamId);
  }

  /// The match is already saved, so a failure here must not stop it starting.
  Future<void> _rememberTeams(TeamRepository repository, List<Team> played) async {
    final sameAs = {..._teamA.replacedIds, ..._teamB.replacedIds};
    try {
      final saved = await repository.loadAll();
      for (final team in played) {
        final squad = mergeIntoSquad(saved, team, sameAs: sameAs);
        if (squad != null) await repository.save(squad);
      }
    } on Object catch (e) {
      debugPrint('Saving teams failed: $e');
    }
  }

  /// Picks the team for a side, or with [change] false and a team there,
  /// opens its eleven. A fixture's teams are fixed, so only the eleven opens.
  Future<void> _openSide(TeamDraft draft, TeamDraft other, String side, {bool change = false}) async {
    final bool done;
    if (draft.isPicked && (!change || widget.fixture != null)) {
      done = await editPlayingXi(context, ref, draft);
    } else {
      done = await pickTeam(
        context,
        draft: draft,
        side: side,
        otherTeamId: other.savedTeamId,
        otherName: other.isPicked ? other.name : null,
      );
    }
    if (done && mounted) setState(() => _sidesChanged = true);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final blocker = _blocker;
    final teamNames = [
      _teamA.isPicked ? _teamA.name : 'Home',
      _teamB.isPicked ? _teamB.name : 'Away',
    ];
    final canChange = widget.fixture == null;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: const Text('New match'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          _TeamSlot(
            draft: _teamA,
            side: 'Home',
            onOpen: () => _openSide(_teamA, _teamB, 'Home'),
            onChange: canChange ? () => _openSide(_teamA, _teamB, 'Home', change: true) : null,
          ),
          const _VsMark(),
          _TeamSlot(
            draft: _teamB,
            side: 'Away',
            onOpen: () => _openSide(_teamB, _teamA, 'Away'),
            onChange: canChange ? () => _openSide(_teamB, _teamA, 'Away', change: true) : null,
          ),
          const SizedBox(height: 16),
          if (!_isSuperOver) ...[
          OversPicker(overs: _overs, onChanged: (o) => setState(() => _overs = o)),
          const SizedBox(height: 12),
          SurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionLabel('Toss'),
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (var i = 0; i < 2; i++) ...[
                      if (i == 1) const SizedBox(width: 10),
                      Expanded(
                        child: _TossCard(
                          name: teamNames[i],
                          selected: _tossWinner == i,
                          onTap: () => setState(() => _tossWinner = i),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                Text('${teamNames[_tossWinner]} won the toss and chose to', style: text.bodyMedium),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<TossDecision>(
                    segments: const [
                      ButtonSegment(
                        value: TossDecision.bat,
                        icon: Icon(Icons.sports_cricket_rounded),
                        label: Text('Bat'),
                      ),
                      ButtonSegment(
                        value: TossDecision.bowl,
                        icon: Icon(Icons.sports_baseball_rounded),
                        label: Text('Bowl'),
                      ),
                    ],
                    selected: {_decision},
                    onSelectionChanged: (s) => setState(() => _decision = s.first),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ],
          SurfacePanel(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                leading: const Icon(Icons.tune_rounded),
                title: const Text('House rules'),
                subtitle: Text(_rulesSummary()),
                children: [
                  SwitchListTile(
                    title: const Text('Wide gives 1 run'),
                    value: _wideCountsRun,
                    onChanged: (v) => setState(() => _wideCountsRun = v),
                  ),
                  SwitchListTile(
                    title: const Text('No-ball gives 1 run'),
                    value: _noBallCountsRun,
                    onChanged: (v) => setState(() => _noBallCountsRun = v),
                  ),
                  SwitchListTile(
                    title: const Text('Free hit after a no-ball'),
                    value: _freeHit,
                    onChanged: (v) => setState(() => _freeHit = v),
                  ),
                  SwitchListTile(
                    title: const Text('Last man stands'),
                    subtitle: const Text('The last batter can bat alone'),
                    value: _lastManStands,
                    onChanged: (v) => setState(() => _lastManStands = v),
                  ),
                  SwitchListTile(
                    title: const Text('Limit overs per bowler'),
                    subtitle: Text('Max $_maxBowlerOvers ${_maxBowlerOvers == 1 ? 'over' : 'overs'} each'),
                    value: _limitBowlerOvers,
                    onChanged: (v) => setState(() => _limitBowlerOvers = v),
                  ),
                  SwitchListTile(
                    title: const Text('Record shot direction'),
                    subtitle: const Text('One more tap per scoring shot, for a wagon wheel'),
                    value: _trackShots,
                    onChanged: (v) => setState(() => _trackShots = v),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _venue,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            decoration: fieldDecoration(context, 'Ground / venue (optional)', icon: Icons.place_outlined),
          ),
          if (_ground != null && _ground!.name == _venue.text.trim())
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                '${_ground!.name}, ${_ground!.town}: this match will show on the ground\'s page.',
                style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.primary),
              ),
            )
          else
            GroundSuggestions(
              query: _venue.text,
              onPick: (ground) => setState(() {
                _ground = ground;
                _venue.text = ground.name;
              }),
            ),
          const SizedBox(height: 12),
          UmpireField(umpires: _umpires, onChanged: (umpires) => setState(() => _umpires = umpires)),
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
                    style: text.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              FilledButton.icon(
                onPressed: blocker == null && !_saving ? _start : null,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Start match'),
              ),
              if (widget.fixture == null && widget.scheduled == null)
                TextButton.icon(
                  onPressed: blocker == null && !_saving ? _scheduleForLater : null,
                  icon: const Icon(Icons.event_rounded),
                  label: const Text('Schedule for later'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _rulesSummary() {
    final parts = [
      if (!_wideCountsRun) 'no wide run',
      if (!_noBallCountsRun) 'no no-ball run',
      if (!_freeHit) 'no free hit',
      if (_lastManStands) 'last man stands',
      if (_limitBowlerOvers) 'max $_maxBowlerOvers ov/bowler',
      if (_trackShots) 'shot direction',
    ];
    return parts.isEmpty ? 'Standard rules' : parts.join(' · ');
  }
}

/// One side of the match: a big card with the picked team and its eleven,
/// or an invitation to pick one.
class _TeamSlot extends StatelessWidget {
  const _TeamSlot({required this.draft, required this.side, required this.onOpen, this.onChange});

  final TeamDraft draft;
  final String side;

  /// Picks a team when none is there, or opens the eleven.
  final VoidCallback onOpen;

  /// Picks a different team; null when the team is fixed (a fixture).
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) {
    final picked = draft.isPicked;
    final scheme = Theme.of(context).colorScheme;
    final leaders = [
      if (draft.captain case final c?) 'C $c',
      if (draft.keeper case final k?) 'WK $k',
    ].join(' · ');
    final detailStyle = TextStyle(
      fontSize: 12.5,
      color: picked ? Colors.white.withValues(alpha: 0.78) : scheme.onSurfaceVariant,
    );
    final radius = BorderRadius.circular(20);
    return Container(
      key: ValueKey('slot:$side'),
      decoration: BoxDecoration(
        gradient: picked ? AppColors.heroGradient : null,
        borderRadius: radius,
        border: Border.all(
          color: picked ? AppColors.neon.withValues(alpha: 0.35) : scheme.outline,
          width: picked ? 1 : 1.5,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                if (picked)
                  TeamBadge(name: draft.name, size: 56, logoUrl: draft.logoUrl)
                else
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(color: AppColors.neon, borderRadius: BorderRadius.circular(16)),
                    child: const Icon(Icons.add_rounded, size: 32, color: AppColors.night),
                  ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        picked ? draft.name.toUpperCase() : 'PICK ${side.toUpperCase()} TEAM',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: scoreStyle(24, color: picked ? Colors.white : scheme.onSurface, weight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        picked ? '${draft.players.length} playing' : 'Your teams, past opponents or a new one',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: detailStyle,
                      ),
                      if (picked && leaders.isNotEmpty)
                        Text(leaders, maxLines: 1, overflow: TextOverflow.ellipsis, style: detailStyle),
                    ],
                  ),
                ),
                if (picked && onChange != null)
                  TextButton(
                    onPressed: onChange,
                    style: TextButton.styleFrom(foregroundColor: AppColors.neon),
                    child: const Text('Change'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VsMark extends StatelessWidget {
  const _VsMark();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Center(
          child: Text(
            'VS',
            style: scoreStyle(22, color: Theme.of(context).colorScheme.primary, weight: FontWeight.w800),
          ),
        ),
      );
}

class _TossCard extends StatelessWidget {
  const _TossCard({required this.name, required this.selected, required this.onTap});

  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        gradient: selected ? AppColors.heroGradient : null,
        color: selected ? null : scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: selected ? AppColors.neon.withValues(alpha: 0.6) : Colors.transparent,
          width: 1.5,
        ),
        boxShadow: selected ? AppColors.glow(AppColors.neon, strength: 0.2, blur: 16) : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
            child: Column(
              children: [
                Icon(
                  selected ? Icons.emoji_events_rounded : Icons.circle_outlined,
                  color: selected ? AppColors.neon : scheme.onSurfaceVariant,
                ),
                const SizedBox(height: 8),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
