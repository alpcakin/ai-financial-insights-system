import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Opens a section with a strong line across the column, as a newspaper page does,
/// so the screens need no boxes around their lists.
class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? action;
  final Widget? info;

  /// How far [action] moves out, so a text button's label and not its padding meets the margin.
  final double actionShift;

  const SectionHeader(this.title, {super.key, this.action, this.info, this.actionShift = 12});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(pageMargin, 28, pageMargin, 0),
      child: Container(
        constraints: const BoxConstraints(minHeight: 50),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: context.colors.ink, width: 2))),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Semantics(header: true, child: Text(title, style: context.text.titleLarge)),
                    ),
                  ),
                  if (info != null) info!,
                ],
              ),
            ),
            if (action != null) Transform.translate(offset: Offset(actionShift, 0), child: action),
          ],
        ),
      ),
    );
  }
}

/// Puts a hairline between rows, lined up with the page margin.
List<Widget> ruled(List<Widget> rows) => [
      for (final (i, row) in rows.indexed) ...[
        if (i > 0) const Divider(indent: pageMargin, endIndent: pageMargin),
        row,
      ],
    ];

/// Chips over as many lines as they need. A chip already keeps some space around it
/// for the finger, which is used up once the system text is large.
class ChipWrap extends StatelessWidget {
  final List<Widget> children;

  const ChipWrap({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        runSpacing: MediaQuery.textScalerOf(context).scale(1) > 1.2 ? 8 : 0,
        children: children,
      );
}

/// What a list shows when it has nothing: an empty state, or a failure to retry.
class StateMessage extends StatelessWidget {
  final String title;
  final String detail;
  final IconData? icon;
  final Widget? action;

  const StateMessage({super.key, required this.title, required this.detail, this.icon, this.action});

  StateMessage.error({super.key, required this.title, required this.detail, required VoidCallback onRetry})
      : icon = Icons.cloud_off_rounded,
        action = OutlinedButton(onPressed: onRetry, child: const Text('Try again'));

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(pageMargin, 48, pageMargin, 48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[Icon(icon, size: 28, color: c.muted), const SizedBox(height: 14)],
          Text(title, style: context.text.titleLarge),
          const SizedBox(height: 6),
          Text(detail, style: context.text.bodyMedium?.copyWith(color: c.muted)),
          if (action != null) ...[const SizedBox(height: 18), action!],
        ],
      ),
    );
  }
}

/// Grey lines where rows are about to appear.
class LoadingRows extends StatelessWidget {
  final int count;

  const LoadingRows({super.key, this.count = 6});

  @override
  Widget build(BuildContext context) {
    final color = context.colors.wash;
    Widget line(double width, double height) => FractionallySizedBox(
          widthFactor: width,
          child: Container(
            height: height,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
          ),
        );
    return Semantics(
      label: 'Loading',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: ruled([
          for (var i = 0; i < count; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: pageMargin, vertical: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  line(0.35, 11),
                  const SizedBox(height: 10),
                  line(i.isEven ? 0.95 : 0.8, 17),
                  const SizedBox(height: 8),
                  line(0.6, 11),
                ],
              ),
            ),
        ]),
      ),
    );
  }
}

/// The spinner under a list while its next page loads.
class LoadingMore extends StatelessWidget {
  const LoadingMore({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(child: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5))),
      );
}

/// The main button of a form. It keeps its size while the request runs.
class SubmitButton extends StatelessWidget {
  final String label;
  final bool busy;
  final VoidCallback? onPressed;

  const SubmitButton({super.key, required this.label, required this.busy, required this.onPressed});

  @override
  Widget build(BuildContext context) => FilledButton(
        onPressed: busy ? null : onPressed,
        child: busy
            ? Semantics(
                label: 'Please wait',
                child: const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
              )
            : Text(label, textAlign: TextAlign.center),
      );
}

/// An error next to the form it belongs to, read out when it appears.
class FormError extends StatelessWidget {
  final String message;

  const FormError(this.message, {super.key});

  @override
  Widget build(BuildContext context) {
    final color = context.colors.loss;
    return Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.error_outline_rounded, size: 18, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(message, style: context.text.bodySmall?.copyWith(color: color))),
        ],
      ),
    );
  }
}

/// The frame of a bottom sheet: a title and content that stays above the keyboard.
class SheetBody extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> children;

  const SheetBody({super.key, required this.title, this.subtitle, required this.children});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(pageMargin, 0, pageMargin, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: context.text.titleLarge),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(subtitle!, style: context.text.bodySmall),
              ],
              const SizedBox(height: 20),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

Future<T?> showAppSheet<T>(BuildContext context, Widget sheet) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => sheet,
    );

void showMessage(BuildContext context, String message) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(message)));

/// Asks before something is removed. [action] names what happens, not just "OK".
Future<bool> confirmRemoval(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: TextButton.styleFrom(foregroundColor: ctx.colors.loss),
          child: Text(action),
        ),
      ],
    ),
  );
  return confirmed == true;
}
