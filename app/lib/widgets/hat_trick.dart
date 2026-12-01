import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// What a hat-trick is called on a pill: "6-6-6" for a batter, since on a
/// scorecard "hat-trick" alone reads as three wickets (owner's call,
/// 2026-12-01), and "HAT-TRICK" for a bowler.
String hatTrickPillText(HatTrickKind kind) => kind == HatTrickKind.sixes ? '6-6-6' : 'HAT-TRICK';

/// A small pill beside a player's name marking a hat-trick: purple like a
/// six for three sixes, gold for three wickets.
class HatTrickPill extends StatelessWidget {
  const HatTrickPill(this.kind, {super.key});

  final HatTrickKind kind;

  @override
  Widget build(BuildContext context) {
    final sixes = kind == HatTrickKind.sixes;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: sixes ? AppColors.six : AppColors.gold,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        hatTrickPillText(kind),
        maxLines: 1,
        style: scoreStyle(11, color: sixes ? Colors.white : AppColors.night),
      ),
    );
  }
}

/// [name] followed by a pill for each kind of hat-trick in [kinds], as one
/// piece of text so a long name still wraps.
Text nameWithHatTricks(String name, Iterable<HatTrickKind> kinds, {TextStyle? style}) => Text.rich(
      TextSpan(
        children: [
          TextSpan(text: name),
          for (final kind in kinds) ...[
            const TextSpan(text: ' '),
            WidgetSpan(alignment: PlaceholderAlignment.middle, child: HatTrickPill(kind)),
          ],
        ],
      ),
      style: style,
    );

/// The kinds of hat-trick each player made in [innings].
Map<String, Set<HatTrickKind>> hatTrickKindsByPlayer(InningsState innings) {
  final kinds = <String, Set<HatTrickKind>>{};
  for (final h in hatTricksOf(innings)) {
    kinds.putIfAbsent(h.playerId, () => {}).add(h.kind);
  }
  return kinds;
}
