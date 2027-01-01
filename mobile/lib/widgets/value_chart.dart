import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/models/portfolio_models.dart';

/// The portfolio's closes as one line. Touching it or dragging along it picks a day,
/// which [onPick] gets; letting go gives null.
class ValueChart extends StatefulWidget {
  final List<PortfolioPoint> points;
  final ValueChanged<PortfolioPoint?> onPick;

  const ValueChart({super.key, required this.points, required this.onPick});

  @override
  State<ValueChart> createState() => _ValueChartState();
}

class _ValueChartState extends State<ValueChart> {
  int? _picked;

  void _pick(double x, double width) {
    final index = (x / width * (widget.points.length - 1)).round().clamp(0, widget.points.length - 1);
    if (index == _picked) return;
    setState(() => _picked = index);
    widget.onPick(widget.points[index]);
  }

  void _clear() {
    if (_picked == null) return;
    setState(() => _picked = null);
    widget.onPick(null);
  }

  @override
  void didUpdateWidget(ValueChart old) {
    super.didUpdateWidget(old);
    if (_picked != null && _picked! >= widget.points.length) _picked = null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final points = widget.points;
    return Column(
      children: [
        LayoutBuilder(
          builder: (context, box) => Semantics(
            label: 'Portfolio value over the last ${points.length} days',
            child: MouseRegion(
              onHover: (e) => _pick(e.localPosition.dx, box.maxWidth),
              onExit: (_) => _clear(),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _pick(d.localPosition.dx, box.maxWidth),
                onTapUp: (_) => _clear(),
                onHorizontalDragStart: (d) => _pick(d.localPosition.dx, box.maxWidth),
                onHorizontalDragUpdate: (d) => _pick(d.localPosition.dx, box.maxWidth),
                onHorizontalDragEnd: (_) => _clear(),
                onHorizontalDragCancel: _clear,
                child: CustomPaint(
                  size: Size(box.maxWidth, 104),
                  painter: _ChartPainter([for (final p in points) p.value], _picked, c.accent, c.rule, c.paper),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(formatDay(points.first.date), style: context.text.labelSmall),
            Text(formatDay(points.last.date), style: context.text.labelSmall),
          ],
        ),
      ],
    );
  }
}

class _ChartPainter extends CustomPainter {
  final List<double> values;
  final int? picked;
  final Color line;
  final Color rule;
  final Color paper;

  _ChartPainter(this.values, this.picked, this.line, this.rule, this.paper);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final low = values.reduce((a, b) => a < b ? a : b);
    final high = values.reduce((a, b) => a > b ? a : b);
    const inset = 6.0;
    final drawable = size.height - inset * 2;
    Offset at(int i) => Offset(
          size.width * i / (values.length - 1),
          high == low ? size.height / 2 : inset + drawable * (1 - (values[i] - low) / (high - low)),
        );

    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), Paint()..color = rule);

    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    final dot = at(picked ?? values.length - 1);
    if (picked != null) {
      canvas.drawLine(Offset(dot.dx, 0), Offset(dot.dx, size.height), Paint()..color = line..strokeWidth = 1);
    }
    canvas
      ..drawCircle(dot, 6, Paint()..color = paper)
      ..drawCircle(dot, 4, Paint()..color = line);
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.values != values || old.picked != picked || old.line != line || old.paper != paper;
}
