import 'dart:convert';

import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:match_view/match_view.dart' show MatchNow, matchNow;

import '../data/account_deletion.dart';
import '../data/accounts.dart';
import '../data/app_links.dart';
import '../data/app_settings.dart';
import '../data/cloud_cups.dart';
import '../data/pavilion_organisers.dart';
import '../data/cloud_matches.dart';
import '../data/cloud_teams.dart';
import '../data/device_contacts.dart';
import '../data/device_notifications.dart';
import '../data/device_files.dart';
import '../data/error_log.dart';
import '../data/external_links.dart';
import '../data/gift_claims.dart';
import '../data/grounds.dart';
import '../data/hall_of_fame.dart';
import '../data/pavilion_people.dart';
import '../data/pavilion_places.dart';
import '../data/match_handover.dart';
import '../data/match_record.dart';
import '../data/match_repository.dart';
import '../data/photo_store.dart';
import '../data/push_messages.dart';
import '../data/push_registration.dart';
import '../data/player_directory.dart';
import '../data/scheduled_match.dart';
import '../data/syncing_teams.dart';
import '../data/team_repository.dart';
import '../data/tournament_repository.dart';
import 'reminders.dart';
import 'team_history.dart';
import 'upcoming.dart';

/// Overridden in `main()` with the real implementation.
final matchRepositoryProvider = Provider<MatchRepository>(
  (ref) => throw UnimplementedError('matchRepositoryProvider must be overridden'),
);

/// Overridden in `main()` with the real implementation.
final appSettingsProvider = Provider<AppSettings>(
  (ref) => throw UnimplementedError('appSettingsProvider must be overridden'),
);

/// System, light or dark, as the scorer chose in Settings.
final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ref.watch(appSettingsProvider).themeMode;

  /// Switches at once and saves in the background. A failed save only means
  /// the choice is forgotten at the next launch.
  Future<void> select(ThemeMode mode) async {
    state = mode;
    try {
      await ref.read(appSettingsProvider).setThemeMode(mode);
    } on Object catch (e) {
      debugPrint('Could not save the theme: $e');
    }
  }
}

/// Google sign-in. `main()` overrides it when the cloud is set up; tests and
/// builds without `google-services.json` get no sign-in.
final accountsProvider = Provider<Accounts>((ref) => const LocalOnlyAccounts());

/// The signed-in scorer, or null.
final scorerProvider = StreamProvider<Scorer?>((ref) {
  final accounts = ref.watch(accountsProvider);
  return accounts.changes;
});

/// Published matches. `main()` overrides it when the cloud is set up; null in
/// tests and builds without `google-services.json`.
final cloudMatchesProvider = Provider<CloudMatches?>((ref) => null);

/// The latest published matches, live, as the server's small cards: a list
/// never downloads every ball of every match. Empty without the cloud.
///
/// No automatic retry: Firestore reconnects by itself, and its errors (such
/// as a refused read) do not mend on their own, while each retry costs reads.
final publicMatchesProvider = StreamProvider.autoDispose<List<PublishedCard>>(
  (ref) => ref.watch(cloudMatchesProvider)?.recentCards() ?? Stream.value(const []),
  retry: _noRetry,
);

Duration? _noRetry(int retryCount, Object error) => null;

/// One published match as it is scored. Null once it is unpublished. A match
/// this app cannot read stays an error: retrying would not help.
final publishedMatchProvider = StreamProvider.autoDispose.family<PublishedMatch?, String>(
  (ref, matchId) {
    final cloud = ref.watch(cloudMatchesProvider);
    if (cloud == null) return Stream.value(null);
    return cloud.watch(matchId);
  },
  retry: _noRetry,
);

/// Players by mobile number. Null without the cloud, like
/// [cloudMatchesProvider].
final playerDirectoryProvider = Provider<PlayerDirectory?>((ref) => null);

/// One player in the directory, live. Null when there is no such player or no
/// cloud.
final playerProfileProvider = StreamProvider.autoDispose.family<PlayerProfile?, String>(
  (ref, playerId) => ref.watch(playerDirectoryProvider)?.watch(playerId) ?? Stream.value(null),
  retry: _noRetry,
);

/// The signed-in scorer's own player profile, claimed under their confirmed
/// number: the one a captain invited, or a new one. Null when signed out,
/// without a confirmed number or a name, or without the cloud. Claiming again is only
/// reads, so this is safe to rebuild.
final myProfileProvider = FutureProvider.autoDispose<PlayerProfile?>(
  (ref) async {
    final directory = ref.watch(playerDirectoryProvider);
    final scorer = ref.watch(scorerProvider).value ?? ref.watch(accountsProvider).current;
    if (directory == null || scorer == null || scorer.phone == null) return null;
    // A first sign-in with a number has no name yet: wait for it, or the new
    // profile would be called "Scorer".
    if (scorer.needsName) return null;
    return directory.claim(scorer);
  },
  retry: _noRetry,
);

/// Shared teams and join requests. Null without the cloud.
final cloudTeamsProvider = Provider<CloudTeams?>((ref) => null);

/// Deletes the signed-in account in the cloud. Null without the cloud.
final accountDeletionProvider = Provider<AccountDeletion?>((ref) => null);

/// Opens links in other apps. Override it in tests.
final externalLinksProvider = Provider<ExternalLinks>((ref) => const PlatformExternalLinks());

/// The Pavilion's grounds. Null without the cloud.
final cloudGroundsProvider = Provider<CloudGrounds?>((ref) => null);

/// The Pavilion's academies and box cricket. Null without the cloud.
final cloudPlacesProvider = Provider<CloudPlaces?>((ref) => null);

/// The Pavilion's scorers and umpires. Null without the cloud.
final cloudPeopleProvider = Provider<CloudPeople?>((ref) => null);

/// Sharing a saved team's invite. `main()` points it at the same
/// `SyncingTeamRepository` as [teamRepositoryProvider]; null without the cloud.
final teamSharingProvider = Provider<TeamSharing?>((ref) => null);

/// Players asking to join a team, live, for its captain. Empty without the
/// cloud.
final teamJoinsProvider = StreamProvider.autoDispose.family<List<JoinRequest>, String>(
  (ref, teamId) => ref.watch(cloudTeamsProvider)?.joins(teamId) ?? Stream.value(const []),
  retry: _noRetry,
);

/// The shared teams a player is in, for their profile. Empty without the
/// cloud or when it cannot be read.
final playerTeamsProvider = FutureProvider.autoDispose.family<List<PublishedTeam>, String>(
  (ref, playerId) async {
    final cloud = ref.watch(cloudTeamsProvider);
    if (cloud == null) return const [];
    try {
      return await cloud.teamsOfPlayer(playerId);
    } on Object catch (e) {
      debugPrint('Could not read the teams of $playerId: $e');
      return const [];
    }
  },
  retry: _noRetry,
);

/// The teams the signed-in player left since the app opened, by id. The
/// server takes a moment to take them off the squad; until a fresh copy
/// shows it, screens leave them out themselves.
final leftTeamsProvider = NotifierProvider<LeftTeamsNotifier, Set<String>>(LeftTeamsNotifier.new);

class LeftTeamsNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void add(String teamId) => state = {...state, teamId};
}

/// Drops the players who left the signed-in scorer's teams from the squads
/// on this phone ([TeamSharing.applyLeaves]): when the app opens, when the
/// scorer changes, and again when refreshed (a tapped team alert).
final teamLeavesSyncProvider = FutureProvider.autoDispose<void>((ref) async {
  final sharing = ref.watch(teamSharingProvider);
  if (sharing == null || ref.watch(scorerProvider).value == null) return;
  if (await sharing.applyLeaves() && ref.mounted) ref.invalidate(savedTeamsProvider);
}, retry: _noRetry);

/// Published tournaments and friendlies. Null without the cloud, like
/// [cloudMatchesProvider].
final cloudCupsProvider = Provider<CloudCups?>((ref) => null);

/// The Hall of fame of hat-trick gifts. Null without the cloud.
final cloudHallOfFameProvider = Provider<CloudHallOfFame?>((ref) => null);

/// Claiming a hat-trick gift. Null without the cloud.
final giftClaimsProvider = Provider<GiftClaims?>((ref) => null);

/// The latest Hall of fame entries, live. Empty without the cloud.
final hallOfFameProvider = StreamProvider.autoDispose<List<HallEntry>>(
  (ref) => ref.watch(cloudHallOfFameProvider)?.recent() ?? Stream.value(const []),
  retry: _noRetry,
);

/// One player's Hall of fame entries, live: what they won and can claim.
final playerWinsProvider = StreamProvider.autoDispose.family<List<HallEntry>, String>(
  (ref, playerId) => ref.watch(cloudHallOfFameProvider)?.forPlayer(playerId) ?? Stream.value(const []),
  retry: _noRetry,
);

/// The latest published tournaments, live. Empty without the cloud.
final publicTournamentsProvider = StreamProvider.autoDispose<List<PublishedTournament>>(
  (ref) => ref.watch(cloudCupsProvider)?.recentTournaments() ?? Stream.value(const []),
  retry: _noRetry,
);

/// Published friendlies still to come, live. Empty without the cloud.
final publicSchedulesProvider = StreamProvider.autoDispose<List<PublishedSchedule>>(
  (ref) =>
      ref.watch(cloudCupsProvider)?.upcomingSchedules(from: DateTime.now().subtract(upcomingGrace)) ??
      Stream.value(const []),
  retry: _noRetry,
);

/// Everyone's upcoming fixtures and friendlies, soonest first. Empty while
/// loading or offline.
final publicUpcomingProvider = Provider.autoDispose<List<UpcomingMatch>>((ref) {
  final tournaments = ref.watch(publicTournamentsProvider).value ?? const [];
  final schedules = ref.watch(publicSchedulesProvider).value ?? const [];
  return upcomingMatches(
    [for (final p in tournaments) p.tournament],
    [for (final p in schedules) p.schedule],
    DateTime.now(),
  );
});

/// How many recent cups the Pavilion's Organisers are drawn from.
const organiserCupWindow = 200;

/// Who runs cups, from the most recent published ones, most recently active
/// first. Empty without the cloud.
final organisersProvider = StreamProvider.autoDispose<List<Organiser>>(
  (ref) =>
      ref.watch(cloudCupsProvider)?.recentTournaments(limit: organiserCupWindow).map(organisersOf) ??
      Stream.value(const []),
  retry: _noRetry,
);

/// Every cup one organiser published, newest first, live.
final organiserCupsProvider = StreamProvider.autoDispose.family<List<PublishedTournament>, String>(
  (ref, uid) => ref.watch(cloudCupsProvider)?.tournamentsBy(uid).map(newestCupsFirst) ?? Stream.value(const []),
  retry: _noRetry,
);

/// One published tournament as it changes. Null once unpublished.
final publishedTournamentProvider = StreamProvider.autoDispose.family<PublishedTournament?, String>(
  (ref, id) => ref.watch(cloudCupsProvider)?.watchTournament(id) ?? Stream.value(null),
  retry: _noRetry,
);

/// A published tournament with its table, bracket and stats, from the matches
/// its organiser published. A match not published (scored signed out) counts
/// as not played yet.
final publicTournamentProgressProvider =
    Provider.autoDispose.family<AsyncValue<(TournamentProgress, String)?>, String>((ref, id) {
  return ref.watch(publishedTournamentProvider(id)).whenData((published) {
    if (published == null) return null;
    final states = <String, MatchState>{};
    for (final fixture in published.tournament.fixtures) {
      final matchId = fixture.matchId;
      if (matchId == null) continue;
      final match = ref.watch(publishedMatchProvider(matchId)).value;
      if (match == null) continue;
      try {
        states[matchId] = ScoringEngine.replay(match.record.setup, match.record.events);
      } on Object catch (e) {
        debugPrint('Leaving out published match $matchId: $e');
      }
    }
    return (progressOf(published.tournament, states), published.ownerName);
  });
});

/// Overridden in `main()` with the log the error handlers write to.
final errorLogProvider = Provider<ErrorLog>(
  (ref) => throw UnimplementedError('errorLogProvider must be overridden'),
);

/// The share sheet and file picker. Tests override this.
final deviceFilesProvider = Provider<DeviceFiles>((ref) => const PlatformDeviceFiles());

/// Player photos in the photos Worker. Null without the cloud or before the
/// Worker's address is set (`BNP_PHOTOS_URL`).
final photoStoreProvider = Provider<PhotoStore?>((ref) => null);

/// The phone's photo picker. Tests override this.
final devicePhotosProvider = Provider<DevicePhotos>((ref) => const PlatformDevicePhotos());

/// Links that open the app (team invites). Tests override this.
final appLinksProvider = Provider<AppLinks>((ref) => PlatformAppLinks());

/// The phone's contact picker. Tests override this.
final deviceContactsProvider = Provider<DeviceContacts>((ref) => const PlatformDeviceContacts());

/// The phone's notifications. `main()` overrides it on Android and iOS;
/// tests and other platforms get none.
final deviceNotificationsProvider = Provider<DeviceNotifications>((ref) => const NoDeviceNotifications());

/// What reminders this phone wants: before its own matches ([ownOn], null
/// until offered), how long before, and other people's matches it follows.
typedef ReminderSettings = ({bool? ownOn, ReminderLead lead, List<WatchedReminder> watched});

final reminderSettingsProvider = NotifierProvider<ReminderSettingsNotifier, ReminderSettings>(
  ReminderSettingsNotifier.new,
);

/// Said when the phone refuses notifications.
const notificationsOffMessage =
    "Notifications are off for BNP Scorer. Turn them on in your phone's Settings, then try again.";

/// Asks the phone, at the moment the user turns something on, whether the
/// app may notify. Null when allowed, else what to tell the user.
Future<String?> permitNotifications(DeviceNotifications device) async {
  if (!device.available) return 'Notifications are not available on this phone.';
  if (await device.allowed() || await device.requestPermission()) return null;
  return notificationsOffMessage;
}

class ReminderSettingsNotifier extends Notifier<ReminderSettings> {
  AppSettings get _settings => ref.read(appSettingsProvider);

  @override
  ReminderSettings build() {
    final settings = ref.watch(appSettingsProvider);
    return (
      ownOn: settings.remindersOn,
      lead: settings.reminderLead,
      watched: liveWatched(settings.watchedReminders, DateTime.now()),
    );
  }

  Future<String?> _permit() => permitNotifications(ref.read(deviceNotificationsProvider));

  /// Turns reminders before this phone's matches on or off. Turning them on
  /// asks for permission at that moment; a refusal leaves them off. Returns
  /// null when done, else the message to show.
  Future<String?> setOwn(bool on) async {
    if (on) {
      final refused = await _permit();
      if (refused != null) return refused;
    }
    state = (ownOn: on, lead: state.lead, watched: state.watched);
    await _settings.setRemindersOn(on);
    return null;
  }

  Future<void> setLead(ReminderLead lead) async {
    state = (ownOn: state.ownOn, lead: lead, watched: state.watched);
    await _settings.setReminderLead(lead);
  }

  bool isWatched(String upcomingId) => state.watched.any((w) => w.id == upcomingId);

  /// Follows or stops following someone else's [match]. Null when done,
  /// else the message to show.
  Future<String?> toggleWatched(UpcomingMatch match) async {
    if (isWatched(match.id)) {
      await _saveWatched([for (final w in state.watched) if (w.id != match.id) w]);
      return null;
    }
    final refused = await _permit();
    if (refused != null) return refused;
    await _saveWatched([...state.watched, WatchedReminder.of(match)]);
    return null;
  }

  /// Takes the latest time, ground and names of followed matches from
  /// [live], so a moved match moves its reminder. Saves only on a change.
  Future<void> refreshWatched(List<UpcomingMatch> live) async {
    final byId = {for (final m in live) m.id: m};
    final updated = [
      for (final w in state.watched)
        if (byId[w.id] case final m? when m.startsAt != null) WatchedReminder.of(m) else w,
    ];
    String encode(List<WatchedReminder> list) => jsonEncode([for (final w in list) w.toJson()]);
    if (encode(updated) != encode(state.watched)) await _saveWatched(updated);
  }

  Future<void> _saveWatched(List<WatchedReminder> watched) async {
    state = (ownOn: state.ownOn, lead: state.lead, watched: watched);
    await _settings.setWatchedReminders(watched);
  }
}

/// Keeps the phone's pending reminders in line with the upcoming matches and
/// [reminderSettingsProvider]. Watched by the home screen, so it reruns
/// whenever either changes.
final reminderSyncProvider = FutureProvider.autoDispose<List<Reminder>>((ref) async {
  final settings = ref.watch(reminderSettingsProvider);
  final device = ref.watch(deviceNotificationsProvider);
  final own = await ref.watch(upcomingProvider.future);
  final plan = planReminders(
    own: own,
    watched: settings.watched,
    ownOn: settings.ownOn ?? false,
    lead: settings.lead,
    now: DateTime.now(),
  );
  if (device.available) await device.replaceReminders(plan);
  return plan;
}, retry: _noRetry);

/// Overridden in `main()` with the real implementation.
final teamRepositoryProvider = Provider<TeamRepository>(
  (ref) => throw UnimplementedError('teamRepositoryProvider must be overridden'),
);

final savedTeamsProvider = FutureProvider.autoDispose<List<Team>>(
  (ref) => ref.watch(teamRepositoryProvider).loadAll(),
);

/// Each team's latest match and opponents on this phone, by team id, for
/// picking a team and its eleven on New match.
final teamHistoryProvider = FutureProvider.autoDispose<Map<String, TeamHistory>>(
  (ref) async => teamHistories(await ref.watch(matchRepositoryProvider).loadAll()),
);

/// Overridden in `main()` with the real implementation.
final tournamentRepositoryProvider = Provider<TournamentRepository>(
  (ref) => throw UnimplementedError('tournamentRepositoryProvider must be overridden'),
);

/// Every tournament with its derived table, stats and champion.
final tournamentsProvider = FutureProvider.autoDispose<List<TournamentProgress>>((ref) async {
  final tournaments = await ref.watch(tournamentRepositoryProvider).loadAll();
  final matches = await ref.watch(matchListProvider.future);
  final byId = {for (final m in matches) m.record.id: m.state};
  return [for (final t in tournaments) progressOf(t, byId)];
});

/// Overridden in `main()` with the real implementation.
final scheduleRepositoryProvider = Provider<ScheduleRepository>(
  (ref) => throw UnimplementedError('scheduleRepositoryProvider must be overridden'),
);

final schedulesProvider = FutureProvider.autoDispose<List<ScheduledMatch>>(
  (ref) => ref.watch(scheduleRepositoryProvider).loadAll(),
);

/// Dated fixtures not started yet and scheduled friendlies, soonest first.
final upcomingProvider = FutureProvider.autoDispose<List<UpcomingMatch>>((ref) async {
  final tournaments = await ref.watch(tournamentsProvider.future);
  final schedules = await ref.watch(schedulesProvider.future);
  return upcomingMatches([for (final p in tournaments) p.tournament], schedules, DateTime.now());
});

/// A stored match with its replayed state, for lists.
typedef MatchSummary = ({MatchRecord record, MatchState state});

/// Whether [summary]'s match is being played now, by the rule the website
/// uses too: one not finished and not saved for six hours is stopped, not
/// live (its scorer left without ending it).
/// [now] is the time to judge by: `ref.watch(clockProvider)()` in a widget.
MatchNow nowOf(MatchSummary summary, DateTime now) => matchNow(
      finished: summary.state.isCompleted,
      lastSaved: summary.record.updatedAt,
      now: now,
    );

/// The time, for what depends on how long ago something happened. Tests and
/// the website's screenshots (drawn for a fixed day) set their own.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// A finished match in a player's career: everyone's line in it and when
/// it was played. One [onPhone] opens for scoring; any other was published
/// by someone else and opens read-only.
typedef CareerLine = ({MatchLines lines, DateTime createdAt, bool onPhone});

/// A player's career as far as it is loaded, oldest first: the finished
/// matches on this phone and, in cloud builds, the latest of everyone's
/// published ones. [cloudMissed] is true when the cloud could not be read,
/// so only this phone's are shown. [hasOlder] is true when the cloud holds
/// earlier matches not brought yet ([PlayerLinesNotifier.loadOlder]).
typedef PlayerCareer = ({List<CareerLine> matches, bool cloudMissed, bool hasOlder});

/// What [PlayerLinesNotifier] holds: every finished match found so far,
/// those the player took off their profile too, and where the next page of
/// published ones starts (null: there is none).
typedef LoadedLines = ({List<CareerLine> matches, bool cloudMissed, String? next});

/// A player's finished matches, as lines: this phone's matches replayed
/// here, and everyone's published ones as the server stored them
/// (`matchLines`), a page at a time, newest first.
final playerLinesProvider = AsyncNotifierProvider.autoDispose.family<PlayerLinesNotifier, LoadedLines, String>(
  PlayerLinesNotifier.new,
  retry: _noRetry,
);

class PlayerLinesNotifier extends AsyncNotifier<LoadedLines> {
  PlayerLinesNotifier(this.playerId);

  final String playerId;

  /// How many published matches one read brings. A career older than this
  /// is brought when asked for ([loadOlder]), not at once.
  static const pageSize = 100;

  /// The matches on this phone that name the player, finished or not: the
  /// phone's own copy stands in for the published one.
  final _onPhone = <String>{};

  @override
  Future<LoadedLines> build() async {
    _onPhone.clear();
    final found = <CareerLine>[];
    for (final m in await ref.watch(matchListProvider.future)) {
      if (!matchPlayerIds(m.record.setup).contains(playerId)) continue;
      _onPhone.add(m.record.id);
      final lines = matchLinesOf(m.state);
      if (lines != null) found.add((lines: lines, createdAt: m.record.createdAt, onPhone: true));
    }
    var cloudMissed = false;
    String? next;
    final cloud = ref.watch(cloudMatchesProvider);
    if (cloud != null) {
      try {
        final page = await cloud.linesOf(playerId, limit: pageSize);
        found.addAll(_published(page));
        next = page.next;
      } on Object catch (e) {
        debugPrint('Could not read the published matches of $playerId: $e');
        cloudMissed = true;
      }
    }
    return (matches: _oldestFirst(found), cloudMissed: cloudMissed, next: next);
  }

  /// Brings the page of published matches before those loaded. Returns
  /// null when done (or there was nothing to bring), else what to tell the
  /// person.
  Future<String?> loadOlder() async {
    final loaded = state.value;
    final cloud = ref.read(cloudMatchesProvider);
    final after = loaded?.next;
    if (loaded == null || after == null || cloud == null) return null;
    try {
      final page = await cloud.linesOf(playerId, limit: pageSize, after: after);
      if (!ref.mounted) return null;
      state = AsyncData((
        matches: _oldestFirst([...loaded.matches, ..._published(page)]),
        cloudMissed: false,
        next: page.next,
      ));
      return null;
    } on Object catch (e) {
      debugPrint('Could not read older matches of $playerId: $e');
      return 'Could not load older matches. Check your connection and try again.';
    }
  }

  Iterable<CareerLine> _published(LinesPage page) sync* {
    for (final match in page.matches) {
      if (_onPhone.contains(match.lines.matchId)) continue;
      yield (lines: match.lines, createdAt: match.createdAt, onPhone: false);
    }
  }

  static List<CareerLine> _oldestFirst(List<CareerLine> matches) =>
      matches..sort((a, b) => a.createdAt.compareTo(b.createdAt));
}

/// The matches a player took off their profile ("Not me"): a scorer picked
/// them for a match they did not play. None without the cloud.
final hiddenMatchIdsProvider = Provider.autoDispose.family<Set<String>, String>(
  (ref, playerId) => {...?ref.watch(playerProfileProvider(playerId)).value?.hiddenMatchIds},
);

/// A player's career: the finished matches that name them, without those
/// they took off their profile, whoever is looking.
final playerCareerProvider = Provider.autoDispose.family<AsyncValue<PlayerCareer>, String>((ref, playerId) {
  final hidden = ref.watch(hiddenMatchIdsProvider(playerId));
  return ref.watch(playerLinesProvider(playerId)).whenData(
        (loaded) => (
          matches: [
            for (final m in loaded.matches)
              if (!hidden.contains(m.lines.matchId)) m,
          ],
          cloudMissed: loaded.cloudMissed,
          hasOlder: loaded.next != null,
        ),
      );
});

/// A match in a list of a player's, team's, ground's or Pavilion person's
/// matches, finished or not: from this phone ([summary]) or, for a
/// published one, the server's [card].
typedef PlayerMatchCard = ({String id, DateTime createdAt, MatchSummary? summary, PublishedCard? card});

/// Matches found for a list, newest first: those on this phone and, in
/// cloud builds, the server's cards of everyone's published ones.
/// [cloudMissed] is true when the cloud could not be read, so only this
/// phone's are shown.
typedef FoundCards = ({List<PlayerMatchCard> matches, bool cloudMissed});

List<PlayerMatchCard> _newestFirst(Iterable<PlayerMatchCard> matches) =>
    matches.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

/// The matches on this phone [picks] chooses, by id.
Future<Map<String, PlayerMatchCard>> _onPhoneCards(Ref ref, bool Function(MatchSetup setup) picks) async => {
      for (final m in await ref.watch(matchListProvider.future))
        if (picks(m.record.setup))
          m.record.id: (id: m.record.id, createdAt: m.record.createdAt, summary: m, card: null),
    };

bool Function(MatchSetup setup) _naming(String playerId) => (setup) => matchPlayerIds(setup).contains(playerId);

PlayerMatchCard _cloudCard(PublishedCard card) => (id: card.id, createdAt: card.createdAt, summary: null, card: card);

/// Every match that names a player, finished or not, newest first, without
/// those they took off their profile: this phone's and the latest hundred
/// published ones, as cards. [cloudMissed] as on [PlayerCareer].
final playerMatchCardsProvider = FutureProvider.autoDispose.family<FoundCards, String>(
  (ref, playerId) async {
    final hidden = ref.watch(hiddenMatchIdsProvider(playerId));
    final byId = await _onPhoneCards(ref, _naming(playerId));
    var cloudMissed = false;
    final cloud = ref.watch(cloudMatchesProvider);
    if (cloud != null) {
      try {
        for (final card in await cloud.cardsOf(playerId)) {
          byId.putIfAbsent(card.id, () => _cloudCard(card));
        }
      } on Object catch (e) {
        debugPrint('Could not read the match cards of $playerId: $e');
        cloudMissed = true;
      }
    }
    return (matches: _newestFirst(byId.values.where((m) => !hidden.contains(m.id))), cloudMissed: cloudMissed);
  },
  retry: _noRetry,
);

/// The matches a player took off their profile, newest first, for them to
/// put back. Found by id, so one is here however old it is.
final hiddenMatchCardsProvider = FutureProvider.autoDispose.family<List<PlayerMatchCard>, String>(
  (ref, playerId) async {
    final hidden = ref.watch(hiddenMatchIdsProvider(playerId));
    if (hidden.isEmpty) return const [];
    final onPhone = await _onPhoneCards(ref, _naming(playerId));
    final found = [
      for (final id in hidden) ?onPhone[id],
    ];
    final cloud = ref.watch(cloudMatchesProvider);
    if (cloud != null) {
      final cards = await cloud.cardsById(hidden.where((id) => !onPhone.containsKey(id)));
      found.addAll(cards.map(_cloudCard));
    }
    return _newestFirst(found);
  },
  retry: _noRetry,
);

/// The signed-in player's own profile as it changes (the matches they took
/// off it, say). Null when [myProfileProvider] is.
final myLiveProfileProvider = Provider.autoDispose<PlayerProfile?>((ref) {
  final me = ref.watch(myProfileProvider).value;
  if (me == null) return null;
  return ref.watch(playerProfileProvider(me.id)).value ?? me;
});

/// The published matches the signed-in player is picked in that are not
/// over, by id, latest first. Empty when signed out, without a confirmed
/// number, or without the cloud.
final myUnfinishedMatchesProvider = StreamProvider.autoDispose<List<String>>(
  (ref) {
    final cloud = ref.watch(cloudMatchesProvider);
    final me = ref.watch(myProfileProvider).value;
    if (cloud == null || me == null) return Stream.value(const []);
    return cloud.unfinishedOf(me.id);
  },
  retry: _noRetry,
);

/// The matches on this phone [onPhone] picks, and the server's cards of
/// the published matches [of] [id], newest first.
Future<FoundCards> _findCards(
  Ref ref, {
  required bool Function(MatchSetup setup) onPhone,
  required MatchesOf of,
  required String id,
}) async {
  final byId = await _onPhoneCards(ref, onPhone);
  var cloudMissed = false;
  final cloud = ref.watch(cloudMatchesProvider);
  if (cloud != null) {
    try {
      for (final card in await cloud.cardsWhere(of, id)) {
        byId.putIfAbsent(card.id, () => _cloudCard(card));
      }
    } on Object catch (e) {
      debugPrint('Could not read the match cards of ${of.name} $id: $e');
      cloudMissed = true;
    }
  }
  return (matches: _newestFirst(byId.values), cloudMissed: cloudMissed);
}

/// A team's matches, by its id, for its page.
final teamMatchesProvider = FutureProvider.autoDispose.family<FoundCards, String>(
  (ref, teamId) => _findCards(
    ref,
    onPhone: (setup) => setup.teamA.id == teamId || setup.teamB.id == teamId,
    of: MatchesOf.team,
    id: teamId,
  ),
  retry: _noRetry,
);

/// A team's finished matches, oldest first, for its stats: this phone's
/// replayed here, and the latest hundred published ones as the server
/// stored their lines. [cloudMissed] as on [FoundCards].
final teamLinesProvider = FutureProvider.autoDispose.family<({List<CareerLine> matches, bool cloudMissed}), String>(
  (ref, teamId) async {
    final onPhone = <String>{};
    final found = <CareerLine>[];
    for (final m in await ref.watch(matchListProvider.future)) {
      final setup = m.record.setup;
      if (setup.teamA.id != teamId && setup.teamB.id != teamId) continue;
      onPhone.add(m.record.id);
      final lines = matchLinesOf(m.state);
      if (lines != null) found.add((lines: lines, createdAt: m.record.createdAt, onPhone: true));
    }
    var cloudMissed = false;
    final cloud = ref.watch(cloudMatchesProvider);
    if (cloud != null) {
      try {
        for (final match in await cloud.teamLinesOf(teamId)) {
          if (onPhone.contains(match.lines.matchId)) continue;
          found.add((lines: match.lines, createdAt: match.createdAt, onPhone: false));
        }
      } on Object catch (e) {
        debugPrint('Could not read the match lines of team $teamId: $e');
        cloudMissed = true;
      }
    }
    found.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return (matches: found, cloudMissed: cloudMissed);
  },
  retry: _noRetry,
);

/// A registered ground's matches, by its id, for its page.
final groundMatchesProvider = FutureProvider.autoDispose.family<FoundCards, String>(
  (ref, groundId) => _findCards(
    ref,
    onPhone: (setup) => setup.groundId == groundId,
    of: MatchesOf.ground,
    id: groundId,
  ),
  retry: _noRetry,
);

/// Grounds whose name or town starts the words typed; the newest when
/// nothing is typed. Empty without the cloud; an error offline.
final groundSearchProvider = FutureProvider.autoDispose.family<List<Ground>, String>(
  (ref, query) async => await ref.watch(cloudGroundsProvider)?.search(query) ?? const [],
  retry: _noRetry,
);

/// Someone in the Pavilion, by role and account id.
typedef PersonKey = (PavilionRole role, String uid);

/// A listed person's published matches, for their page: the matches a
/// scorer published, or the matches that name an umpire.
final personMatchesProvider = FutureProvider.autoDispose.family<FoundCards, PersonKey>(
  (ref, key) => _findCards(
    ref,
    // Matches on this phone are found through the cloud like everyone's, so
    // the page shows only what anyone can check.
    onPhone: (_) => false,
    of: _matchesOf(key.$1),
    id: key.$2,
  ),
  retry: _noRetry,
);

/// How many published matches a person scored or umpired, before any they
/// hid; null without the cloud.
final matchesDoneProvider = FutureProvider.autoDispose.family<int?, PersonKey>(
  (ref, key) async {
    final cloud = ref.watch(cloudMatchesProvider);
    if (cloud == null) return null;
    return cloud.countWhere(_matchesOf(key.$1), key.$2);
  },
  retry: _noRetry,
);

MatchesOf _matchesOf(PavilionRole role) => switch (role) {
      PavilionRole.scorer => MatchesOf.scorer,
      PavilionRole.umpire => MatchesOf.umpire,
    };

/// People of a role whose name, town or places start the words typed; the
/// newest when nothing is typed. Empty without the cloud; an error offline.
final peopleSearchProvider = FutureProvider.autoDispose.family<List<PersonListing>, (PavilionRole, String)>(
  (ref, key) async => await ref.watch(cloudPeopleProvider)?.search(key.$1, key.$2) ?? const [],
  retry: _noRetry,
);

/// One person's listing, read again after they change it. Null when there
/// is none.
final personListingProvider = FutureProvider.autoDispose.family<PersonListing?, PersonKey>(
  (ref, key) async => ref.watch(cloudPeopleProvider)?.byUid(key.$1, key.$2),
  retry: _noRetry,
);

/// Places of a kind whose name or town starts the words typed; the newest
/// when nothing is typed. Empty without the cloud; an error offline.
final placeSearchProvider = FutureProvider.autoDispose.family<List<Place>, (PlaceKind, String)>(
  (ref, key) async => await ref.watch(cloudPlacesProvider)?.search(key.$1, key.$2) ?? const [],
  retry: _noRetry,
);

/// One place, read again after its owner changes it. Null when gone.
final placeProvider = FutureProvider.autoDispose.family<Place?, (PlaceKind, String)>(
  (ref, key) async => ref.watch(cloudPlacesProvider)?.byId(key.$1, key.$2),
  retry: _noRetry,
);

/// One ground, read again after its owner changes it. Null when gone.
final groundProvider = FutureProvider.autoDispose.family<Ground?, String>(
  (ref, groundId) async => ref.watch(cloudGroundsProvider)?.byId(groundId),
  retry: _noRetry,
);

/// Teams anyone can find whose name or city starts the words typed. Empty
/// without the cloud or with nothing typed; an error offline.
final teamSearchProvider = FutureProvider.autoDispose.family<List<PublishedTeam>, String>(
  (ref, query) async {
    final cloud = ref.watch(cloudTeamsProvider);
    if (cloud == null || query.trim().isEmpty) return const [];
    return cloud.search(query);
  },
  retry: _noRetry,
);

/// A published team by its id: the original of a linked copy, or a team
/// found by search. Null when it is not (or no longer) published.
final publishedTeamProvider = FutureProvider.autoDispose.family<PublishedTeam?, String>(
  (ref, teamId) async => ref.watch(cloudTeamsProvider)?.teamById(teamId),
  retry: _noRetry,
);

/// Career numbers from every finished match. Derived, never stored.
final statsProvider = FutureProvider.autoDispose<StatsBook>((ref) async {
  final matches = await ref.watch(matchListProvider.future);
  final oldestFirst = [...matches]
    ..sort((a, b) => a.record.createdAt.compareTo(b.record.createdAt));
  return computeStats(oldestFirst.map((m) => m.state));
});

final matchListProvider = FutureProvider.autoDispose<List<MatchSummary>>((ref) async {
  final records = await ref.watch(matchRepositoryProvider).loadAll();
  final summaries = <MatchSummary>[];
  for (final record in records) {
    try {
      summaries.add((
        record: record,
        state: ScoringEngine.replay(record.setup, record.events),
      ));
    } on ScoringException catch (e) {
      debugPrint('Skipping match ${record.id} with an invalid log: $e');
    }
  }
  return summaries;
});

/// Firebase Cloud Messaging. `main()` overrides it in cloud builds on
/// Android; tests, iOS (until it has an APNs key) and builds without the
/// cloud get none.
final pushMessagesProvider = Provider<PushMessages>((ref) => const NoPushMessages());

/// Where push registrations are kept. Null without the cloud.
final pushDevicesProvider = Provider<PushDevices?>((ref) => null);

final pushRegistrationProvider = Provider<PushRegistration>(
  (ref) => PushRegistration(
    push: ref.watch(pushMessagesProvider),
    devices: ref.watch(pushDevicesProvider),
    settings: ref.watch(appSettingsProvider),
  ),
);

/// The pushes this phone asked for.
final pushKindsProvider = NotifierProvider<PushKindsNotifier, Set<PushKind>>(PushKindsNotifier.new);

class PushKindsNotifier extends Notifier<Set<PushKind>> {
  @override
  Set<PushKind> build() => ref.watch(appSettingsProvider).pushKinds;

  /// Turns one kind on or off. Turning one on needs a signed-in scorer, since
  /// pushes go to people, and asks for permission at that moment. Null when
  /// done, else the message to show.
  Future<String?> set(PushKind kind, bool on) async {
    if (on) {
      if (!ref.read(pushRegistrationProvider).available) return 'Updates are not available on this phone yet.';
      if (ref.read(accountsProvider).current == null) return 'Sign in first, so updates know who they are for.';
      final refused = await permitNotifications(ref.read(deviceNotificationsProvider));
      if (refused != null) return refused;
    }
    state = on ? {...state, kind} : ({...state}..remove(kind));
    await ref.read(appSettingsProvider).setPushKinds(state);
    return null;
  }
}

/// BNP Scorer news (hat-trick heroes and gifts): null until decided. Unlike
/// the other alerts it needs no account: phones join a push topic.
final newsProvider = NotifierProvider<NewsNotifier, bool?>(NewsNotifier.new);

class NewsNotifier extends Notifier<bool?> {
  @override
  bool? build() => ref.watch(appSettingsProvider).newsOn;

  /// Turns news on or off. Turning it on asks for permission at that moment;
  /// a refusal leaves it off. Null when done, else the message to show.
  Future<String?> set(bool on) async {
    final registration = ref.read(pushRegistrationProvider);
    if (on) {
      if (!registration.push.available) return 'News is not available on this phone yet.';
      final refused = await permitNotifications(ref.read(deviceNotificationsProvider));
      if (refused != null) return refused;
    }
    state = on;
    await ref.read(appSettingsProvider).setNewsOn(on);
    if (!await registration.setNews(on) && on) return 'Could not turn news on. Check your connection and try again.';
    return null;
  }

  /// "Not now" on the offer: decided off, so the offer does not come back.
  Future<void> decline() async {
    state = false;
    await ref.read(appSettingsProvider).setNewsOn(false);
  }
}

/// Keeps BNP Scorer news joined: on each launch and token change while it
/// is on, and turned on once for a phone that already allows notifications
/// (owner's call, 2026-12-01). Watched by the home screen.
final newsSyncProvider = FutureProvider.autoDispose<void>((ref) async {
  final registration = ref.watch(pushRegistrationProvider);
  if (!registration.push.available) return;
  var on = ref.watch(newsProvider);
  if (on == null && await ref.read(deviceNotificationsProvider).allowed()) {
    await ref.read(appSettingsProvider).setNewsOn(true);
    on = true;
    if (ref.mounted) ref.invalidate(newsProvider);
  }
  if (on != true) return;
  final refreshes = registration.push.tokenRefreshes.listen((_) => registration.setNews(true));
  ref.onDispose(refreshes.cancel);
  await registration.setNews(true);
}, retry: _noRetry);

/// Handing a live match to another scorer. Null without the cloud.
final matchHandoversProvider = Provider<MatchHandovers?>((ref) => null);

/// How long a handed-over match keeps following the new scorer's copy: a
/// day's play, and then some.
const mirrorHandedOverFor = Duration(days: 2);

/// Keeps this phone's copy of each match it handed over in step with the
/// new scorer's, so its scorecard, stats and cup tables stay right. Saved
/// locally only: a handed-over copy is never published. Watched by the
/// home screen.
final handoverMirrorProvider = FutureProvider.autoDispose<void>((ref) async {
  final cloud = ref.watch(cloudMatchesProvider);
  if (cloud == null) return;
  final repository = ref.read(matchRepositoryProvider);
  final since = DateTime.now().subtract(mirrorHandedOverFor);
  final handedOver = [
    for (final r in await repository.loadAll())
      if (r.handedOverTo != null && r.updatedAt.isAfter(since)) r,
  ];
  for (final local in handedOver) {
    var current = local;
    final subscription = cloud.watch(local.id).listen((published) async {
      if (published == null || !ref.mounted) return;
      final events = published.record.events;
      if (sameEvents(events, current.events)) return;
      current = current.withEvents(events);
      await repository.save(current);
      if (ref.mounted) ref.invalidate(matchListProvider);
    }, onError: (Object _) {});
    ref.onDispose(subscription.cancel);
  }
}, retry: _noRetry);

/// Whether two event logs are the same, ball for ball.
bool sameEvents(List<MatchEvent> a, List<MatchEvent> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (jsonEncode(a[i].toJson()) != jsonEncode(b[i].toJson())) return false;
  }
  return true;
}

/// How long a followed match stays followed: past a day's play, a match is
/// over and its pushes with it.
const followFor = Duration(days: 2);

/// Published matches this phone follows, by id, with when it began.
final followedMatchesProvider = NotifierProvider<FollowedMatchesNotifier, Map<String, DateTime>>(
  FollowedMatchesNotifier.new,
);

class FollowedMatchesNotifier extends Notifier<Map<String, DateTime>> {
  @override
  Map<String, DateTime> build() {
    final since = DateTime.now().subtract(followFor);
    return {
      for (final e in ref.watch(appSettingsProvider).followedMatches.entries)
        if (e.value.isAfter(since)) e.key: e.value,
    };
  }

  bool isFollowing(String matchId) => state.containsKey(matchId);

  /// Follows or stops following a published match. Following needs a
  /// signed-in scorer and turns "Matches you follow" on, asking for
  /// permission then if it is the first time. Null when done, else the
  /// message to show.
  Future<String?> toggle(String matchId) async {
    if (isFollowing(matchId)) {
      await _save({...state}..remove(matchId));
      return null;
    }
    if (!ref.read(pushKindsProvider).contains(PushKind.follow)) {
      final refused = await ref.read(pushKindsProvider.notifier).set(PushKind.follow, true);
      if (refused != null) return refused;
    }
    await _save({...state, matchId: DateTime.now()});
    return null;
  }

  Future<void> _save(Map<String, DateTime> followed) async {
    state = followed;
    await ref.read(appSettingsProvider).setFollowedMatches(followed);
  }
}

/// Keeps this phone's push registration in step with the scorer, the kinds
/// chosen, the matches followed, and token changes. Watched by the home
/// screen.
final pushSyncProvider = FutureProvider.autoDispose<void>((ref) async {
  final registration = ref.watch(pushRegistrationProvider);
  if (!registration.available) return;
  final scorer = ref.watch(scorerProvider).value;
  final kinds = ref.watch(pushKindsProvider);
  final follows = ref.watch(followedMatchesProvider).keys.toList()..sort();
  Future<void> sync() => registration.sync(scorer, kinds, follows: follows);
  final refreshes = registration.push.tokenRefreshes.listen((_) => sync());
  ref.onDispose(refreshes.cancel);
  await sync();
}, retry: _noRetry);

