import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'team_page_screen.dart';
import '../data/cloud_teams.dart';
import '../data/photo_store.dart';
import '../data/player_directory.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/format.dart';
import '../widgets/playing_now.dart';
import '../widgets/avatars.dart';
import '../widgets/edit_profile_sheet.dart';
import '../widgets/gift_claim_sheet.dart';
import '../widgets/match_card.dart';
import '../widgets/scoring_sheets.dart';
import '../widgets/stat_widgets.dart';
import '../widgets/surface_panel.dart';
import 'scoring_screen.dart';
import 'watch_match_screen.dart';

/// The span a career table covers.
enum CareerPeriod {
  career('Career'),
  thisYear('This year'),
  lastTen('Last 10');

  const CareerPeriod(this.label);

  final String label;
}

/// The matches of [played] (oldest first) that [period] covers.
List<CareerLine> matchesIn(List<CareerLine> played, CareerPeriod period, DateTime now) => switch (period) {
  CareerPeriod.career => played,
  CareerPeriod.thisYear => [
    for (final m in played)
      if (m.createdAt.toLocal().year == now.year) m,
  ],
  CareerPeriod.lastTen => played.length <= 10 ? played : played.sublist(played.length - 10),
};

/// The columns of a career table: every match, then one column per format,
/// but only when the player has played more than one format (otherwise the
/// format column would repeat the first).
List<(String label, List<CareerLine> matches)> careerColumns(List<CareerLine> played, List<CareerLine> inPeriod) {
  final formats = {for (final m in played) m.lines.format};
  return [
    ('All', inPeriod),
    if (formats.length > 1)
      for (final format in MatchFormat.values)
        if (formats.contains(format))
          (
            format.label,
            [
              for (final m in inPeriod)
                if (m.lines.format == format) m,
            ],
          ),
  ];
}

/// Opens a player's profile: their career from every match on this phone and,
/// in cloud builds, everyone's published matches they were picked in (the
/// latest first; older ones are brought when asked for).
void openPlayer(BuildContext context, String playerId) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PlayerProfileScreen(playerId: playerId)));

class PlayerProfileScreen extends ConsumerStatefulWidget {
  const PlayerProfileScreen({super.key, required this.playerId});

  final String playerId;

  @override
  ConsumerState<PlayerProfileScreen> createState() => _PlayerProfileScreenState();
}

class _PlayerProfileScreenState extends ConsumerState<PlayerProfileScreen> {
  CareerPeriod _period = CareerPeriod.career;

  Future<void> _share(String name, PlayerStats? stats) async {
    try {
      await ref.read(deviceFilesProvider).shareText(profileShareText(name, stats), subject: name);
    } on Object catch (e) {
      if (mounted) showMessage(context, 'Could not open sharing: $e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final career = ref.watch(playerCareerProvider(widget.playerId));
    final profile = ref.watch(playerProfileProvider(widget.playerId)).value;
    return career.when(
      loading: () => Scaffold(
        appBar: AppBar(title: Text(profile?.name ?? 'Player')),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(title: Text(profile?.name ?? 'Player')),
        body: Center(child: Text('Could not load this player.\n$error', textAlign: TextAlign.center)),
      ),
      data: (career) {
        final view = _CareerView(widget.playerId, career.matches);
        final name = profile?.name ?? view.stats?.name ?? 'Player';
        final me = ref.watch(scorerProvider).value ?? ref.watch(accountsProvider).current;
        final mine = profile != null && me != null && profile.ownerUid == me.uid;
        return DefaultTabController(
          length: 4,
          child: Scaffold(
            body: NestedScrollView(
              headerSliverBuilder: (context, scrolled) => [
                SliverOverlapAbsorber(
                  handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
                  sliver: SliverAppBar(
                    pinned: true,
                    // Tall with a photo, like a player card; shorter with initials.
                    expandedHeight: trustedPhoto(profile?.photoUrl) != null ? 440 : 290,
                    backgroundColor: AppColors.night,
                    foregroundColor: Colors.white,
                    systemOverlayStyle: SystemUiOverlayStyle.light,
                    leading: Navigator.of(context).canPop()
                        ? _RoundButton(
                            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                            icon: Icons.arrow_back_rounded,
                            onPressed: () => Navigator.of(context).maybePop(),
                          )
                        : null,
                    // The name joins the bar once the photo has scrolled away.
                    title: AnimatedOpacity(
                      opacity: scrolled ? 1 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      // White on the night bar in both themes.
                      style: AppFonts.display(
                        const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white),
                      ),
                    ),
                    ),
                    actions: [
                      _RoundButton(
                        tooltip: 'Share profile',
                        icon: Icons.share_rounded,
                        onPressed: () => _share(name, view.stats),
                      ),
                      if (mine)
                        _RoundButton(
                          tooltip: 'Edit profile',
                          icon: Icons.edit_rounded,
                          onPressed: () => showEditProfileSheet(context, profile),
                        ),
                      const SizedBox(width: 8),
                    ],
                    flexibleSpace: FlexibleSpaceBar(
                      collapseMode: CollapseMode.parallax,
                      background: _Hero(name: name, view: view, profile: profile),
                    ),
                    bottom: PreferredSize(
                      preferredSize: const Size.fromHeight(_tabsHeight),
                      child: Material(
                        color: Theme.of(context).colorScheme.surface,
                        child: const TabBar(
                          isScrollable: true,
                          tabAlignment: TabAlignment.start,
                          tabs: [
                            Tab(text: 'Info'),
                            Tab(text: 'Batting'),
                            Tab(text: 'Bowling'),
                            Tab(text: 'Career'),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              body: TabBarView(
                children: [
                  _InfoTab(
                    view: view,
                    name: name,
                    profile: profile,
                    cloudMissed: career.cloudMissed,
                    hasOlder: career.hasOlder,
                    mine: mine,
                  ),
                  _TableTab(
                    view: view,
                    period: _period,
                    onPeriod: (p) => setState(() => _period = p),
                    spec: _battingSpec,
                  ),
                  _TableTab(
                    view: view,
                    period: _period,
                    onPeriod: (p) => setState(() => _period = p),
                    spec: _bowlingSpec,
                  ),
                  _CareerTab(view: view),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A player's finished matches worked out once for every tab.
class _CareerView {
  _CareerView(this.playerId, List<CareerLine> matches) {
    played = [
      for (final m in matches)
        if (m.lines.lineOf(playerId) != null) m,
    ];
    lines = playerLinesIn(playerId, played.map((m) => m.lines));
    stats = statsOf(played);
  }

  final String playerId;

  /// The finished matches the player was picked in, oldest first.
  late final List<CareerLine> played;

  /// One line per match of [played], in the same order.
  late final List<PlayerMatchLine> lines;
  late final PlayerStats? stats;

  bool get isEmpty => played.isEmpty;

  PlayerStats? statsOf(Iterable<CareerLine> some) => careerOf(playerId, some.map((m) => m.lines));

  CareerLine matchOf(PlayerMatchLine line) => played[lines.indexOf(line)];

  /// The player's hat-tricks in finished matches, newest first, each with
  /// its match line. The same matches as [stats] counts.
  late final List<(PlayerMatchLine, HatTrickLine)> hatTricks = [
    for (final line in lines.reversed)
      for (final h in line.line.hatTricks.reversed) (line, h),
  ];

  /// The role set in the player's latest match.
  PlayerRole? get role => lines.lastOrNull?.line.role;
}

Future<void> _openMatch(BuildContext context, WidgetRef ref, {required String id, required bool onPhone}) async {
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => onPhone ? ScoringScreen(matchId: id) : WatchMatchScreen(matchId: id),
    ),
  );
  if (context.mounted && onPhone) ref.invalidate(matchListProvider);
}

Future<void> _openLine(BuildContext context, WidgetRef ref, CareerLine match) =>
    _openMatch(context, ref, id: match.lines.matchId, onPhone: match.onPhone);

const _tabsHeight = 46.0;

/// A tab's content under the collapsing header: it starts below the pinned
/// bar and never scrolls underneath it.
class _TabScroll extends StatelessWidget {
  const _TabScroll({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    slivers: [
      SliverOverlapInjector(handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context)),
      SliverPadding(
        padding: const EdgeInsets.all(16),
        sliver: SliverList(delegate: SliverChildListDelegate(children)),
      ),
    ],
  );
}

/// A round, see-through button over the photo, like the back button.
class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.tooltip, required this.icon, required this.onPressed});

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(6),
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      style: IconButton.styleFrom(backgroundColor: Colors.black38, foregroundColor: Colors.white),
    ),
  );
}

/// The top of the profile: the player's photo large (or their initials on
/// the night pitch), fading into their name and details.
class _Hero extends StatelessWidget {
  const _Hero({required this.name, required this.view, required this.profile});

  final String name;
  final _CareerView view;
  final PlayerProfile? profile;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final team = view.lines.lastOrNull?.teamName;
    final profile = this.profile;
    final photo = trustedPhoto(profile?.photoUrl);
    final initialsBackdrop = DecoratedBox(
      decoration: const BoxDecoration(gradient: AppColors.heroGradient),
      child: Align(
        alignment: const Alignment(0.75, -0.35),
        child: Text(
          initials(name),
          style: scoreStyle(150, color: Colors.white.withValues(alpha: 0.08), weight: FontWeight.w800),
        ),
      ),
    );
    final details = [
      [?profile?.homeTown, plural(view.played.length, 'match')].join(' | '),
      [?(profile?.role ?? view.role)?.label, ?profile?.battingStyle?.label].join(' | '),
      ?profile?.bowlingStyle,
    ].where((line) => line.isNotEmpty);
    final soft = text.bodyMedium?.copyWith(color: Colors.white70);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (photo == null)
          initialsBackdrop
        else
          Image.network(
            photo,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            frameBuilder: (_, child, frame, _) => frame == null ? initialsBackdrop : child,
            errorBuilder: (_, _, _) => initialsBackdrop,
          ),
        // Dark at the top for the buttons, clear in the middle, night at the
        // bottom so the name reads on any photo.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0, 0.22, 0.5, 0.85],
              colors: [Color(0x66000000), Color(0x00000000), Color(0x33081008), AppColors.night],
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: _tabsHeight + 14,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.display(
                  const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: Colors.white, height: 1.05),
                ),
              ),
              const SizedBox(height: 6),
              for (final line in details) Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: soft),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (team != null)
                    _HeroChip(
                      icon: TeamBadge(name: team, size: 18),
                      label: team,
                    ),
                  if ((view.stats?.hatTrickSixes ?? 0) > 0)
                    _HeroChip(
                      icon: const Icon(Icons.sports_cricket_rounded, size: 18, color: AppColors.gold),
                      label: '6-6-6 × ${view.stats!.hatTrickSixes}',
                      gold: true,
                    ),
                  if ((view.stats?.hatTrickWickets ?? 0) > 0)
                    _HeroChip(
                      icon: const Icon(Icons.gps_fixed_rounded, size: 18, color: AppColors.gold),
                      label: 'Hat-trick × ${view.stats!.hatTrickWickets}',
                      gold: true,
                    ),
                  if (profile != null && profile.claimed)
                    const _HeroChip(
                      icon: Icon(Icons.verified_rounded, size: 18, color: AppColors.neon),
                      label: 'Verified',
                    )
                  else if (profile != null)
                    const _HeroChip(
                      icon: Icon(Icons.mark_email_unread_outlined, size: 18, color: Colors.white70),
                      label: 'Invited, not claimed yet',
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HeroChip extends StatelessWidget {
  const _HeroChip({required this.icon, required this.label, this.gold = false});

  final Widget icon;
  final String label;

  /// Edged in gold, for a hat-trick.
  final bool gold;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: Colors.white12,
      borderRadius: BorderRadius.circular(999),
      border: gold ? Border.all(color: AppColors.gold, width: 1.5) : null,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        icon,
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Colors.white),
          ),
        ),
      ],
    ),
  );
}

const _noMatches = StatsEmpty(message: 'No finished matches yet.');

/// Each hat-trick: what kind, against whom, in which over; a tap opens the
/// match.
class _HatTrickList extends ConsumerWidget {
  const _HatTrickList({required this.view});

  final _CareerView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return SurfacePanel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 4), child: SectionLabel('Hat-tricks')),
          for (final (line, h) in view.hatTricks)
            InkWell(
              key: ValueKey('hat-trick:${line.matchId}:${h.inningsNumber}:${h.overNumber}:${h.kind.name}'),
              onTap: () => _openLine(context, ref, view.matchOf(line)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: h.kind == HatTrickKind.sixes ? AppColors.six : AppColors.wicket,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(h.kind == HatTrickKind.sixes ? '6' : 'W', style: scoreStyle(18, color: Colors.white)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            h.kind == HatTrickKind.sixes ? 'Hat-trick of sixes' : 'Hat-trick of wickets',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            'v ${line.opponentName}, over ${h.overNumber}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      shortDate(view.matchOf(line).createdAt.toLocal()),
                      style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}

class _InfoTab extends ConsumerWidget {
  const _InfoTab({
    required this.view,
    required this.name,
    required this.profile,
    required this.cloudMissed,
    this.hasOlder = false,
    this.mine = false,
  });

  /// The cloud holds earlier matches not brought yet.
  final bool hasOlder;

  /// The signed-in player owns this profile: their wins to claim show.
  final bool mine;

  final _CareerView view;
  final String name;
  final PlayerProfile? profile;
  final bool cloudMissed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = view.stats;
    final teams = <String>[];
    for (final line in view.lines.reversed) {
      if (!teams.contains(line.teamName)) teams.add(line.teamName);
    }
    // Shared squads they are in, even before playing for them.
    final left = ref.watch(leftTeamsProvider);
    final squads = {
      for (final t in ref.watch(playerTeamsProvider(view.playerId)).value ?? const <PublishedTeam>[])
        if (!(mine && left.contains(t.team.id))) t.team.name: t,
    };
    for (final name in squads.keys) {
      if (!teams.contains(name)) teams.add(name);
    }
    return _TabScroll(
      children: [
        if (mine) WinsCard(playerId: view.playerId, name: name),
        if (cloudMissed) ...[
          const NoticeBanner(
            icon: Icons.cloud_off_rounded,
            text: 'Could not reach the cloud. Showing matches on this phone only.',
            background: AppColors.four,
            foreground: AppColors.night,
          ),
          const SizedBox(height: 12),
        ],
        if (hasOlder) ...[
          _OlderMatches(playerId: view.playerId, loaded: view.played.length),
          const SizedBox(height: 12),
        ],
        KeyValueTable(
          title: 'Personal information',
          rows: [
            ('Full name', name),
            // The player's own choice wins over the role in their latest match.
            ('Role', (profile?.role ?? view.role)?.label ?? 'Not set'),
            if (profile != null) ...[
              ('Batting', profile!.battingStyle?.label ?? 'Not set'),
              ('Bowling', profile!.bowlingStyle ?? 'Not set'),
              ('Home town', profile!.homeTown ?? 'Not set'),
            ],
          ],
        ),
        const SizedBox(height: 12),
        if (view.isEmpty) _noMatches else _RecentForm(view: view),
        if (teams.isNotEmpty) ...[
          const SizedBox(height: 12),
          SurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionLabel('Teams'),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final team in teams)
                      if (squads[team] case final squad?)
                        // A shared squad they are in opens its page.
                        ActionChip(
                          avatar: TeamBadge(name: team, size: 22, logoUrl: squad.team.logoUrl),
                          label: Text(team),
                          onPressed: () => openTeamPage(context, squad.team, ownerName: squad.ownerName),
                        )
                      else
                        Chip(
                          avatar: TeamBadge(name: team, size: 22),
                          label: Text(team),
                        ),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (stats != null) ...[
          const SizedBox(height: 12),
          StatGrid(
            title: 'Awards',
            stats: [
              ('MVP points', '${stats.mvpPoints}'),
              ('Player of the Match', '${stats.playerOfMatchAwards}'),
              // Only once there is one: no tiles of zeros. Short labels, as
              // on the pills, so they fit a third of a phone.
              if (stats.hatTrickSixes > 0) ('6-6-6', '${stats.hatTrickSixes}'),
              if (stats.hatTrickWickets > 0) ('Hat-tricks', '${stats.hatTrickWickets}'),
            ],
          ),
          if (view.hatTricks.isNotEmpty) ...[
            const SizedBox(height: 12),
            _HatTrickList(view: view),
          ],
          const SizedBox(height: 12),
          StatGrid(
            title: 'Fielding',
            stats: [
              ('Catches', '${stats.fielding.catches}'),
              ('Stumpings', '${stats.fielding.stumpings}'),
              ('Run outs', '${stats.fielding.runOuts}'),
            ],
          ),
        ],
        if (mine && profile != null) HiddenMatches(me: profile!),
      ],
    );
  }
}

/// The last five innings, newest first, each opening its match.
class _RecentForm extends ConsumerWidget {
  const _RecentForm({required this.view});

  final _CareerView view;

  static const _shown = 5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final innings = [
      for (final line in view.lines.reversed)
        if (line.batting != null) line,
    ].take(_shown).toList();
    final header = text.labelSmall?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w700);

    Widget cells(List<String> values, TextStyle? style, {Widget? trailing}) => Row(
      children: [
        for (final (i, flex) in const [3, 4, 3, 3].indexed)
          Expanded(
            flex: flex,
            child: Text(values[i], maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
          ),
        SizedBox(width: 24, child: trailing),
      ],
    );

    return SurfacePanel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 4), child: SectionLabel('Recent form · batting')),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: cells(const ['SCORE', 'OPPN.', 'FORMAT', 'DATE'], header),
          ),
          if (innings.isEmpty)
            const Padding(padding: EdgeInsets.fromLTRB(16, 4, 16, 12), child: Text('Has not batted yet.')),
          for (final line in innings)
            InkWell(
              onTap: () => _openLine(context, ref, view.matchOf(line)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: cells(
                  [
                    '${line.batting!.runs}${line.batting!.isOut ? '' : '*'} (${line.batting!.balls})',
                    line.opponentName,
                    line.format.label,
                    shortDate(view.matchOf(line).createdAt.toLocal()),
                  ],
                  text.bodyMedium,
                  trailing: Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          const Divider(height: 1),
          TextButton(
            onPressed: () =>
                Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => _PlayerMatchesScreen(playerId: view.playerId)),
                ),
            child: const Text('View all matches'),
          ),
        ],
      ),
    );
  }
}

/// Shown while a long career is only partly loaded: says so, and brings
/// the matches before those on a tap.
class _OlderMatches extends ConsumerStatefulWidget {
  const _OlderMatches({required this.playerId, required this.loaded});

  final String playerId;

  /// How many matches the numbers count so far.
  final int loaded;

  @override
  ConsumerState<_OlderMatches> createState() => _OlderMatchesState();
}

class _OlderMatchesState extends ConsumerState<_OlderMatches> {
  bool _busy = false;

  Future<void> _load() async {
    setState(() => _busy = true);
    final error = await ref.read(playerLinesProvider(widget.playerId).notifier).loadOlder();
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) showMessage(context, error, isError: true);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return SurfacePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Showing the latest ${plural(widget.loaded, 'match')}',
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'The numbers on every tab count these. Older matches are not added yet.',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const ValueKey('load-older-matches'),
            onPressed: _busy ? null : _load,
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.history_rounded, size: 20),
            label: Text(_busy ? 'Loading' : 'Load older matches'),
          ),
        ],
      ),
    );
  }
}

typedef _Rows = List<(String label, String Function(PlayerStats stats) value)>;

/// What one of the two number tabs shows: three headline numbers, the full
/// table, and what to say when the player has not done it yet.
class _TableSpec {
  const _TableSpec({required this.headline, required this.rows, required this.did, required this.notYet});

  final _Rows headline;
  final _Rows rows;
  final bool Function(PlayerStats stats) did;
  final String notYet;
}

final _Rows _battingRows = [
  ('Matches', (s) => '${s.matches}'),
  ('Innings', (s) => '${s.batting.innings}'),
  ('Runs', (s) => '${s.batting.runs}'),
  ('Balls', (s) => '${s.batting.balls}'),
  ('Highest', (s) => highScoreText(s.batting.high)),
  ('Average', (s) => decimal(s.batting.average)),
  ('Strike rate', (s) => decimal(s.batting.strikeRate)),
  ('Not out', (s) => '${s.batting.notOuts}'),
  ('Fours', (s) => '${s.batting.fours}'),
  ('Sixes', (s) => '${s.batting.sixes}'),
  ('Fifties', (s) => '${s.batting.fifties}'),
  ('Hundreds', (s) => '${s.batting.hundreds}'),
  ('Ducks', (s) => '${s.batting.ducks}'),
];

final _battingSpec = _TableSpec(
  headline: [
    ('Runs', (s) => '${s.batting.runs}'),
    ('Average', (s) => decimal(s.batting.average)),
    ('Strike rate', (s) => decimal(s.batting.strikeRate, 1)),
  ],
  rows: _battingRows,
  did: (s) => s.batting.innings > 0,
  notYet: 'Has not batted in these matches.',
);

final _bowlingSpec = _TableSpec(
  headline: [
    ('Wickets', (s) => '${s.bowling.wickets}'),
    ('Economy', (s) => decimal(s.bowling.economy)),
    ('Best', (s) => bestBowlingText(s.bowling.best)),
  ],
  rows: _bowlingRows,
  did: (s) => s.bowling.innings > 0,
  notYet: 'Has not bowled in these matches.',
);

final _Rows _bowlingRows = [
  ('Matches', (s) => '${s.matches}'),
  ('Innings', (s) => '${s.bowling.innings}'),
  ('Overs', (s) => s.bowling.oversText),
  ('Runs', (s) => '${s.bowling.runs}'),
  ('Wickets', (s) => '${s.bowling.wickets}'),
  ('Best', (s) => bestBowlingText(s.bowling.best)),
  ('Average', (s) => decimal(s.bowling.average)),
  ('Economy', (s) => decimal(s.bowling.economy)),
  ('Strike rate', (s) => decimal(s.bowling.strikeRate)),
  ('Maidens', (s) => '${s.bowling.maidens}'),
  ('Dot balls', (s) => '${s.bowling.dots}'),
  ('Wides', (s) => '${s.bowling.wides}'),
  ('No-balls', (s) => '${s.bowling.noBalls}'),
];

/// A period choice, three headline numbers, then the full table with one
/// column per format.
class _TableTab extends StatelessWidget {
  const _TableTab({required this.view, required this.period, required this.onPeriod, required this.spec});

  final _CareerView view;
  final CareerPeriod period;
  final ValueChanged<CareerPeriod> onPeriod;
  final _TableSpec spec;

  @override
  Widget build(BuildContext context) {
    if (view.isEmpty) return const _TabScroll(children: [_noMatches]);
    final columns = careerColumns(view.played, matchesIn(view.played, period, DateTime.now()));
    final stats = [for (final (_, matches) in columns) view.statsOf(matches)];
    final all = stats.first;
    return _TabScroll(
      children: [
        OptionChips<CareerPeriod>(
          options: CareerPeriod.values,
          labelOf: (p) => p.label,
          selected: period,
          color: AppColors.neon,
          onSelected: onPeriod,
        ),
        const SizedBox(height: 12),
        if (all == null || !spec.did(all))
          SurfacePanel(child: Text(all == null ? 'No matches in this period.' : spec.notYet))
        else ...[
          _Headline(numbers: [for (final (label, value) in spec.headline) (label, value(all))]),
          const SizedBox(height: 12),
          StatsTable(
            columns: [for (final (label, _) in columns) label],
            rows: [
              for (final (label, value) in spec.rows) (label, [for (final s in stats) s == null ? '—' : value(s)]),
            ],
          ),
        ],
      ],
    );
  }
}

/// Three big numbers side by side, on the dark hero card.
class _Headline extends StatelessWidget {
  const _Headline({required this.numbers});

  final List<(String label, String value)> numbers;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 14),
    decoration: BoxDecoration(
      gradient: AppColors.heroGradient,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppColors.neon.withValues(alpha: 0.35)),
    ),
    child: Row(
      children: [
        for (final (i, (label, value)) in numbers.indexed) ...[
          if (i > 0) Container(width: 1, height: 36, color: Colors.white24),
          Expanded(
            child: Column(
              children: [
                Text(value, maxLines: 1, style: scoreStyle(28, color: AppColors.neon)),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.white70),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

/// Debut and latest match, overall and in each format.
class _CareerTab extends ConsumerWidget {
  const _CareerTab({required this.view});

  final _CareerView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (view.isEmpty) return const _TabScroll(children: [_noMatches]);
    final buckets = [
      ('All matches', view.lines),
      for (final format in MatchFormat.values)
        (
          format.label,
          [
            for (final l in view.lines)
              if (l.format == format) l,
          ],
        ),
    ];
    return _TabScroll(
      children: [
        for (final (title, lines) in buckets) ...[
          SurfacePanel(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionLabel(title),
                const SizedBox(height: 4),
                _CareerRow(label: 'Debut', line: lines.firstOrNull, view: view),
                _CareerRow(label: 'Last played', line: lines.lastOrNull, view: view),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _CareerRow extends ConsumerWidget {
  const _CareerRow({required this.label, required this.line, required this.view});

  final String label;
  final PlayerMatchLine? line;
  final _CareerView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final line = this.line;
    final match = line == null ? null : view.matchOf(line);
    final date = match?.createdAt.toLocal();
    final detail = line == null
        ? 'Not played'
        : ['vs ${line.opponentName}', '${shortDate(date!)} ${date.year}', ?line.venue].join(' · ');
    return InkWell(
      onTap: match == null ? null : () => _openLine(context, ref, match),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 96,
              child: Text(label, style: TextStyle(color: scheme.onSurfaceVariant)),
            ),
            Expanded(
              child: Text(
                detail,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: match == null ? null : scheme.primary, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Every match the player is in, finished or not, newest first.
class _PlayerMatchesScreen extends ConsumerWidget {
  const _PlayerMatchesScreen({required this.playerId});

  final String playerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final found = ref.watch(playerMatchCardsProvider(playerId));
    final matches = found.value?.matches;
    return Scaffold(
      appBar: AppBar(title: Text(matches == null ? 'Matches' : plural(matches.length, 'match'))),
      body: found.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Could not load these matches.\n$error', textAlign: TextAlign.center)),
        data: (found) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (found.cloudMissed) ...[
              const NoticeBanner(
                icon: Icons.cloud_off_rounded,
                text: 'Could not reach the cloud. Showing matches on this phone only.',
                background: AppColors.four,
                foreground: AppColors.night,
              ),
              const SizedBox(height: 12),
            ],
            for (final m in found.matches) ...[
              if (m.summary case final summary?)
                MatchCard(summary: summary)
              else
                MatchCard.published(
                  card: m.card!,
                  onTap: () => _openMatch(context, ref, id: m.id, onPhone: false),
                ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}
