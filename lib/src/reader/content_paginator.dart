import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'content_block.dart';

/// One screen of a chapter.
class ReaderPage {
  const ReaderPage({
    required this.chapterIndex,
    required this.startOffset,
    required this.showsTitle,
    required this.items,
  });

  final int chapterIndex;
  final int startOffset;
  final bool showsTitle;
  final List<PageItem> items;
}

/// A block, or the lines of a text block that fit on the page.
class PageItem {
  const PageItem({
    required this.block,
    required this.spacingBefore,
    required this.size,
    this.start = 0,
    this.end = 0,
  });

  final ContentBlock block;
  final double spacingBefore;
  final Size size;

  /// The part of a [TextBlock]'s text that belongs to this page.
  final int start;
  final int end;
}

/// Measures content exactly as the reader displays it.
class ContentPaginator {
  ContentPaginator({
    required this.pageSize,
    required this.titleStyle,
    required this.bodyStyle,
    required this.textDirection,
    this.locale,
  });

  static const titleSpacing = 24.0;
  static const ruleHeight = 1.0;

  final Size pageSize;

  /// Font sizes must already include the system text scale.
  final TextStyle titleStyle;
  final TextStyle bodyStyle;
  final TextDirection textDirection;
  final Locale? locale;

  double get _fontSize => bodyStyle.fontSize!;
  double get _blockSpacing => _fontSize * 0.9;

  List<ReaderPage> paginateChapter({
    required int chapterIndex,
    required String title,
    required List<ContentBlock> blocks,
    bool allowsTitle = true,
  }) {
    final layout = startChapter(
      chapterIndex: chapterIndex,
      title: title,
      blocks: blocks,
      allowsTitle: allowsTitle,
    );
    while (!layout.isComplete) {
      layout.addNextBlock();
    }
    return layout.finish();
  }

  /// Lays out a chapter block by block, so that long ones can be spread over
  /// several frames.
  ChapterLayout startChapter({
    required int chapterIndex,
    required String title,
    required List<ContentBlock> blocks,
    bool allowsTitle = true,
  }) {
    // A cover or a full-page illustration needs no heading above it.
    final showsTitle =
        blocks.isEmpty ||
        allowsTitle && blocks.any((block) => block is! ImageBlock);
    var titleHeight = 0.0;
    if (showsTitle) {
      final painter = _painter(TextSpan(text: title, style: titleStyle))
        ..layout(maxWidth: pageSize.width);
      titleHeight = painter.height + titleSpacing;
      painter.dispose();
    }

    final builder = _PageBuilder(
      chapterIndex: chapterIndex,
      pageHeight: pageSize.height,
      showsTitle: showsTitle,
      titleHeight: titleHeight,
    );
    return ChapterLayout._(this, builder, blocks);
  }

  void _addBlock(_PageBuilder builder, ContentBlock block) {
    switch (block) {
      case TextBlock():
        _addText(builder, block);
      case ImageBlock():
        _addImage(builder, block);
      case RuleBlock():
        if (builder.remaining < _blockSpacing + ruleHeight) {
          builder.finishPage();
        }
        builder.add(
          PageItem(
            block: block,
            spacingBefore: builder.spacing(_blockSpacing),
            size: Size(pageSize.width, ruleHeight),
          ),
        );
    }
  }

  double indentFor(TextBlock block) {
    return math.min(block.indent * _fontSize * 1.2, pageSize.width * 0.3);
  }

  TextAlign alignmentFor(TextBlock block) => switch (block.alignment) {
    BlockAlignment.start => TextAlign.start,
    BlockAlignment.center => TextAlign.center,
    BlockAlignment.end => TextAlign.end,
  };

  /// Builds the text between [start] and [end] in [block].
  TextSpan spanFor(TextBlock block, int start, int end) {
    final scale = switch (block.headingLevel) {
      1 => 1.35,
      2 => 1.25,
      3 => 1.15,
      _ => 1.0,
    };
    final base = block.headingLevel == 0
        ? bodyStyle
        : bodyStyle.copyWith(fontSize: _fontSize * scale, height: 1.5);
    final children = <InlineSpan>[];
    var position = 0;
    for (final run in block.runs) {
      final runStart = math.max(start, position);
      final runEnd = math.min(end, position + run.text.length);
      if (runStart < runEnd) {
        final image = run.image;
        children.add(
          image == null
              ? TextSpan(
                  text: run.text.substring(
                    runStart - position,
                    runEnd - position,
                  ),
                  style: run.style == InlineStyle.plain
                      ? null
                      : _inlineStyle(run.style, base.fontSize!),
                )
              : WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: SizedBox.fromSize(
                    size: _inlineImageSize(run),
                    child: Image.memory(image.bytes, fit: BoxFit.contain),
                  ),
                ),
        );
      }
      position += run.text.length;
    }
    if (children case [TextSpan(:final text?, style: null)]) {
      return TextSpan(text: text, style: base);
    }
    return TextSpan(style: base, children: children);
  }

  TextStyle _inlineStyle(InlineStyle style, double fontSize) {
    return TextStyle(
      fontWeight: style.bold ? FontWeight.w700 : null,
      fontStyle: style.italic ? FontStyle.italic : null,
      fontSize: style.small ? fontSize * 0.75 : null,
      fontFamily: style.monospace ? 'monospace' : null,
      fontFamilyFallback: style.monospace ? const ['Menlo', 'Consolas'] : null,
      decoration: style.underline || style.strikethrough
          ? TextDecoration.combine([
              if (style.underline) TextDecoration.underline,
              if (style.strikethrough) TextDecoration.lineThrough,
            ])
          : null,
    );
  }

  Size _inlineImageSize(InlineRun run) {
    final image = run.image!;
    final height = _fontSize * 1.2;
    return Size(
      math.min(height * image.width / image.height, pageSize.width * 0.5),
      height,
    );
  }

  TextPainter _painter(InlineSpan span, {TextAlign align = TextAlign.start}) {
    return TextPainter(
      text: span,
      textAlign: align,
      textDirection: textDirection,
      locale: locale,
    );
  }

  TextPainter _layoutText(TextBlock block, int start, int end) {
    final painter = _painter(
      spanFor(block, start, end),
      align: alignmentFor(block),
    );
    final placeholders = <PlaceholderDimensions>[];
    var position = 0;
    for (final run in block.runs) {
      if (run.image != null && position >= start && position < end) {
        placeholders.add(
          PlaceholderDimensions(
            size: _inlineImageSize(run),
            alignment: PlaceholderAlignment.middle,
          ),
        );
      }
      position += run.text.length;
    }
    if (placeholders.isNotEmpty) painter.setPlaceholderDimensions(placeholders);
    return painter..layout(maxWidth: pageSize.width - indentFor(block));
  }

  void _addText(_PageBuilder builder, TextBlock block) {
    final painter = _layoutText(block, 0, block.length);
    final height = painter.height;
    final width = pageSize.width - indentFor(block);

    // Do not leave a heading alone at the bottom of a page.
    final followingLines = block.headingLevel == 0
        ? 0.0
        : _blockSpacing + _fontSize * (bodyStyle.height ?? 1.2) * 2;
    if (builder.hasItems &&
        block.headingLevel > 0 &&
        builder.remaining < _blockSpacing + height + followingLines) {
      builder.finishPage();
    }

    var spacing = builder.spacing(_blockSpacing);
    if (spacing + height <= builder.remaining) {
      builder.add(
        PageItem(
          block: block,
          spacingBefore: spacing,
          size: Size(width, height),
          end: block.length,
        ),
      );
      painter.dispose();
      return;
    }

    if (textDirection == TextDirection.ltr && !block.text.contains('\n')) {
      _addLines(builder, block, painter, width);
      painter.dispose();
      return;
    }

    final lineStarts = _lineStarts(painter, block.text);
    final metrics = painter.computeLineMetrics();
    painter.dispose();
    double lineHeight(int line) =>
        metrics[math.min(line, metrics.length - 1)].height;

    var line = 0;
    while (line < lineStarts.length) {
      spacing = builder.spacing(_blockSpacing);
      final available = builder.remaining - spacing;
      var endLine = line;
      var used = 0.0;
      while (endLine < lineStarts.length &&
          used + lineHeight(endLine) <= available) {
        used += lineHeight(endLine++);
      }
      if (endLine == line) {
        if (!builder.isFreshPage) {
          builder.finishPage();
          continue;
        }
        endLine++;
      }

      // Lay the lines out on their own, as they will be displayed, in case the
      // split changes how they wrap.
      final start = lineStarts[line];
      late int end;
      late double fragmentHeight;
      while (true) {
        end = endLine < lineStarts.length ? lineStarts[endLine] : block.length;
        while (end > start + 1 && block.text[end - 1] == '\n') {
          end--;
        }
        final fragment = _layoutText(block, start, end);
        fragmentHeight = fragment.height;
        fragment.dispose();
        if (fragmentHeight <= available || endLine == line + 1) break;
        endLine--;
      }
      if (fragmentHeight > available && !builder.isFreshPage) {
        builder.finishPage();
        continue;
      }
      builder.add(
        PageItem(
          block: block,
          spacingBefore: spacing,
          size: Size(width, fragmentHeight),
          start: start,
          end: end,
        ),
      );
      line = endLine;
      if (line < lineStarts.length) builder.finishPage();
    }
  }

  /// Splits a plain paragraph. Its lines wrap the same way on their own, so
  /// unlike in other text, only the first line of each page must be located.
  void _addLines(
    _PageBuilder builder,
    TextBlock block,
    TextPainter painter,
    double width,
  ) {
    final metrics = painter.computeLineMetrics();
    var line = 0;
    var start = 0;
    while (line < metrics.length) {
      final spacing = builder.spacing(_blockSpacing);
      final available = builder.remaining - spacing;
      var endLine = line;
      var used = 0.0;
      while (endLine < metrics.length &&
          used + metrics[endLine].height <= available) {
        used += metrics[endLine++].height;
      }
      if (endLine == line) {
        if (!builder.isFreshPage) {
          builder.finishPage();
          continue;
        }
        used = metrics[endLine++].height;
      }
      final end = endLine < metrics.length
          ? _lineStart(painter, metrics[endLine])
          : block.length;
      builder.add(
        PageItem(
          block: block,
          spacingBefore: spacing,
          size: Size(width, used),
          start: start,
          end: end,
        ),
      );
      start = end;
      line = endLine;
      if (line < metrics.length) builder.finishPage();
    }
  }

  int _lineStart(TextPainter painter, LineMetrics line) {
    final middle = line.baseline - line.ascent + line.height / 2;
    final position = painter.getPositionForOffset(Offset(line.left, middle));
    return painter.getLineBoundary(position).start;
  }

  List<int> _lineStarts(TextPainter painter, String text) {
    final starts = <int>[];
    var offset = 0;
    while (offset < text.length) {
      starts.add(offset);
      var end = painter.getLineBoundary(TextPosition(offset: offset)).end;
      if (end < text.length && text[end] == '\n') end++;
      offset = math.max(end, offset + 1);
    }
    return starts;
  }

  void _addImage(_PageBuilder builder, ImageBlock block) {
    final image = block.image;
    final widthFactor = block.widthFactor;
    final preferredWidth = widthFactor == null
        ? math.min(image.width.toDouble(), pageSize.width)
        : pageSize.width * widthFactor;
    final aspectRatio = image.width / image.height;
    final height = math.min(preferredWidth / aspectRatio, pageSize.height);

    var spacing = builder.spacing(_blockSpacing);
    var available = builder.remaining - spacing;
    // Shrinking an image a little is better than leaving a large gap.
    if (available < height * 0.6 && !builder.isFreshPage) {
      builder.finishPage();
      spacing = 0;
      available = builder.remaining;
    }
    final fittedHeight = math.min(height, available);
    builder.add(
      PageItem(
        block: block,
        spacingBefore: spacing,
        size: Size(fittedHeight * aspectRatio, fittedHeight),
      ),
    );
  }
}

/// A chapter that is being divided into pages.
class ChapterLayout {
  ChapterLayout._(this._paginator, this._builder, this._blocks);

  final ContentPaginator _paginator;
  final _PageBuilder _builder;
  final List<ContentBlock> _blocks;
  int _nextBlock = 0;

  bool get isComplete => _nextBlock >= _blocks.length;

  void addNextBlock() => _paginator._addBlock(_builder, _blocks[_nextBlock++]);

  List<ReaderPage> finish() => _builder.build();
}

class _PageBuilder {
  _PageBuilder({
    required this.chapterIndex,
    required this.pageHeight,
    required bool showsTitle,
    required double titleHeight,
  }) : _showsTitle = showsTitle,
       remaining = math.max(0, pageHeight - titleHeight);

  final int chapterIndex;
  final double pageHeight;
  final List<ReaderPage> _pages = [];
  List<PageItem> _items = [];
  bool _showsTitle;
  double remaining;

  bool get hasItems => _items.isNotEmpty;

  /// Whether moving on to another page would not provide any more room.
  bool get isFreshPage => _items.isEmpty && !_showsTitle;

  double spacing(double value) => hasItems ? value : 0;

  void add(PageItem item) {
    _items.add(item);
    remaining -= item.spacingBefore + item.size.height;
  }

  void finishPage() {
    final first = _items.firstOrNull;
    _pages.add(
      ReaderPage(
        chapterIndex: chapterIndex,
        startOffset: first == null ? 0 : first.block.start + first.start,
        showsTitle: _showsTitle,
        items: _items,
      ),
    );
    _items = [];
    _showsTitle = false;
    remaining = pageHeight;
  }

  List<ReaderPage> build() {
    if (_items.isNotEmpty || _showsTitle || _pages.isEmpty) finishPage();
    return _pages;
  }
}
