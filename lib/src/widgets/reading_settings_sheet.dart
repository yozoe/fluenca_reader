import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/reading_settings.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'app_sheet.dart';

ThemeData themeForReading(ReadingTheme theme) => switch (theme) {
  ReadingTheme.dark => AppTheme.dark,
  ReadingTheme.paper => AppTheme.paper,
  ReadingTheme.light => AppTheme.light,
};

class ReadingSettingsSheet extends StatelessWidget {
  const ReadingSettingsSheet({
    super.key,
    required this.settings,
    required this.onChanged,
    this.hasTextOptions = true,
  });

  final ValueListenable<ReadingSettings> settings;
  final ValueChanged<ReadingSettings> onChanged;

  /// False for books that come with a fixed layout.
  final bool hasTextOptions;

  // Two taps can arrive within one frame, so start from the latest value.
  void _change({
    double? fontSize,
    double? lineHeight,
    ReadingFont? font,
    ReadingTheme? theme,
  }) {
    onChanged(
      settings.value.copyWith(
        fontSize: fontSize,
        lineHeight: lineHeight,
        font: font,
        theme: theme,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: settings,
      // The sheet has its own route, so it must follow the theme by itself.
      builder: (context, settings, _) => Theme(
        data: themeForReading(settings.theme),
        child: AppSheet(
          title: '显示设置',
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              children: [
                if (hasTextOptions) ...[
                  _SettingRow(label: '字号', child: _buildFontSize(settings)),
                  _SettingRow(
                    label: '行距',
                    child: _Choices(
                      value: settings.lineHeight,
                      options: {
                        ReadingSettings.lineHeights.compact: '紧凑',
                        ReadingSettings.lineHeights.normal: '标准',
                        ReadingSettings.lineHeights.relaxed: '宽松',
                      },
                      onSelected: (value) => _change(lineHeight: value),
                    ),
                  ),
                  _SettingRow(
                    label: '字体',
                    child: _Choices(
                      value: settings.font,
                      options: const {
                        ReadingFont.sans: '无衬线',
                        ReadingFont.serif: '衬线',
                      },
                      onSelected: (value) => _change(font: value),
                    ),
                  ),
                ],
                _SettingRow(
                  label: '背景',
                  child: _Choices(
                    value: settings.theme,
                    options: const {
                      ReadingTheme.dark: '深色',
                      ReadingTheme.paper: '纸张',
                      ReadingTheme.light: '浅色',
                    },
                    colorsOf: (value) {
                      final colors = themeForReading(value).colorScheme;
                      return (colors.surfaceContainerLowest, colors.onSurface);
                    },
                    onSelected: (value) => _change(theme: value),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFontSize(ReadingSettings settings) {
    final size = settings.fontSize;
    return Row(
      children: [
        Expanded(
          child: _StepButton(
            icon: AppIcons.minus,
            tooltip: '减小字号',
            onPressed: size > ReadingSettings.minFontSize
                ? () => _change(fontSize: size - 1)
                : null,
          ),
        ),
        SizedBox(
          width: 56,
          child: Text(
            '${size.round()}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
        Expanded(
          child: _StepButton(
            icon: AppIcons.add,
            tooltip: '增大字号',
            onPressed: size < ReadingSettings.maxFontSize
                ? () => _change(fontSize: size + 1)
                : null,
          ),
        ),
      ],
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 56,
            child: Text(
              label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon, size: 18),
      style: IconButton.styleFrom(
        fixedSize: const Size.fromHeight(44),
        backgroundColor: colors.surfaceContainerHigh,
        disabledBackgroundColor: colors.surfaceContainerHigh,
        foregroundColor: colors.onSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

/// Options side by side, with a green outline around the selected one.
class _Choices<T> extends StatelessWidget {
  const _Choices({
    required this.value,
    required this.options,
    required this.onSelected,
    this.colorsOf,
  });

  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onSelected;

  /// Background and text color, for options that are colors themselves.
  final (Color, Color) Function(T value)? colorsOf;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      spacing: 8,
      children: [
        for (final MapEntry(key: option, value: label) in options.entries)
          Expanded(
            child: _buildOption(
              label,
              selected: option == value,
              colors: colors,
              optionColors:
                  colorsOf?.call(option) ??
                  (colors.surfaceContainerHigh, colors.onSurface),
              onTap: () => onSelected(option),
            ),
          ),
      ],
    );
  }

  Widget _buildOption(
    String label, {
    required bool selected,
    required ColorScheme colors,
    required (Color, Color) optionColors,
    required VoidCallback onTap,
  }) {
    final (background, foreground) = optionColors;
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: background,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? colors.primary : colors.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                color: foreground,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
