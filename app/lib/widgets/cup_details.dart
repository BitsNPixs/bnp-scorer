import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/cloud_teams.dart';
import '../data/photo_store.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../ui/feedback.dart';
import '../ui/inputs.dart';
import 'scoring_sheets.dart';
import 'surface_panel.dart';

/// A cup's logo, or the trophy when it has none (or it is not ours to load).
class CupLogo extends StatelessWidget {
  const CupLogo({super.key, required this.logoUrl, this.size = 48, this.won = false});

  final String? logoUrl;
  final double size;

  /// Gold trophy once a champion is crowned.
  final bool won;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size / 3);
    final trophy = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: radius,
        border: Border.all(color: AppColors.neon.withValues(alpha: 0.3)),
      ),
      child: Icon(Icons.emoji_events_rounded, size: size * 0.5, color: won ? AppColors.four : AppColors.neon),
    );
    final logo = trustedPhoto(logoUrl);
    if (logo == null) return trophy;
    return ClipRRect(
      borderRadius: radius,
      child: Image.network(
        logo,
        width: size,
        height: size,
        fit: BoxFit.cover,
        frameBuilder: (_, child, frame, _) => frame == null ? trophy : child,
        errorBuilder: (_, _, _) => trophy,
      ),
    );
  }
}

/// The town, ball and logo of a cup, on New tournament and on its details
/// page. The logo is uploaded at once, through the photos Worker's logo
/// route (the same one team logos use, keyed by the cup's id); the cup
/// keeps the address when the organiser saves.
class CupLookFields extends ConsumerStatefulWidget {
  const CupLookFields({
    super.key,
    required this.cupId,
    required this.city,
    required this.ballType,
    required this.onBallType,
    required this.logoUrl,
    required this.onLogo,
  });

  final String cupId;
  final TextEditingController city;
  final BallType? ballType;
  final ValueChanged<BallType?> onBallType;
  final String? logoUrl;
  final ValueChanged<String?> onLogo;

  @override
  ConsumerState<CupLookFields> createState() => _CupLookFieldsState();
}

class _CupLookFieldsState extends ConsumerState<CupLookFields> {
  bool _busy = false;

  Future<void> _setLogo({required bool remove}) async {
    final store = ref.read(photoStoreProvider)!;
    final bytes = remove ? null : await ref.read(devicePhotosProvider).pickPhoto();
    if ((!remove && bytes == null) || !mounted) return;
    setState(() => _busy = true);
    try {
      final url = remove ? null : await store.uploadTeamLogo(widget.cupId, bytes!);
      if (remove) await store.removeTeamLogo(widget.cupId);
      if (mounted) widget.onLogo(url);
    } on PhotoException catch (e) {
      if (mounted) showMessage(context, e.message, isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canLogo = ref.watch(photoStoreProvider) != null && ref.watch(accountsProvider).current != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: const ValueKey('cup-city'),
          controller: widget.city,
          textCapitalization: TextCapitalization.words,
          inputFormatters: [LengthLimitingTextInputFormatter(maxCityLength)],
          decoration: fieldDecoration(context, 'Town or city (optional)', icon: Icons.location_city_rounded),
        ),
        const SizedBox(height: 12),
        const SectionLabel('Ball'),
        const SizedBox(height: 8),
        OptionChips<BallType>(
          options: BallType.values,
          labelOf: (b) => b.label,
          selected: widget.ballType,
          color: Theme.of(context).colorScheme.primary,
          // Tapping the chosen ball again clears it: the ball is optional.
          onSelected: (b) => widget.onBallType(b == widget.ballType ? null : b),
        ),
        if (canLogo) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              CupLogo(logoUrl: widget.logoUrl, size: 48),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(
                  spacing: 4,
                  children: [
                    TextButton.icon(
                      onPressed: _busy ? null : () => _setLogo(remove: false),
                      icon: const Icon(Icons.image_rounded, size: 18),
                      label: Text(widget.logoUrl == null ? 'Add logo' : 'Change logo'),
                    ),
                    if (widget.logoUrl != null)
                      TextButton(
                        onPressed: _busy ? null : () => _setLogo(remove: true),
                        child: const Text('Remove logo'),
                      ),
                  ],
                ),
              ),
              if (_busy) const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
        ],
      ],
    );
  }
}
