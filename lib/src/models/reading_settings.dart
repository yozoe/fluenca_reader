enum ReadingTheme { dark, paper, light }

enum ReadingFont { sans, serif }

/// How books are displayed. Shared by all books, though only [theme] applies to
/// those with a fixed layout.
class ReadingSettings {
  const ReadingSettings({
    this.fontSize = 17,
    this.lineHeight = 1.8,
    this.font = ReadingFont.sans,
    this.theme = ReadingTheme.dark,
  });

  static const minFontSize = 12.0;
  static const maxFontSize = 34.0;
  static const lineHeights = (compact: 1.5, normal: 1.8, relaxed: 2.1);

  final double fontSize;
  final double lineHeight;
  final ReadingFont font;
  final ReadingTheme theme;

  ReadingSettings copyWith({
    double? fontSize,
    double? lineHeight,
    ReadingFont? font,
    ReadingTheme? theme,
  }) {
    return ReadingSettings(
      fontSize: (fontSize ?? this.fontSize).clamp(minFontSize, maxFontSize),
      lineHeight: lineHeight ?? this.lineHeight,
      font: font ?? this.font,
      theme: theme ?? this.theme,
    );
  }
}
