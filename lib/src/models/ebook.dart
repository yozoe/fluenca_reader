import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;

enum EbookType { epub, pdf, mobi }

class Ebook {
  const Ebook({required this.file, required this.type});

  final File file;
  final EbookType type;

  String get fileName => path.basename(file.path);
  String get displayName => path.basenameWithoutExtension(file.path);
}

class ReflowableChapter {
  const ReflowableChapter({
    required this.title,
    required this.html,
    required this.order,
    this.showsTitle = true,
  });

  final String title;
  final String html;
  final int order;

  /// Whether the reader should display [title] above the text. False when the
  /// chapter continues earlier text or contains its headings further down.
  final bool showsTitle;
}

/// An entry in a book's table of contents.
class ReflowableTocEntry {
  const ReflowableTocEntry({
    required this.title,
    required this.chapterIndex,
    this.anchor,
    this.level = 0,
  });

  final String title;
  final int chapterIndex;

  /// The id of the target element, or null for the start of the chapter.
  final String? anchor;
  final int level;
}

/// An encoded image together with its pixel size, so pages can be laid out
/// without decoding it first.
class ReflowableImage {
  const ReflowableImage({
    required this.bytes,
    required this.width,
    required this.height,
  });

  final Uint8List bytes;
  final int width;
  final int height;
}

class ReflowableBook {
  const ReflowableBook({
    required this.title,
    required this.author,
    required this.chapters,
    this.toc = const [],
    this.images = const {},
    this.cover,
  });

  final String title;
  final String author;
  final List<ReflowableChapter> chapters;

  /// Empty when the book has no table of contents of its own.
  final List<ReflowableTocEntry> toc;

  /// Images keyed by the `src` used in [ReflowableChapter.html].
  final Map<String, ReflowableImage> images;
  final ReflowableImage? cover;
}
