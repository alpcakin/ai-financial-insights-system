import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'info_tip.dart';

/// One line of a settings list. A row with [onTap] and no [trailing] shows that it opens.
class SettingRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final String? info;
  final Widget? trailing;
  final Widget? below;
  final VoidCallback? onTap;

  const SettingRow({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.info,
    this.trailing,
    this.below,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final end = trailing ??
        (onTap == null ? null : Icon(Icons.chevron_right_rounded, size: 22, color: context.colors.muted));
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(pageMargin, 8, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: context.text.bodyLarge?.copyWith(height: 1.35, fontWeight: FontWeight.w500),
                        ),
                        if (subtitle != null)
                          Text(subtitle!, style: context.text.bodySmall?.copyWith(color: subtitleColor)),
                      ],
                    ),
                  ),
                  if (info != null) InfoTip(info!),
                  if (end != null) ...[SizedBox(width: info == null ? 12 : 2), end],
                ],
              ),
            ),
            if (below != null) Padding(padding: const EdgeInsets.fromLTRB(0, 8, 4, 8), child: below),
          ],
        ),
      ),
    );
  }
}

/// A setting that is on or off. The whole row can be tapped.
class SettingSwitch extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final String? info;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? below;

  const SettingSwitch({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.subtitleColor,
    this.info,
    this.below,
  });

  @override
  Widget build(BuildContext context) => SettingRow(
        title: title,
        subtitle: subtitle,
        subtitleColor: subtitleColor,
        info: info,
        trailing: Semantics(label: title, child: Switch(value: value, onChanged: onChanged)),
        below: below,
        onTap: onChanged == null ? null : () => onChanged!(!value),
      );
}

/// Two options next to each other.
class SettingChoice extends StatelessWidget {
  final Map<String, String> options;
  final String value;
  final ValueChanged<String>? onChanged;

  const SettingChoice({super.key, required this.options, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => SegmentedButton<String>(
        segments: [
          for (final option in options.entries)
            ButtonSegment(value: option.key, label: Text(option.value, textAlign: TextAlign.center)),
        ],
        selected: {value},
        showSelectedIcon: false,
        onSelectionChanged: onChanged == null ? null : (selection) => onChanged!(selection.first),
      );
}

/// One of several options of which a single one applies.
class RadioRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final String? note;
  final bool selected;
  final VoidCallback? onTap;
  final double margin;

  const RadioRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.note,
    this.margin = pageMargin,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      child: InkWell(
        onTap: selected ? null : onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: margin, vertical: 10),
          child: Row(
            children: [
              Icon(
                selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                size: 22,
                color: selected ? c.accent : c.outline,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(title, style: context.text.titleSmall),
                        if (note != null) Text(note!, style: context.text.labelSmall),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, style: context.text.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
