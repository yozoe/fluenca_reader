import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../models/ebook.dart';
import '../services/epub_stylesheet.dart';
import 'content_block.dart';

/// Turns a chapter's HTML into blocks that can be split into pages.
ChapterContent parseChapterContent(
  ReflowableChapter chapter,
  Map<String, ReflowableImage> images,
) {
  final body = html_parser.parse(chapter.html).body;
  if (body == null) return const ChapterContent(blocks: []);

  // Do not repeat a title that the reader displays itself.
  final heading = chapter.showsTitle ? body.querySelector('h1, h2, h3') : null;
  if (heading != null &&
      heading.querySelector('img') == null &&
      _normalizedText(heading.text) == _normalizedText(chapter.title)) {
    heading.remove();
  }

  final builder = _ContentBuilder(images);
  builder.visitChildren(body, const _Context());
  builder.flush();
  // Many books mark up their titles as ordinary paragraphs.
  if (chapter.showsTitle && builder.blocks.isNotEmpty) {
    final first = builder.blocks.first;
    if (first is TextBlock &&
        _normalizedText(first.text).toLowerCase() ==
            _normalizedText(chapter.title).toLowerCase()) {
      builder.blocks.removeAt(0);
    }
  }
  return ChapterContent(blocks: builder.blocks, anchors: builder.anchors);
}

String _normalizedText(String value) {
  return value.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Formatting inherited from the surrounding elements.
class _Context {
  const _Context({
    this.style = InlineStyle.plain,
    this.alignment = BlockAlignment.start,
    this.headingLevel = 0,
    this.indent = 0,
    this.preformatted = false,
    this.inTableRow = false,
    this.hidesListMarkers = false,
  });

  final InlineStyle style;
  final BlockAlignment alignment;
  final int headingLevel;
  final int indent;
  final bool preformatted;

  /// Table rows become one line, so blocks inside their cells must not break.
  final bool inTableRow;
  final bool hidesListMarkers;

  _Context copyWith({
    InlineStyle? style,
    BlockAlignment? alignment,
    int? headingLevel,
    int? indent,
    bool? preformatted,
    bool? inTableRow,
    bool? hidesListMarkers,
  }) {
    return _Context(
      style: style ?? this.style,
      alignment: alignment ?? this.alignment,
      headingLevel: headingLevel ?? this.headingLevel,
      indent: indent ?? this.indent,
      preformatted: preformatted ?? this.preformatted,
      inTableRow: inTableRow ?? this.inTableRow,
      hidesListMarkers: hidesListMarkers ?? this.hidesListMarkers,
    );
  }
}

class _ContentBuilder {
  _ContentBuilder(this._images);

  static const _blockTags = {
    'address', 'article', 'aside', 'blockquote', 'caption', 'center', 'dd', //
    'details', 'div', 'dl', 'dt', 'fieldset', 'figcaption', 'figure',
    'footer', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'header', 'li', 'main',
    'nav', 'ol', 'p', 'pre', 'section', 'summary', 'table', 'tr', 'ul',
  };
  static const _ignoredTags = {
    'audio', 'head', 'iframe', 'object', 'rp', 'script', 'style', 'svg', //
    'template', 'title', 'video',
  };

  /// Images up to this many pixels high stay in the line when text surrounds
  /// them. Books use these for rare characters and small symbols.
  static const _maxInlineImageHeight = 48;

  final Map<String, ReflowableImage> _images;
  final List<ContentBlock> blocks = [];
  final Map<String, int> anchors = {};
  final List<String> _pendingAnchors = [];
  List<InlineRun> _runs = [];
  _Context _blockContext = const _Context();
  String? _pendingMarker;
  int _position = 0;

  void visitChildren(dom.Node node, _Context context) {
    for (final child in node.nodes) {
      if (child is dom.Text) {
        _addText(child.data, context);
      } else if (child is dom.Element) {
        _visitElement(child, context);
      }
    }
  }

  void _visitElement(dom.Element element, _Context parent) {
    final tag = element.localName ?? '';
    _pendingAnchors.addAll([
      if (element.id.isNotEmpty) element.id,
      if (tag == 'a') ?element.attributes['name'],
    ]);
    if (_ignoredTags.contains(tag)) return;
    final css = parseInlineStyle(element.attributes['style'] ?? '');
    if (css['display'] == 'none') return;

    switch (tag) {
      case 'br':
        _addLineBreak(parent);
        return;
      case 'hr':
        flush();
        _pendingMarker = null;
        _resolveAnchors();
        _addBlock(RuleBlock(start: _position));
        return;
      case 'img':
        _addImage(element, css, parent);
        return;
    }

    var context = _contextFor(element, tag, css, parent);
    if (tag == 'tr') {
      final cells = element.children
          .where((child) => child.localName == 'td' || child.localName == 'th')
          .toList();
      if (cells.length > 1 && !parent.inTableRow) {
        flush();
        context = context.copyWith(inTableRow: true);
        for (final (index, cell) in cells.indexed) {
          if (index > 0) _addText(' | ', context);
          _visitElement(cell, context);
        }
        flush();
        return;
      }
    }

    final isBlock = _blockTags.contains(tag);
    if (isBlock) _separate(parent);
    if (tag == 'li') _pendingMarker = _listMarker(element, context);
    if (tag == 'rt') _addText('（', context);
    visitChildren(element, context);
    if (tag == 'rt') _addText('）', context);
    if (isBlock) _separate(parent);
    if (tag == 'li') _pendingMarker = null;
  }

  void _separate(_Context context) {
    if (context.inTableRow) {
      _addText(' ', context);
    } else {
      flush();
    }
  }

  _Context _contextFor(
    dom.Element element,
    String tag,
    Map<String, String> css,
    _Context parent,
  ) {
    var style = switch (tag) {
      'b' || 'strong' || 'th' => parent.style.copyWith(bold: true),
      'i' ||
      'em' ||
      'cite' ||
      'dfn' ||
      'var' => parent.style.copyWith(italic: true),
      'u' || 'ins' => parent.style.copyWith(underline: true),
      's' || 'strike' || 'del' => parent.style.copyWith(strikethrough: true),
      'small' || 'sub' || 'sup' || 'rt' => parent.style.copyWith(small: true),
      'code' ||
      'kbd' ||
      'pre' ||
      'samp' ||
      'tt' => parent.style.copyWith(monospace: true),
      _ => parent.style,
    };
    final headingLevel = RegExp(r'^h[1-6]$').hasMatch(tag)
        ? int.parse(tag[1])
        : parent.headingLevel;
    if (headingLevel != parent.headingLevel) style = style.copyWith(bold: true);

    final weight = css['font-weight'];
    if (weight != null) {
      final value = int.tryParse(weight);
      style = style.copyWith(
        bold: switch (weight) {
          'bold' || 'bolder' => true,
          'normal' || 'lighter' => false,
          _ => value != null ? value >= 600 : style.bold,
        },
      );
    }
    style = switch (css['font-style']) {
      'italic' || 'oblique' => style.copyWith(italic: true),
      'normal' => style.copyWith(italic: false),
      _ => style,
    };
    final decoration = css['text-decoration-line'] ?? css['text-decoration'];
    if (decoration != null) {
      style = style.copyWith(
        underline: decoration.contains('underline')
            ? true
            : decoration.contains('none')
            ? false
            : null,
        strikethrough: decoration.contains('line-through') ? true : null,
      );
    }
    if (const {'super', 'sub'}.contains(css['vertical-align'])) {
      style = style.copyWith(small: true);
    }

    final alignment = css['text-align'] ?? element.attributes['align'];
    final nestsContent =
        const {'ul', 'ol', 'blockquote', 'dd'}.contains(tag) &&
        element.parent != null;
    final listStyle = css['list-style-type'] ?? css['list-style'];
    return parent.copyWith(
      style: style,
      headingLevel: headingLevel,
      alignment: switch (alignment?.toLowerCase()) {
        'center' => BlockAlignment.center,
        'right' || 'end' => BlockAlignment.end,
        'left' || 'start' || 'justify' => BlockAlignment.start,
        _ => tag == 'center' ? BlockAlignment.center : null,
      },
      indent: nestsContent ? parent.indent + 1 : null,
      preformatted: tag == 'pre' ? true : null,
      hidesListMarkers: listStyle?.contains('none'),
    );
  }

  String? _listMarker(dom.Element item, _Context context) {
    if (context.hidesListMarkers) return null;
    final list = item.parent;
    if (list?.localName != 'ol') return '• ';
    final first = int.tryParse(list!.attributes['start'] ?? '') ?? 1;
    final index = list.children
        .where((child) => child.localName == 'li')
        .toList()
        .indexOf(item);
    return '${first + index}. ';
  }

  void _addText(String data, _Context context) {
    var text = data.replaceAll(RegExp('[﻿­￼]'), '');
    if (context.preformatted) {
      text = text.replaceAll('\r\n', '\n').replaceAll('\t', '    ');
    } else {
      text = text.replaceAll(RegExp(r'[ \t\r\n\f]+'), ' ');
      final previous = _runs.isEmpty ? '\n' : _runs.last.text;
      if (text.startsWith(' ') &&
          (previous.endsWith(' ') || previous.endsWith('\n'))) {
        text = text.substring(1);
      }
    }
    if (text.isEmpty) return;
    if (text.trim().isNotEmpty) _resolveAnchors();
    _beginBlock(context);
    _appendRun(text, context.style);
  }

  /// Anchors lead to the content that follows them, which may be in the next
  /// block.
  void _resolveAnchors() {
    if (_pendingAnchors.isEmpty) return;
    final position = _runs.fold(_position, (sum, run) => sum + run.text.length);
    for (final anchor in _pendingAnchors) {
      anchors.putIfAbsent(anchor, () => position);
    }
    _pendingAnchors.clear();
  }

  void _addLineBreak(_Context context) {
    if (context.inTableRow) {
      _addText(' ', context);
    } else if (_runs.isNotEmpty) {
      _appendRun('\n', context.style);
    }
  }

  void _beginBlock(_Context context) {
    if (_runs.isNotEmpty) return;
    _blockContext = context;
    final marker = _pendingMarker;
    _pendingMarker = null;
    if (marker != null) _runs.add(InlineRun(marker, InlineStyle.plain));
  }

  void _appendRun(String text, InlineStyle style) {
    final last = _runs.lastOrNull;
    if (last != null && last.image == null && last.style == style) {
      _runs.last = InlineRun(last.text + text, style);
    } else {
      _runs.add(InlineRun(text, style));
    }
  }

  void _addImage(
    dom.Element element,
    Map<String, String> css,
    _Context context,
  ) {
    final source = element.attributes['src'];
    final description = _normalizedText(element.attributes['alt'] ?? '');
    final image = _images[source];
    if (image == null) {
      if (source == null && description.isEmpty) return;
      _addText(
        description.isEmpty ? '[图片]' : '[图片：$description]',
        context.copyWith(style: context.style.copyWith(italic: true)),
      );
      return;
    }

    final height = css['height'] ?? element.attributes['height'] ?? '';
    final emHeight = RegExp(r'^([\d.]+)r?em$').firstMatch(height);
    final isLineHigh = emHeight != null
        ? (double.tryParse(emHeight[1]!) ?? 99) <= 2
        : image.height <= _maxInlineImageHeight;
    if (isLineHigh && (context.inTableRow || _hasTextBeside(element))) {
      _resolveAnchors();
      _beginBlock(context);
      _runs.add(InlineRun.image(image));
      return;
    }

    flush();
    _pendingMarker = null;
    _resolveAnchors();
    final width = css['width'] ?? element.attributes['width'] ?? '';
    final percentage = width.endsWith('%')
        ? double.tryParse(width.substring(0, width.length - 1))
        : null;
    _addBlock(
      ImageBlock(
        start: _position,
        image: image,
        description: description,
        widthFactor: percentage == null || percentage <= 0
            ? null
            : (percentage / 100).clamp(0.05, 1),
      ),
    );
  }

  bool _hasTextBeside(dom.Element image) {
    dom.Element? container = image.parent;
    while (container != null && !_blockTags.contains(container.localName)) {
      if (container.localName == 'body') break;
      container = container.parent;
    }
    return container != null && container.text.trim().isNotEmpty;
  }

  /// Ends the current paragraph.
  void flush() {
    final runs = _trimmedRuns(_runs);
    _runs = [];
    if (runs.isEmpty) return;
    _addBlock(
      TextBlock(
        start: _position,
        runs: runs,
        headingLevel: _blockContext.headingLevel,
        alignment: _blockContext.alignment,
        indent: _blockContext.indent,
      ),
    );
  }

  List<InlineRun> _trimmedRuns(List<InlineRun> source) {
    if (source.every((run) => run.image == null && run.text.trim().isEmpty)) {
      return const [];
    }
    final runs = [...source];
    while (runs.last.image == null) {
      final text = runs.last.text.trimRight();
      if (text.isNotEmpty) {
        runs.last = InlineRun(text, runs.last.style);
        break;
      }
      runs.removeLast();
    }
    return runs;
  }

  void _addBlock(ContentBlock block) {
    blocks.add(block);
    // Two characters between blocks match the blank line that positions saved
    // by earlier versions counted.
    _position = block.start + block.length + 2;
  }
}
