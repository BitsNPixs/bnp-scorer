import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/account_deletion.dart';
import '../data/accounts.dart';
import '../data/app_info.dart';
import '../data/error_log.dart';
import '../data/pavilion_people.dart';
import '../data/pavilion_places.dart';
import '../data/phone_numbers.dart';
import '../data/photo_store.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/inputs.dart';
import '../widgets/avatars.dart';
import '../widgets/hall_of_fame.dart';
import '../widgets/phone_link_sheet.dart';
import '../widgets/push_settings.dart';
import '../widgets/reminders.dart';
import '../widgets/scoring_sheets.dart';
import '../widgets/surface_panel.dart';
import 'backup_screen.dart';
import 'grounds_screen.dart';
import 'organisers_screen.dart';
import 'people_screen.dart';
import 'places_screen.dart';
import 'player_profile_screen.dart';

/// Opens Settings, from the button at the top of Matches.
Future<void> openSettings(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));

/// The address of the privacy policy, shown in the Privacy sheet.
const privacyPolicyAddress = 'bitsnpixs.github.io/bnp-scorer/privacy.html';

/// Everything that is not a match, in plain words: who you are at the top,
/// then short groups whose rows each open their own page or sheet.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  static const _themeLabels = {
    ThemeMode.system: 'Same as phone',
    ThemeMode.light: 'Light',
    ThemeMode.dark: 'Dark',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsProvider);
    final signedIn = accounts.available && (ref.watch(scorerProvider).value ?? accounts.current) != null;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (accounts.available) ...[const _YouCard(), const SizedBox(height: 20)],
          if (ref.watch(cloudGroundsProvider) != null) ...[const _Pavilion(), const SizedBox(height: 20)],
          const SectionLabel('Settings'),
          const SizedBox(height: 8),
          _Group(
            rows: [
              _Row(
                icon: Icons.contrast_rounded,
                title: 'Light or dark screen',
                value: _themeLabels[ref.watch(themeModeProvider)],
                onTap: () => showThemeSheet(context),
              ),
              if (ref.watch(deviceNotificationsProvider).available)
                _Row(
                  icon: Icons.notifications_rounded,
                  title: 'Reminders and alerts',
                  subtitle: 'Before a match, and during matches you follow',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const AlertsScreen()),
                  ),
                ),
              if (signedIn)
                _Row(
                  icon: Icons.person_rounded,
                  title: 'My account',
                  subtitle: 'Mobile number, Google, sign out',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const AccountScreen()),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          const SectionLabel('Your data'),
          const SizedBox(height: 8),
          _Group(
            rows: [
              _Row(
                icon: Icons.backup_rounded,
                title: 'Save a copy of my matches',
                subtitle: 'To keep them safe or move to a new phone',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const BackupScreen()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const SectionLabel('Help'),
          const SizedBox(height: 8),
          _Group(
            rows: [
              _Row(
                icon: Icons.chat_bubble_outline_rounded,
                title: "Something's not working?",
                subtitle: 'Send us a message',
                onTap: () => _reportProblem(context, ref),
              ),
              _Row(
                icon: Icons.lock_outline_rounded,
                title: 'Privacy',
                subtitle: 'What we keep and what is public',
                onTap: () => _showPrivacy(context, cloud: accounts.available),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  'Version $appVersionLabel · BitsNPixs ·',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: muted, fontSize: 12.5),
                ),
              ),
              TextButton(
                onPressed: () => showLicensePage(
                  context: context,
                  applicationName: 'BNP Scorer',
                  applicationLegalese: '© 2026 BitsNPixs Technologies Private Limited',
                ),
                child: const Text('Credits'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The Pavilion: cricket places and people near you (docs/ROADMAP.md
/// "Pavilion"). A tile without a page says SOON.
class _Pavilion extends StatelessWidget {
  const _Pavilion();

  @override
  Widget build(BuildContext context) {
    final tiles = [
      _PavilionTile(
        icon: Icons.stadium_rounded,
        title: 'Grounds',
        subtitle: 'Find one, or add yours',
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const GroundsScreen())),
      ),
      _PavilionTile(
        icon: Icons.scoreboard_outlined,
        title: 'Scorers',
        subtitle: 'Find one, or list yourself',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const PeopleScreen(role: PavilionRole.scorer)),
        ),
      ),
      _PavilionTile(
        icon: Icons.sports_rounded,
        title: 'Umpires',
        subtitle: 'Find one, or list yourself',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const PeopleScreen(role: PavilionRole.umpire)),
        ),
      ),
      _PavilionTile(
        icon: Icons.school_rounded,
        title: 'Academies',
        subtitle: 'Coaching near you',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const PlacesScreen(kind: PlaceKind.academy)),
        ),
      ),
      _PavilionTile(
        icon: Icons.grid_on_rounded,
        title: 'Box cricket & nets',
        subtitle: 'Book a slot',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const PlacesScreen(kind: PlaceKind.box)),
        ),
      ),
      _PavilionTile(
        icon: Icons.emoji_events_outlined,
        title: 'Organisers',
        subtitle: 'Who runs cups',
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const OrganisersScreen())),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Pavilion'),
        const SizedBox(height: 2),
        Text(
          'Grounds, scorers, umpires near you',
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < tiles.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 8),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: tiles[i]),
                const SizedBox(width: 8),
                Expanded(child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox()),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// One place in the Pavilion; without [onTap] it is not built yet.
class _PavilionTile extends StatelessWidget {
  const _PavilionTile({required this.icon, required this.title, required this.subtitle, this.onTap});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final soon = onTap == null;
    return Opacity(
      opacity: soon ? 0.5 : 1,
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(10)),
                      child: Icon(icon, color: scheme.onPrimaryContainer),
                    ),
                    const Spacer(),
                    if (soon)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(6)),
                        child: Text('SOON', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: scheme.onSurfaceVariant)),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A panel of rows, separated by thin lines.
class _Group extends StatelessWidget {
  const _Group({required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => SurfacePanel(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (final (i, row) in rows.indexed) ...[
              if (i > 0) const Divider(height: 1),
              row,
            ],
          ],
        ),
      );
}

/// One row of Settings: an icon, a title, an optional line under it, and
/// the current choice or an arrow.
class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    this.subtitle,
    this.value,
    this.onTap,
    this.color,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// The current choice, shown on the right.
  final String? value;
  final VoidCallback? onTap;

  /// For a row that warns, such as Sign out.
  final Color? color;

  /// Replaces the arrow.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final subtitle = this.subtitle;
    final value = this.value;
    return ListTile(
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(10)),
        child: Icon(icon, size: 20, color: color ?? scheme.primary),
      ),
      title: Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontWeight: FontWeight.w600, color: color),
      ),
      subtitle: subtitle == null ? null : Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: trailing ??
          (onTap == null
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (value != null)
                      Text(value, style: TextStyle(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
                    Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
                  ],
                )),
      onTap: onTap,
    );
  }
}

/// Who you are, at the top of Settings. Signed out, it says what signing in
/// gives and offers both ways in.
class _YouCard extends ConsumerWidget {
  const _YouCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsProvider);
    final scorer = ref.watch(scorerProvider).value ?? accounts.current;
    final light = Colors.white.withValues(alpha: 0.8);
    final text = Theme.of(context).textTheme;
    final byNumber = ref.watch(playerDirectoryProvider) != null;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.neon.withValues(alpha: 0.35)),
      ),
      child: scorer == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('SHARE YOUR SCORES LIVE', style: scoreStyle(22, color: Colors.white, weight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(
                  'Sign in so friends can follow your matches ball by ball, and your runs count on your player '
                  'profile.',
                  style: text.bodyMedium?.copyWith(color: light),
                ),
                const SizedBox(height: 12),
                if (byNumber) ...[
                  FilledButton.icon(
                    onPressed: () => _signInWithPhone(context),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.phone_iphone_rounded),
                    label: const Text('Use mobile number'),
                  ),
                  const SizedBox(height: 8),
                ],
                FilledButton.icon(
                  onPressed: () => _signInWithGoogle(context, accounts),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: Colors.white.withValues(alpha: 0.12),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.account_circle_rounded),
                  label: const Text('Use Google'),
                ),
                const SizedBox(height: 8),
                Text('Free. Scoring works without it.', style: text.bodySmall?.copyWith(color: light)),
              ],
            )
          : Row(
              children: [
                PlayerAvatar(
                  name: scorer.name,
                  radius: 26,
                  photoUrl: scorer.phone == null ? null : ref.watch(myProfileProvider).value?.photoUrl,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        scorer.name.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: scoreStyle(22, color: Colors.white, weight: FontWeight.w800),
                      ),
                      Text(
                        'Friends can follow your matches live',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(color: light),
                      ),
                    ],
                  ),
                ),
                if (byNumber) _ProfileButton(scorer: scorer),
              ],
            ),
    );
  }
}

/// Opens the scorer's player profile, or the step it still needs: a mobile
/// number to claim it, or a name.
class _ProfileButton extends ConsumerWidget {
  const _ProfileButton({required this.scorer});

  final Scorer scorer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = TextButton.styleFrom(foregroundColor: AppColors.neon);
    if (scorer.phone == null) {
      return TextButton(onPressed: () => _linkNumber(context), style: style, child: const Text('Add number'));
    }
    if (scorer.needsName) {
      return TextButton(
        onPressed: () => showPhoneLinkSheet(context, nameOnly: true),
        style: style,
        child: const Text('Add your name'),
      );
    }
    final mine = ref.watch(myProfileProvider);
    final profile = mine.value;
    return TextButton(
      onPressed: profile == null
          ? () => ref.invalidate(myProfileProvider)
          : () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => PlayerProfileScreen(playerId: profile.id)),
              ),
      style: style,
      child: Text(switch (mine) {
        AsyncData() => 'My profile',
        AsyncError() => 'Try again',
        _ => 'Setting up…',
      }),
    );
  }
}

/// What signing in makes public, said before either way of signing in.
const publicNotice = "While you're signed in, every new match, tournament and scheduled "
    'match you create is public: anyone with BNP Scorer can follow it, including the player names '
    'and your name. Your email and who has paid entry fees are never shared. Deleting '
    'unpublishes it. What is already on this phone stays private, except your teams: anyone can '
    'find them by search and play them, unless you turn off Show in search on a team. A mobile '
    'number you add is used only to find your player profile and is never shown.';

Future<bool> _agree(BuildContext context) async {
  final agreed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Publish your matches?'),
      content: const Text(publicNotice),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Not now')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Sign in'),
        ),
      ],
    ),
  );
  return agreed ?? false;
}

Future<void> _signInWithPhone(BuildContext context) async {
  if (!await _agree(context) || !context.mounted) return;
  final signedIn = await showPhoneLinkSheet(context);
  if (signedIn && context.mounted) showMessage(context, 'Signed in with your number.');
}

Future<void> _signInWithGoogle(BuildContext context, Accounts accounts) async {
  if (!await _agree(context) || !context.mounted) return;
  try {
    final scorer = await accounts.signIn();
    if (scorer != null && context.mounted) showMessage(context, 'Signed in as ${scorer.name}');
  } on AccountsException catch (e) {
    if (context.mounted) showMessage(context, e.message, isError: true);
  }
}

Future<void> _linkNumber(BuildContext context) async {
  final linked = await showPhoneLinkSheet(context);
  if (linked && context.mounted) showMessage(context, 'Number confirmed.');
}

/// Reminders before a match and alerts during one, each switch saying when
/// the phone will buzz.
class AlertsScreen extends StatelessWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Reminders and alerts')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            const NewsSwitch(),
            const SizedBox(height: 12),
            const SectionLabel('Before a match'),
            const SizedBox(height: 8),
            const ReminderSettingsPanel(),
            const SizedBox(height: 12),
            const SectionLabel('During matches'),
            const PushSettingsPanel(),
            const SizedBox(height: 10),
            Text(
              'Tap the bell on any live match to follow it.',
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      );
}

/// The signed-in scorer's number, Google link and sign out.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  Future<void> _linkGoogle(BuildContext context, WidgetRef ref) async {
    try {
      final linked = await ref.read(accountsProvider).linkGoogle();
      if (linked != null && context.mounted) showMessage(context, 'Google account linked.');
    } on AccountsException catch (e) {
      if (context.mounted) showMessage(context, e.message, isError: true);
    }
  }

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('Your matches stay on this phone. New ones will not be shared until you sign in again.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.wicket, minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (sure != true || !context.mounted) return;
    try {
      // First, while Firestore still knows whose it is: this phone stops
      // getting the account's notifications.
      await ref.read(pushRegistrationProvider).forget();
      await ref.read(accountsProvider).signOut();
      if (!context.mounted) return;
      showMessage(context, 'Signed out. New matches stay on this phone.');
      Navigator.of(context).pop();
    } on Object catch (e) {
      if (context.mounted) showMessage(context, 'Could not sign out: $e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsProvider);
    final scorer = ref.watch(scorerProvider).value ?? accounts.current;
    final byNumber = ref.watch(playerDirectoryProvider) != null;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final phone = scorer?.phone;
    // A number just confirmed here makes the player profile at once.
    if (byNumber && phone != null && !(scorer?.needsName ?? true)) ref.watch(myProfileProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('My account')),
      body: scorer == null
          ? const Center(child: Text('Signed out.'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                _Group(
                  rows: [
                    if (byNumber)
                      phone == null
                          ? _Row(
                              icon: Icons.phone_iphone_rounded,
                              title: 'Add your mobile number',
                              subtitle: 'Claim your player profile and career stats',
                              onTap: () => _linkNumber(context),
                            )
                          : _Row(
                              icon: Icons.phone_iphone_rounded,
                              title: 'Mobile number',
                              subtitle: '${maskPhone(phone)} · only you see it',
                              trailing: TextButton(onPressed: () => _linkNumber(context), child: const Text('Change')),
                            ),
                    if (byNumber && phone != null && scorer.needsName)
                      _Row(
                        icon: Icons.badge_outlined,
                        title: 'Add your name',
                        subtitle: 'Your player profile is made once you have one',
                        onTap: () => showPhoneLinkSheet(context, nameOnly: true),
                      ),
                    if (scorer.hasGoogle)
                      const _Row(
                        icon: Icons.link_rounded,
                        title: 'Google',
                        subtitle: 'Connected: sign in on any phone with it',
                      )
                    else
                      _Row(
                        icon: Icons.link_rounded,
                        title: 'Link a Google account',
                        subtitle: 'Then Google sign-in opens this same account on any phone',
                        onTap: () => _linkGoogle(context, ref),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  "While you're signed in, the matches, teams and tournaments you make can be seen by anyone. "
                  'Your number is never shown.',
                  style: TextStyle(color: muted),
                ),
                const SizedBox(height: 16),
                _Group(
                  rows: [
                    _Row(
                      icon: Icons.logout_rounded,
                      title: 'Sign out',
                      subtitle: 'Your matches stay on this phone',
                      color: AppColors.wicket,
                      trailing: const SizedBox.shrink(),
                      onTap: () => _signOut(context, ref),
                    ),
                    if (ref.watch(accountDeletionProvider) != null)
                      _Row(
                        icon: Icons.delete_forever_rounded,
                        title: 'Delete my account',
                        subtitle: 'Remove your account and what you shared',
                        color: AppColors.wicket,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => const DeleteAccountScreen()),
                        ),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}

/// Deletes the signed-in account, after saying plainly what goes and what
/// stays and asking the player to type DELETE.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  /// What the player types to confirm.
  static const word = 'DELETE';

  @override
  ConsumerState<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _confirm = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _confirm.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      // Photos first, while the account can still prove it is theirs.
      await ref.read(photoStoreProvider)?.removeAllMine();
      // This phone stops getting the account's notifications.
      await ref.read(pushRegistrationProvider).forget();
      await ref.read(accountDeletionProvider)!.deleteMyAccount();
      await ref.read(accountsProvider).signOut();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      final message = switch (e) {
        AccountDeletionException(:final message) => message,
        PhotoException(:final message) => message,
        _ => 'Could not delete the account: $e',
      };
      showMessage(context, message, isError: true);
      return;
    }
    navigator.popUntil((route) => route.isFirst);
    messenger.showSnackBar(
      const SnackBar(content: Text('Your account is deleted. The matches on this phone stay here.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final ready = _confirm.text.trim().toUpperCase() == DeleteAccountScreen.word && !_busy;
    Widget point(IconData icon, String words, {Color? color}) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 10),
              Expanded(child: Text(words, style: text.bodyMedium)),
            ],
          ),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Delete my account')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          const SectionLabel('This is removed for good'),
          const SizedBox(height: 10),
          point(Icons.close_rounded, 'Your sign-in, your player profile and its photo, and your mobile number',
              color: AppColors.wicket),
          point(Icons.close_rounded, 'The teams, grounds and places you shared, with their logos and photos',
              color: AppColors.wicket),
          point(Icons.close_rounded, 'Your scorer and umpire listings, scheduled matches and alerts', color: AppColors.wicket),
          const SizedBox(height: 8),
          const SectionLabel('This stays'),
          const SizedBox(height: 10),
          point(Icons.check_rounded,
              'The matches and tournaments you scored stay public for the players in them, but say "A scorer" '
              'instead of your name',
              color: AppColors.neonDeep),
          point(Icons.check_rounded, 'Everything on this phone: you can still score here without an account',
              color: AppColors.neonDeep),
          const SizedBox(height: 12),
          Text('Type ${DeleteAccountScreen.word} to confirm.', style: text.titleSmall),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('delete-confirm'),
            controller: _confirm,
            textCapitalization: TextCapitalization.characters,
            decoration: fieldDecoration(context, DeleteAccountScreen.word),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.wicket, foregroundColor: Colors.white),
            onPressed: ready ? _delete : null,
            child: Text(_busy ? 'Deleting…' : 'Delete my account forever'),
          ),
        ),
      ),
    );
  }
}

/// The privacy promise, and where the full policy is.
Future<void> _showPrivacy(BuildContext context, {required bool cloud}) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => SheetBody(
        title: 'Privacy',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(cloud ? cloudPrivacyPromise : privacyPromise, style: Theme.of(context).textTheme.bodyLarge),
            const SizedBox(height: 12),
            SelectableText(
              'Full policy: $privacyPolicyAddress',
              style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );

/// The promise in a build without sign-in.
const privacyPromise = 'Your matches stay on this phone. No account, no internet, nothing '
    'collected. Sharing sends only what you see, to the app you pick.';

/// The promise in a build with sign-in.
const cloudPrivacyPromise = 'Your matches stay on this phone unless you sign in. Signed in, the '
    'new matches you score and the teams you save are public. No ads, no tracking.';

/// Light, dark, or the same as the phone, from the bottom of the screen.
Future<void> showThemeSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => const SheetBody(title: 'Light or dark screen', child: _ThemePicker()),
    );

class _ThemePicker extends ConsumerWidget {
  const _ThemePicker();

  static const _options = [
    (ThemeMode.system, Icons.brightness_auto_rounded, 'Same as phone'),
    (ThemeMode.light, Icons.light_mode_rounded, 'Light'),
    (ThemeMode.dark, Icons.dark_mode_rounded, 'Dark'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    return Row(
      children: [
        for (final (i, (value, icon, label)) in _options.indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: _ThemeOption(
              icon: icon,
              label: label,
              preview: value,
              selected: mode == value,
              onTap: () => ref.read(themeModeProvider.notifier).select(value),
            ),
          ),
        ],
      ],
    );
  }
}

/// Opens the share sheet with a problem report. Reads everything it needs
/// before the first await.
Future<void> _reportProblem(BuildContext context, WidgetRef ref) async {
  final errors = ref.read(errorLogProvider).entries;
  final files = ref.read(deviceFilesProvider);
  final report = problemReport(
    errors: errors,
    version: appVersionLabel,
    platform: '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
    now: DateTime.now(),
  );
  try {
    await files.shareText(report, subject: 'BNP Scorer problem report');
  } on Object catch (e) {
    if (context.mounted) showMessage(context, 'Could not open sharing: $e', isError: true);
  }
}

/// A tiny drawing of the app in that theme, so the choice is obvious.
class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.icon,
    required this.label,
    required this.preview,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final ThemeMode preview;
  final bool selected;
  final VoidCallback onTap;

  static final _light = AppTheme.light().colorScheme;
  static final _dark = AppTheme.dark().colorScheme;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget swatch(ColorScheme s) => Expanded(
      child: Container(
        color: s.surface,
        padding: const EdgeInsets.all(5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 12,
              decoration: BoxDecoration(gradient: AppColors.heroGradient, borderRadius: BorderRadius.circular(4)),
            ),
            const SizedBox(height: 4),
            Container(
              height: 7,
              width: 22,
              decoration: BoxDecoration(color: AppColors.neon, borderRadius: BorderRadius.circular(4)),
            ),
            const SizedBox(height: 4),
            Container(
              height: 7,
              decoration: BoxDecoration(color: s.surfaceContainerHigh, borderRadius: BorderRadius.circular(4)),
            ),
          ],
        ),
      ),
    );
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? scheme.primary : scheme.outlineVariant, width: selected ? 2 : 1),
          boxShadow: selected ? AppColors.glow(scheme.primary, strength: 0.18, blur: 16) : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      height: 54,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (preview != ThemeMode.dark) swatch(_light),
                          if (preview != ThemeMode.light) swatch(_dark),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, size: 16, color: selected ? scheme.primary : scheme.onSurfaceVariant),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                            color: selected ? scheme.primary : scheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
