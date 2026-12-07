import 'package:shared_preferences/shared_preferences.dart';

import '../models/ebook.dart';
import '../models/reading_settings.dart';

class ReadingProgressStore {
  ReadingProgressStore._(this._preferences);

  final SharedPreferences _preferences;

  static Future<ReadingProgressStore> create() async {
    return ReadingProgressStore._(await SharedPreferences.getInstance());
  }

  int reflowableChapter(EbookType type, String fileName) {
    final prefix = _reflowablePrefix(type);
    return _preferences.getInt('${prefix}_${fileName}_chapter') ?? 0;
  }

  int? reflowableTotalChapters(EbookType type, String fileName) {
    final prefix = _reflowablePrefix(type);
    return _preferences.getInt('${prefix}_${fileName}_total');
  }

  int reflowableOffset(EbookType type, String fileName) {
    final prefix = _reflowablePrefix(type);
    return _preferences.getInt('${prefix}_${fileName}_offset') ?? 0;
  }

  /// How much of the book has been read, from 0 to 1. Null if it was never
  /// opened.
  double? readFraction(EbookType type, String fileName) {
    if (type == EbookType.pdf) {
      final total = pdfTotalPages(fileName);
      return total == null || total <= 0
          ? null
          : (pdfPage(fileName) / total).clamp(0, 1);
    }
    final fraction = _preferences.getDouble(
      '${_reflowablePrefix(type)}_${fileName}_fraction',
    );
    if (fraction != null) return fraction.clamp(0, 1);
    // Saved by a version that only knew the chapter.
    final total = reflowableTotalChapters(type, fileName);
    return total == null || total <= 0
        ? null
        : (reflowableChapter(type, fileName) / total).clamp(0, 1);
  }

  DateTime? lastOpened(String fileName) {
    final time = _preferences.getInt('last_opened_$fileName');
    return time == null ? null : DateTime.fromMillisecondsSinceEpoch(time);
  }

  Future<void> markOpened(String fileName) async {
    await _preferences.setInt(
      'last_opened_$fileName',
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  ReadingSettings get readingSettings {
    const defaults = ReadingSettings();
    return defaults.copyWith(
      fontSize:
          _preferences.getDouble('reader_font_size') ??
          _preferences.getDouble('epub_font_size'),
      lineHeight: _preferences.getDouble('reader_line_height'),
      font: ReadingFont.values
          .asNameMap()[_preferences.getString('reader_font')],
      theme: ReadingTheme.values
          .asNameMap()[_preferences.getString('reader_theme')],
    );
  }

  Future<void> saveReadingSettings(ReadingSettings settings) async {
    await Future.wait([
      _preferences.setDouble('reader_font_size', settings.fontSize),
      _preferences.setDouble('reader_line_height', settings.lineHeight),
      _preferences.setString('reader_font', settings.font.name),
      _preferences.setString('reader_theme', settings.theme.name),
    ]);
  }

  Future<void> saveReflowable({
    required EbookType type,
    required String fileName,
    required int chapter,
    required int offset,
    required int totalChapters,
    double? fraction,
  }) async {
    final prefix = _reflowablePrefix(type);
    await Future.wait([
      _preferences.setInt('${prefix}_${fileName}_chapter', chapter),
      _preferences.setInt('${prefix}_${fileName}_offset', offset),
      _preferences.setInt('${prefix}_${fileName}_total', totalChapters),
      if (fraction != null)
        _preferences.setDouble('${prefix}_${fileName}_fraction', fraction),
    ]);
  }

  int pdfPage(String fileName) {
    return _preferences.getInt('pdf_page_$fileName') ?? 1;
  }

  int? pdfTotalPages(String fileName) {
    return _preferences.getInt('pdf_total_$fileName');
  }

  Future<void> savePdf({
    required String fileName,
    required int page,
    required int totalPages,
  }) async {
    await _preferences.setInt('pdf_page_$fileName', page);
    if (totalPages > 0) {
      await _preferences.setInt('pdf_total_$fileName', totalPages);
    }
  }

  Future<void> savePdfTotalPages({
    required String fileName,
    required int totalPages,
  }) async {
    if (totalPages > 0) {
      await _preferences.setInt('pdf_total_$fileName', totalPages);
    }
  }

  Future<void> removeFor(String fileName) async {
    await Future.wait([
      _preferences.remove('epub_${fileName}_chapter'),
      _preferences.remove('epub_${fileName}_total'),
      _preferences.remove('epub_${fileName}_offset'),
      _preferences.remove('epub_${fileName}_fraction'),
      _preferences.remove('mobi_${fileName}_fraction'),
      _preferences.remove('last_opened_$fileName'),
      _preferences.remove('mobi_${fileName}_chapter'),
      _preferences.remove('mobi_${fileName}_total'),
      _preferences.remove('mobi_${fileName}_offset'),
      _preferences.remove('pdf_page_$fileName'),
      _preferences.remove('pdf_total_$fileName'),
    ]);
  }

  String _reflowablePrefix(EbookType type) {
    return switch (type) {
      EbookType.epub => 'epub',
      EbookType.mobi => 'mobi',
      EbookType.pdf => throw ArgumentError.value(
        type,
        'type',
        'PDF 使用页码进度，不能使用章节进度',
      ),
    };
  }
}
