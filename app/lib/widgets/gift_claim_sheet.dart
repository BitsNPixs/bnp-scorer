import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/gift_claims.dart';
import '../data/hall_of_fame.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/inputs.dart';
import 'hall_of_fame.dart';
import 'phone_link_sheet.dart';
import 'scoring_sheets.dart';

/// Claim your gift: the winner's name, how to reach them and where to send
/// it. The number is the confirmed one on their account, shown, never typed.
/// True once the claim was sent.
Future<bool> showGiftClaimSheet(BuildContext context, HallEntry entry, {required String name}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _GiftClaimSheet(entry: entry, name: name),
    ) ??
    false;

class _GiftClaimSheet extends ConsumerStatefulWidget {
  const _GiftClaimSheet({required this.entry, required this.name});

  final HallEntry entry;
  final String name;

  @override
  ConsumerState<_GiftClaimSheet> createState() => _GiftClaimSheetState();
}

class _GiftClaimSheetState extends ConsumerState<_GiftClaimSheet> {
  late final _name = TextEditingController(text: widget.name);
  final _line1 = TextEditingController();
  final _line2 = TextEditingController();
  final _town = TextEditingController();
  final _pin = TextEditingController();
  final _state = TextEditingController();
  ReachBy _reach = ReachBy.whatsapp;
  String? _problem;
  bool _sending = false;

  @override
  void dispose() {
    for (final c in [_name, _line1, _line2, _town, _pin, _state]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _send() async {
    final problem = _name.text.trim().isEmpty
        ? 'Add your name.'
        : GiftAddress.problem(line1: _line1.text, town: _town.text, pin: _pin.text);
    if (problem != null) {
      setState(() => _problem = problem);
      return;
    }
    final claims = ref.read(giftClaimsProvider);
    if (claims == null) {
      setState(() => _problem = 'Claiming needs the internet version of the app.');
      return;
    }
    setState(() {
      _problem = null;
      _sending = true;
    });
    String? optional(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    try {
      await claims.claim(
        awardId: widget.entry.awardId,
        name: _name.text.trim(),
        reach: _reach,
        address: GiftAddress(
          line1: _line1.text.trim(),
          line2: optional(_line2),
          town: _town.text.trim(),
          pin: _pin.text.trim(),
          state: optional(_state),
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } on GiftClaimException catch (e) {
      if (mounted) {
        setState(() {
          _problem = e.message;
          _sending = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final phone = ref.watch(scorerProvider).value?.phone;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    Widget field(String label, TextEditingController c,
            {TextInputType? type, int? max, List<TextInputFormatter>? formatters, String? hint}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            controller: c,
            keyboardType: type,
            maxLength: max,
            inputFormatters: formatters,
            textCapitalization: type == null ? TextCapitalization.words : TextCapitalization.none,
            // A label, not a hint: on a delivery address it must stay once typed.
            decoration: fieldDecoration(context, '').copyWith(labelText: label, hintText: hint, counterText: ''),
          ),
        );
    return SheetBody(
      title: widget.entry.gift.trim().isEmpty ? 'Claim your gift' : 'Claim ${widget.entry.gift.trim()}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('BNP Scorer will contact you to send it.', style: TextStyle(color: muted)),
          const SizedBox(height: 14),
          field('Your name', _name, max: 60),
          if (phone == null) ...[
            Text(
              'Confirm your mobile number first, so BNP can reach you.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: () => showPhoneLinkSheet(context), child: const Text('Confirm my number')),
          ] else
            InputDecorator(
              decoration: fieldDecoration(context, '').copyWith(labelText: 'Your mobile number'),
              child: Row(
                children: [
                  Expanded(child: Text(phone, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  const Icon(Icons.verified_rounded, size: 18, color: AppColors.neon),
                ],
              ),
            ),
          const SizedBox(height: 14),
          Text('How should we reach you?', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          OptionChips<ReachBy>(
            options: ReachBy.values,
            labelOf: (r) => r.label,
            selected: _reach,
            color: Theme.of(context).colorScheme.primary,
            onSelected: (r) => setState(() => _reach = r),
          ),
          const SizedBox(height: 14),
          Text('Where to send it', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          field('House and street', _line1, max: 120),
          field('Area or landmark (optional)', _line2, max: 120),
          field('Town or city', _town, max: 60),
          field(
            'PIN code',
            _pin,
            type: TextInputType.number,
            max: 6,
            formatters: [FilteringTextInputFormatter.digitsOnly],
            hint: 'Six digits',
          ),
          field('State (optional)', _state, max: 40),
          Text(
            'Only BNP\'s admins see these details, and only to send your gift. They are deleted once it is sent.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted),
          ),
          if (_problem != null) ...[
            const SizedBox(height: 10),
            Text(_problem!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 14),
          FilledButton(
            onPressed: phone == null || _sending ? null : _send,
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            child: _sending
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Send claim'),
          ),
        ],
      ),
    );
  }
}

/// The winner's own card on their profile: what they won and Claim your
/// gift; once claimed, that BNP will be in touch; once sent, that it is on
/// its way. Shown only to the player who owns the profile.
class WinsCard extends ConsumerWidget {
  const WinsCard({super.key, required this.playerId, required this.name});

  final String playerId;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wins = ref.watch(playerWinsProvider(playerId)).value ?? const [];
    if (wins.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        for (final win in wins)
          Container(
            key: ValueKey('win:${win.awardId}'),
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const LinearGradient(colors: [Color(0xFF3A2E08), Color(0xFF191407)]),
              border: Border.all(color: AppColors.gold, width: 1.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  win.giftSent ? 'ON ITS WAY' : 'YOU WON!',
                  style: AppFonts.display(
                    const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic, color: AppColors.gold, height: 1),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${win.gift.trim().isEmpty ? 'A gift' : _capital(win.gift.trim())} from BNP Scorer, for your '
                  '${winTitle(win.kind)} (${hallWhere(win)}).',
                  style: text.bodyMedium?.copyWith(color: Colors.white),
                ),
                const SizedBox(height: 12),
                if (win.giftSent)
                  Text('BNP has sent your gift. Enjoy it!', style: text.bodySmall?.copyWith(color: Colors.white70))
                else if (win.claimed) ...[
                  Text('Claimed: BNP will be in touch.', style: text.bodySmall?.copyWith(color: Colors.white70)),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: AppColors.gold, side: const BorderSide(color: AppColors.gold)),
                    onPressed: () => _claim(context, win),
                    child: const Text('Change delivery details'),
                  ),
                ] else
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: AppColors.gold, foregroundColor: AppColors.night, minimumSize: const Size(0, 48)),
                    onPressed: () => _claim(context, win),
                    child: const Text('Claim your gift'),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _claim(BuildContext context, HallEntry win) async {
    if (await showGiftClaimSheet(context, win, name: name) && context.mounted) {
      showMessage(context, 'Claim sent. BNP will be in touch.');
    }
  }

  static String _capital(String s) => s[0].toUpperCase() + s.substring(1);
}
