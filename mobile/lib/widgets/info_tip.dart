import 'package:flutter/material.dart';

import '../core/theme.dart';

/// A small "i" that explains something on tap, or on hover with a mouse, so the
/// screens can keep their explanations out of the way.
class InfoTip extends StatelessWidget {
  final String message;

  const InfoTip(this.message, {super.key});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: message,
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 15),
      waitDuration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.symmetric(horizontal: pageMargin),
      child: SizedBox.square(
        dimension: 44,
        child: Icon(Icons.info_outline_rounded, size: 18, color: context.colors.muted, semanticLabel: 'More about this'),
      ),
    );
  }
}
