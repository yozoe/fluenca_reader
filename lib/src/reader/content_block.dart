import 'package:flutter/foundation.dart';

import '../models/ebook.dart';

/// A chapter's blocks and the positions that links can lead to.
class ChapterContent {
  const ChapterContent({required this.blocks, this.anchors = const {}});

  final List<ContentBlock> blocks;

  /// Positions by element id, comparable with [ContentBlock.start].
  final Map<String, int> anchors;
}

/// One vertical piece of a chapter.
sealed class ContentBlock {
  const ContentBlock({required this.start});

  /// Where the block begins in the chapter. Saved reading positions use this.
  final int start;

  int get length;
}

class TextBlock extends ContentBlock {
  TextBlock({
    required super.start,
    required this.runs,
    this.headingLevel = 0,
    this.alignment = BlockAlignment.start,
    this.indent = 0,
  }) : text = runs.map((run) => run.text).join();

  final List<InlineRun> runs;

  /// 1–6 for headings, otherwise 0.
  final int headingLevel;
  final BlockAlignment alignment;

  /// How many lists or quotations the block is nested in.
  final int indent;
  final String text;

  @override
  int get length => text.length;
}

class ImageBlock extends ContentBlock {
  const ImageBlock({
    required super.start,
    required this.image,
    this.description = '',
    this.widthFactor,
  });

  final ReflowableImage image;
  final String description;

  /// The share of the page width that the book asks for, if any.
  final double? widthFactor;

  @override
  int get length => 1;
}

class RuleBlock extends ContentBlock {
  const RuleBlock({required super.start});

  @override
  int get length => 1;
}

enum BlockAlignment { start, center, end }

/// A stretch of text in a single style, or one image inside a line of text.
class InlineRun {
  const InlineRun(this.text, this.style) : image = null;

  const InlineRun.image(ReflowableImage this.image)
    : text = imagePlaceholder,
      style = InlineStyle.plain;

  /// Flutter counts an inline widget as this one character.
  static const imagePlaceholder = '￼';

  final String text;
  final InlineStyle style;
  final ReflowableImage? image;
}

@immutable
class InlineStyle {
  const InlineStyle({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strikethrough = false,
    this.small = false,
    this.monospace = false,
  });

  static const plain = InlineStyle();

  final bool bold;
  final bool italic;
  final bool underline;
  final bool strikethrough;
  final bool small;
  final bool monospace;

  InlineStyle copyWith({
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strikethrough,
    bool? small,
    bool? monospace,
  }) {
    return InlineStyle(
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      underline: underline ?? this.underline,
      strikethrough: strikethrough ?? this.strikethrough,
      small: small ?? this.small,
      monospace: monospace ?? this.monospace,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is InlineStyle &&
        other.bold == bold &&
        other.italic == italic &&
        other.underline == underline &&
        other.strikethrough == strikethrough &&
        other.small == small &&
        other.monospace == monospace;
  }

  @override
  int get hashCode =>
      Object.hash(bold, italic, underline, strikethrough, small, monospace);
}
