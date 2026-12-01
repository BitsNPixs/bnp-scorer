import 'dart:async';

import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/cloud_matches.dart';
import '../data/match_handover.dart';
import '../data/match_record.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/format.dart';
import '../ui/inputs.dart';
import 'scoring_sheets.dart';

/// "Lions 87/4 (11.2 ov) v Tigers", or the two teams before a ball.
String handoverMatchLine(MatchRecord record) {
  final state = ScoringEngine.replay(record.setup, record.events);
  final innings = state.innings.lastOrNull;
  // Before a ball is bowled, a score says nothing.
  return innings == null || (innings.legalBalls == 0 && innings.runs == 0)
      ? '${record.setup.teamA.name} v ${record.setup.teamB.name}'
      : scoreVersus(record.setup, innings);
}

/// What the scorer sends the next scorer.
String handoverMessage(MatchRecord record, String code) =>
    'Take over scoring ${record.setup.teamA.name} v ${record.setup.teamB.name} in BNP Scorer: '
    'tap + › Take over a match, and enter ${handoverCodeText(code)}. It works for '
    '${handoverFor.inMinutes} minutes.';

/// Offers this phone's live match to another scorer with a code, and waits.
/// The scorer's name once someone took it (this phone's copy is then marked
/// handed over); null when the scorer backed out.
Future<String?> showHandOverSheet(BuildContext context, MatchRecord record) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _HandOverSheet(record: record),
    );

class _HandOverSheet extends ConsumerStatefulWidget {
  const _HandOverSheet({required this.record});

  final MatchRecord record;

  @override
  ConsumerState<_HandOverSheet> createState() => _HandOverSheetState();
}

class _HandOverSheetState extends ConsumerState<_HandOverSheet> {
  Handover? _handover;
  MatchHandovers? _handovers;
  String? _problem;
  StreamSubscription<PublishedMatch?>? _watching;
  bool _taken = false;

  @override
  void initState() {
    super.initState();
    _offer();
  }

  Future<void> _offer() async {
    final me = ref.read(accountsProvider).current;
    final cloud = ref.read(cloudMatchesProvider);
    final handovers = _handovers = ref.read(matchHandoversProvider);
    if (me == null || cloud == null || handovers == null || widget.record.publishedBy != me.uid) {
      setState(() => _problem = 'Only a match you publish while signed in can be handed over.');
      return;
    }
    try {
      // Every ball on this phone reaches the cloud first: the next scorer
      // carries on from what the cloud has.
      await cloud.publish(widget.record, me);
      final handover = await handovers.offer(widget.record, me);
      if (!mounted) {
        handovers.cancel(handover.code).ignore();
        return;
      }
      setState(() => _handover = handover);
      _watching = cloud.watch(widget.record.id).listen((match) {
        if (match != null && match.ownerUid != me.uid) _onTaken(match.ownerName);
      }, onError: (Object _) {});
    } on Object {
      if (mounted) setState(() => _problem = 'Could not reach BNP Scorer. Check your connection and try again.');
    }
  }

  Future<void> _onTaken(String scorer) async {
    if (_taken) return;
    _taken = true;
    // Not awaited: this runs inside that stream's own listener.
    _watching?.cancel().ignore();
    await ref.read(matchRepositoryProvider).save(widget.record.handedOver(scorer));
    if (mounted) Navigator.of(context).pop(scorer);
  }

  @override
  void dispose() {
    _watching?.cancel();
    final handover = _handover;
    // Nobody took it: the code goes, so it cannot be used later.
    if (handover != null && !_taken) _handovers?.cancel(handover.code).ignore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final handover = _handover;
    return SheetBody(
      title: 'Hand over scoring',
      subtitle: handoverMatchLine(widget.record),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_problem != null)
            Text(_problem!, style: TextStyle(color: Theme.of(context).colorScheme.error))
          else if (handover == null)
            const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
          else ...[
            Text(
              'On the other phone, signed in: tap +, then Take over a match, and enter this code. '
              'It works for ${handoverFor.inMinutes} minutes.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(gradient: AppColors.heroGradient, borderRadius: BorderRadius.circular(16)),
              child: Text(
                handoverCodeText(handover.code),
                key: const ValueKey('handover-code'),
                textAlign: TextAlign.center,
                style: scoreStyle(40, color: AppColors.neon, weight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => ref
                  .read(deviceFilesProvider)
                  .shareText(handoverMessage(widget.record, handover.code), subject: 'Take over scoring'),
              icon: const Icon(Icons.share_rounded),
              label: const Text('Send the code'),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Waiting for them to take over. Keep this open.', style: TextStyle(color: muted)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Once they do, this phone stops scoring and follows the match.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
          const SizedBox(height: 12),
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        ],
      ),
    );
  }
}

/// Takes over a match another scorer offered, by its code. The match's id
/// once this phone scores it; null when backed out.
Future<String?> showTakeOverSheet(BuildContext context) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => const _TakeOverSheet(),
    );

class _TakeOverSheet extends ConsumerStatefulWidget {
  const _TakeOverSheet();

  @override
  ConsumerState<_TakeOverSheet> createState() => _TakeOverSheetState();
}

class _TakeOverSheetState extends ConsumerState<_TakeOverSheet> {
  final _code = TextEditingController();
  ({Handover handover, PublishedMatch match})? _found;
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    final code = normalizeHandoverCode(_code.text);
    if (code == null) {
      setState(() => _problem = 'A code has 8 letters and numbers, like ABCD-EFGH.');
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final found = await ref.read(matchHandoversProvider)!.look(code);
      if (mounted) setState(() => _found = found);
    } on HandoverException catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } on Object {
      if (mounted) setState(() => _problem = 'Could not reach BNP Scorer. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _take() async {
    final found = _found!;
    final me = ref.read(accountsProvider).current!;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final match = await ref.read(matchHandoversProvider)!.take(found.handover, me);
      final record = match.record;
      // This phone's copy from now on, published under this scorer.
      await ref.read(matchRepositoryProvider).save(MatchRecord(
            setup: record.setup,
            events: record.events,
            createdAt: record.createdAt,
            updatedAt: DateTime.now(),
            publishedBy: me.uid,
          ));
      ref.invalidate(matchListProvider);
      if (mounted) Navigator.of(context).pop(record.id);
    } on HandoverException catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } on Object {
      if (mounted) setState(() => _problem = 'Could not take it over. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = ref.watch(accountsProvider).current != null;
    final found = _found;
    final error = Theme.of(context).colorScheme.error;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SheetBody(
        title: 'Take over a match',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!signedIn)
              Text('Sign in from Settings first: the match is scored under your name.', style: TextStyle(color: error))
            else if (found == null) ...[
              Text('Ask the scorer for the code on their phone.', style: TextStyle(color: muted)),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('takeover-code'),
                controller: _code,
                autofocus: true,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [LengthLimitingTextInputFormatter(handoverCodeLength + 1)],
                style: scoreStyle(24, weight: FontWeight.w700),
                decoration: fieldDecoration(context, 'ABCD-EFGH', icon: Icons.key_rounded),
                onSubmitted: (_) => _look(),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _busy ? null : _look,
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                child: const Text('Find the match'),
              ),
            ] else ...[
              Text(
                handoverMatchLine(found.match.record),
                key: const ValueKey('takeover-match'),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text('Scored so far by ${found.handover.fromName}', style: TextStyle(color: muted)),
              const SizedBox(height: 10),
              Text(
                'You carry on from the last ball. Their phone stops scoring and follows the match.',
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _busy ? null : _take,
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                child: const Text('Take over scoring'),
              ),
            ],
            if (_problem != null) ...[
              const SizedBox(height: 10),
              Text(_problem!, style: TextStyle(color: error)),
            ],
          ],
        ),
      ),
    );
  }
}
