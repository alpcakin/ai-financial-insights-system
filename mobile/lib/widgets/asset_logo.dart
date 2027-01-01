import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/theme.dart';

class AssetLogo extends StatelessWidget {
  final String symbol;
  final double size;

  const AssetLogo(this.symbol, {super.key, this.size = 38});

  /// "BTC-USD" and "GC=F" read as "BTC" and "GC", or as one letter where it is small.
  String get _letters {
    final ticker = symbol.split(RegExp('[^A-Za-z0-9]')).firstWhere((part) => part.isNotEmpty, orElse: () => symbol);
    final fits = size < 32 ? 1 : 4;
    return ticker.length > fits ? ticker.substring(0, fits) : ticker;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final letters = Container(
      width: size,
      height: size,
      color: c.wash,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(4),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          _letters,
          textScaler: TextScaler.noScaling,
          style: context.text.labelSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
    );
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          'https://assets.parqet.com/logos/symbol/$symbol?format=png',
          width: size,
          height: size,
          fit: BoxFit.contain,
          // The logo host sends no CORS header, so the web build can only show it
          // as an <img> element.
          webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
          errorBuilder: (_, _, _) => letters,
          // An <img> element reports no frames.
          frameBuilder: kIsWeb ? null : (_, child, frame, _) => frame == null ? letters : child,
        ),
      ),
    );
  }
}
