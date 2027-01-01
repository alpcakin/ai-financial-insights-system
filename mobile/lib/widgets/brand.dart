import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'impact.dart';

/// The app's mark: the impact bars, as on the launcher icon.
class BrandMark extends StatelessWidget {
  final double size;

  const BrandMark({super.key, this.size = 26});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(size * 0.22)),
        child: ImpactBars(4, height: size * 0.48, color: c.onAccent),
      ),
    );
  }
}

class Wordmark extends StatelessWidget {
  const Wordmark({super.key});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const BrandMark(),
          const SizedBox(width: 10),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('Financial Insights', style: context.text.titleLarge),
            ),
          ),
        ],
      );
}
