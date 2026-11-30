import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/external_links.dart';
import '../data/grounds.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/format.dart';
import '../ui/inputs.dart';
import '../widgets/match_card.dart';
import '../widgets/scoring_sheets.dart';
import '../widgets/surface_panel.dart';
import 'ground_edit_screen.dart';
import 'grounds_screen.dart';
import 'scoring_screen.dart';
import 'watch_match_screen.dart';

/// Opens a ground's page.
Future<void> openGround(BuildContext context, Ground ground) => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => GroundPageScreen(ground: ground)),
    );

/// One ground: its photos, pitch and what is there, the matches really
/// played on it, a WhatsApp button when its owner chose to show one, and a
/// way to report it. Its owner can change or remove it.
class GroundPageScreen extends ConsumerWidget {
  const GroundPageScreen({super.key, required this.ground});

  /// The ground as it was found; a fresh copy replaces it once read.
  final Ground ground;

  Future<void> _whatsApp(BuildContext context, WidgetRef ref, Ground ground) async {
    final opened = await ref.read(externalLinksProvider).open(
          whatsAppLink(ground.whatsApp!, message: 'Hi, I found ${ground.name} on BNP Scorer. Is it free to book?'),
        );
    if (!opened && context.mounted) showMessage(context, 'Could not open WhatsApp.', isError: true);
  }

  Future<void> _share(BuildContext context, WidgetRef ref, Ground ground) async {
    try {
      await ref.read(deviceFilesProvider).shareText(groundShareText(ground), subject: ground.name);
    } on Object catch (e) {
      if (context.mounted) showMessage(context, 'Could not open sharing: $e', isError: true);
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Ground ground) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove ${ground.name}?'),
        content: const Text('Teams will no longer find it. Matches played there keep their scorecards.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.wicket, minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (sure != true || !context.mounted) return;
    final photos = ref.read(photoStoreProvider);
    try {
      await ref.read(cloudGroundsProvider)!.delete(ground.id);
    } on Object catch (e) {
      if (context.mounted) showMessage(context, 'Could not remove the ground: $e', isError: true);
      return;
    }
    for (var slot = 0; slot < ground.photoUrls.length; slot++) {
      // Best effort: a photo left behind is not shown anywhere.
      photos?.removeGroundPhoto(ground.id, slot).catchError((Object _) {});
    }
    if (!context.mounted) return;
    ref.invalidate(groundSearchProvider);
    showMessage(context, 'Removed ${ground.name}.');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final latest = ref.watch(groundProvider(ground.id));
    if (latest case AsyncData(value: null)) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('This ground has been removed.')));
    }
    final shown = latest.value ?? ground;
    final mine = ref.watch(accountsProvider).current?.uid == shown.ownerUid;
    final matches = ref.watch(groundMatchesProvider(shown.id));
    final played = matches.value?.matches ?? const [];
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final fee = shown.fee;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 220,
            foregroundColor: Colors.white,
            backgroundColor: AppColors.night,
            actions: [
              IconButton(
                tooltip: 'Share',
                icon: const Icon(Icons.share_rounded),
                onPressed: () => _share(context, ref, shown),
              ),
              if (mine) ...[
                IconButton(
                  tooltip: 'Change details',
                  icon: const Icon(Icons.edit_rounded),
                  onPressed: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => GroundEditScreen(ground: shown)),
                    );
                    ref.invalidate(groundProvider(shown.id));
                  },
                ),
                IconButton(
                  tooltip: 'Remove ground',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => _delete(context, ref, shown),
                ),
              ],
            ],
            flexibleSpace: FlexibleSpaceBar(
              titlePadding: const EdgeInsetsDirectional.only(start: 56, bottom: 14, end: 96),
              title: Text(
                shown.name.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: scoreStyle(20, color: Colors.white, weight: FontWeight.w800),
              ),
              background: Stack(
                fit: StackFit.expand,
                children: [
                  _Photos(urls: shown.photoUrls),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black38, Colors.transparent, Colors.black54],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            sliver: SliverList.list(
              children: [
                Text(
                  [shown.town, for (final p in shown.pitches) p.label, 'added by ${shown.ownerName}'].join(' · '),
                  style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
                if (shown.address case final address?) ...[
                  const SizedBox(height: 4),
                  SelectableText(address, style: text.bodyMedium),
                ],
                if (shown.whatsApp != null) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => _whatsApp(context, ref, shown),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.chat_rounded),
                    label: const Text('WhatsApp to book'),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: _Fact(value: '${played.length}', label: played.length == 1 ? 'match here' : 'matches here')),
                    if (fee != null) ...[
                      const SizedBox(width: 8),
                      // The score font has no ₹, so the sign goes with the label.
                      Expanded(child: _Fact(value: rupees(fee).replaceFirst('₹', ''), label: '₹ per match')),
                    ],
                  ],
                ),
                if (shown.facilities.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final f in shown.facilities)
                        Chip(label: Text(f.label), visualDensity: VisualDensity.compact),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                const SectionLabel('Played here'),
                const SizedBox(height: 8),
                if (matches.isLoading && played.isEmpty)
                  const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
                else if (played.isEmpty)
                  Text(
                    'No matches here yet. Pick this ground on New match and the match shows here.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  )
                else
                  for (final m in played.reversed) ...[
                    MatchCard(
                      summary: (record: m.record, state: m.state),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              m.onPhone ? ScoringScreen(matchId: m.record.id) : WatchMatchScreen(matchId: m.record.id),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                if (!mine) ...[
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton(
                      onPressed: () => showReportSheet(context, ref, kind: 'ground', targetId: shown.id),
                      child: const Text('Something wrong with this ground? Report it'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Up to three photos, side by side when there are more than one.
class _Photos extends StatelessWidget {
  const _Photos({required this.urls});

  final List<String> urls;

  @override
  Widget build(BuildContext context) {
    if (urls.length < 2) return GroundPhoto(url: urls.firstOrNull, height: 280);
    return PageView(children: [for (final u in urls) GroundPhoto(url: u, height: 280)]);
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => SurfacePanel(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: scoreStyle(24, color: Theme.of(context).colorScheme.primary, weight: FontWeight.w800)),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      );
}

/// The message Share sends: the ground, where it is, and its pitch.
String groundShareText(Ground ground) => [
      '🏟 ${ground.name}, ${ground.town}',
      if (ground.pitches.isNotEmpty) 'Pitch: ${[for (final p in ground.pitches) p.label].join(', ')}',
      if (ground.facilities.isNotEmpty) [for (final f in ground.facilities) f.label].join(' · '),
      ?ground.address,
      'Found on BNP Scorer',
    ].join('\n');

/// Why a ground's listing is wrong, in a player's words.
const reportReasons = ['Wrong details', 'Not a real place', 'Bad or rude photo', 'Something else'];

/// Asks what is wrong with a listing and sends it to us. Signed out, it asks
/// to sign in first.
Future<void> showReportSheet(
  BuildContext context,
  WidgetRef ref, {
  required String kind,
  required String targetId,
  List<String> reasons = reportReasons,
}) async {
  final scorer = ref.read(accountsProvider).current;
  final cloud = ref.read(cloudGroundsProvider);
  if (scorer == null || cloud == null) {
    showMessage(context, 'Sign in from Settings to report it.');
    return;
  }
  final sent = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => _ReportSheet(
      reasons: reasons,
      onSend: (reason) => cloud.report(kind: kind, targetId: targetId, reason: reason, from: scorer),
    ),
  );
  if (sent == true && context.mounted) showMessage(context, 'Thanks. We will look at it.');
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.reasons, required this.onSend});

  final List<String> reasons;
  final Future<void> Function(String reason) onSend;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  late String _reason = widget.reasons.first;
  final _more = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _more.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final more = _more.text.trim();
    try {
      await widget.onSend(more.isEmpty ? _reason : '$_reason: $more');
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showMessage(context, 'Could not send it: $e', isError: true);
      return;
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) => SheetBody(
        title: "What's wrong?",
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OptionChips<String>(
              options: widget.reasons,
              labelOf: (r) => r,
              selected: _reason,
              color: Theme.of(context).colorScheme.primary,
              onSelected: (r) => setState(() => _reason = r),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _more,
              maxLength: 300,
              maxLines: 3,
              minLines: 2,
              decoration: fieldDecoration(context, 'Tell us more (optional)'),
            ),
            const SizedBox(height: 8),
            FilledButton(onPressed: _sending ? null : _send, child: const Text('Send report')),
          ],
        ),
      );
}
