import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/grounds.dart';
import '../state/providers.dart';

/// How long typing must pause before asking the cloud.
const _pause = Duration(milliseconds: 400);

/// Registered grounds matching what is typed in a ground field, as chips to
/// tap. Nothing without the cloud, for fewer than two letters, or when
/// nothing matches, so a ground typed by hand works as before.
class GroundSuggestions extends ConsumerStatefulWidget {
  const GroundSuggestions({super.key, required this.query, required this.onPick});

  final String query;
  final ValueChanged<Ground> onPick;

  @override
  ConsumerState<GroundSuggestions> createState() => _GroundSuggestionsState();
}

class _GroundSuggestionsState extends ConsumerState<GroundSuggestions> {
  Timer? _timer;
  late String _asked = widget.query.trim();

  @override
  void didUpdateWidget(GroundSuggestions old) {
    super.didUpdateWidget(old);
    final query = widget.query.trim();
    if (query == _asked) return;
    _timer?.cancel();
    _timer = Timer(_pause, () {
      if (mounted) setState(() => _asked = query);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(cloudGroundsProvider) == null || _asked.length < 2) return const SizedBox.shrink();
    final found = ref.watch(groundSearchProvider(_asked)).value ?? const <Ground>[];
    if (found.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final ground in found.take(3))
            ActionChip(
              avatar: const Icon(Icons.stadium_rounded, size: 18),
              label: Text('${ground.name} · ${ground.town}', maxLines: 1, overflow: TextOverflow.ellipsis),
              onPressed: () => widget.onPick(ground),
            ),
        ],
      ),
    );
  }
}
