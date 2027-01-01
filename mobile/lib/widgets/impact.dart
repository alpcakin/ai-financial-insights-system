import 'dart:math';

import 'package:flutter/material.dart';

import '../core/money.dart';
import '../core/severity.dart';
import '../core/theme.dart';

/// How important something is, as four rising bars. The bars carry no color of their
/// own: important is not the same as bad, and the direction is shown apart.
class ImpactBars extends StatelessWidget {
  final int level;
  final double height;
  final Color? color;

  const ImpactBars(this.level, {super.key, this.height = 13, this.color});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      label: '${severityLabel(level)} impact',
      child: CustomPaint(
        size: Size(height * 1.3, height),
        painter: _BarsPainter(level, color ?? c.ink, Color.lerp(c.paper, c.outline, 0.45)!),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  final int level;
  final Color on;
  final Color off;

  _BarsPainter(this.level, this.on, this.off);

  @override
  void paint(Canvas canvas, Size size) {
    final gap = size.width * 0.1;
    final width = (size.width - gap * 3) / 4;
    for (var i = 0; i < 4; i++) {
      final height = size.height * (0.34 + 0.22 * i);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * (width + gap), size.height - height, width, height),
          Radius.circular(width * 0.2),
        ),
        Paint()..color = i < level ? on : off,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => old.level != level || old.on != on || old.off != off;
}

/// Up, down, or a dash for no clear direction. The shape says it without the color.
class DirectionMark extends StatelessWidget {
  final int direction;
  final double size;
  final Color? color;

  const DirectionMark(this.direction, {super.key, this.size = 9, this.color});

  /// From the analysis words "positive", "negative" and "neutral".
  DirectionMark.of(String? word, {super.key, this.size = 9, this.color}) : direction = directionOf(word);

  static int directionOf(String? word) => switch (word?.toLowerCase()) {
        'positive' => 1,
        'negative' => -1,
        _ => 0,
      };

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: _DirectionPainter(direction, color ?? context.colors.direction(direction)),
      );
}

class _DirectionPainter extends CustomPainter {
  final int direction;
  final Color color;

  _DirectionPainter(this.direction, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path();
    if (direction == 0) {
      path.addRect(Rect.fromLTWH(0, h * 0.38, w, max(1.5, h * 0.24)));
    } else {
      final up = direction > 0;
      path
        ..moveTo(0, up ? h * 0.92 : h * 0.08)
        ..lineTo(w, up ? h * 0.92 : h * 0.08)
        ..lineTo(w / 2, up ? h * 0.08 : h * 0.92)
        ..close();
    }
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_DirectionPainter old) => old.direction != direction || old.color != color;
}

/// A percentage move with its arrow.
class ChangeText extends StatelessWidget {
  final double? pct;
  final TextStyle? style;

  const ChangeText(this.pct, {super.key, this.style});

  @override
  Widget build(BuildContext context) {
    final color = context.colors.direction(pct);
    final text = (style ?? context.text.labelMedium ?? const TextStyle()).copyWith(color: color);
    if (pct == null) return Text('No price', style: text);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DirectionMark(pct!.sign.toInt(), color: color, size: (text.fontSize ?? 13) * 0.65),
        const SizedBox(width: 4),
        Text(formatPct(pct!), style: text),
      ],
    );
  }
}

/// A story's effect on one asset: symbol, direction and level.
class AssetImpactTag extends StatelessWidget {
  final String symbol;
  final String impact;
  final int severity;

  const AssetImpactTag({super.key, required this.symbol, required this.impact, required this.severity});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      label: '$symbol: $impact, ${severityLabel(severity)} impact',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(color: c.wash, borderRadius: BorderRadius.circular(6)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                symbol,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 6),
            DirectionMark.of(impact),
            const SizedBox(width: 5),
            Text(severityLabel(severity), style: context.text.labelMedium),
          ],
        ),
      ),
    );
  }
}
