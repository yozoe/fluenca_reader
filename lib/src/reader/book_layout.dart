import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import 'content_block.dart';
import 'content_paginator.dart';

/// Where every page of a book begins and ends for one set of display settings.
///
/// Measuring a long book takes seconds, so layouts can be stored. They refer to
/// blocks by number, which means that a chapter only has to be parsed once one
/// of its pages is needed.
class BookLayout {
  BookLayout._(this.key, this.tocPages, this._chapters)
    : chapterStarts = _startsOf(_chapters);

  /// [chapters] and [blocks] are indexed by chapter.
  factory BookLayout.fromPages({
    required String key,
    required List<int> tocPages,
    required List<List<ReaderPage>> chapters,
    required List<List<ContentBlock>> blocks,
  }) {
    return BookLayout._(key, tocPages, [
      for (final (index, pages) in chapters.indexed)
        _encodeChapter(pages, blocks[index]),
    ]);
  }

  /// Increase after changing how chapters are parsed or divided into pages.
  static const _version = 1;

  /// Identifies the book's text and everything that affects its layout.
  final String key;

  /// The page of each contents entry, counted from 0.
  final List<int> tocPages;

  /// The first page of each chapter, followed by the number of pages.
  final List<int> chapterStarts;

  /// For each chapter: page count, block count, text length, then the pages.
  final List<Float64List> _chapters;

  int get pageCount => chapterStarts.last;

  int chapterOfPage(int page) {
    var low = 0;
    var high = _chapters.length - 1;
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      if (chapterStarts[middle] <= page) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return low;
  }

  bool matches(int chapter, List<ContentBlock> blocks) {
    final data = _chapters[chapter];
    return data[1] == blocks.length && data[2] == _lengthOf(blocks);
  }

  List<ReaderPage> pagesOf(int chapter, List<ContentBlock> blocks) {
    final data = _chapters[chapter];
    var position = 3;
    double next() => data[position++];
    return [
      for (var page = data[0].toInt(); page > 0; page--)
        ReaderPage(
          chapterIndex: chapter,
          startOffset: next().toInt(),
          showsTitle: next() == 1,
          items: [
            for (var item = next().toInt(); item > 0; item--)
              PageItem(
                block: blocks[next().toInt()],
                spacingBefore: next(),
                size: Size(next(), next()),
                start: next().toInt(),
                end: next().toInt(),
              ),
          ],
        ),
    ];
  }

  Uint8List toBytes() {
    final numbers = <double>[
      _version.toDouble(),
      for (final list in [key.codeUnits, tocPages]) ...[
        list.length.toDouble(),
        for (final value in list) value.toDouble(),
      ],
      _chapters.length.toDouble(),
      for (final chapter in _chapters) chapter.length.toDouble(),
    ];
    final header = Float64List.fromList(numbers);
    final bytes = BytesBuilder(copy: false)..add(Uint8List.sublistView(header));
    for (final chapter in _chapters) {
      bytes.add(Uint8List.sublistView(chapter));
    }
    return bytes.takeBytes();
  }

  /// Returns null if [bytes] are damaged or come from another version.
  static BookLayout? fromBytes(Uint8List bytes) {
    try {
      // A copy is aligned for reading as 64-bit numbers.
      final data = Float64List.sublistView(Uint8List.fromList(bytes));
      var position = 0;
      int next() => data[position++].toInt();
      List<int> nextList() => [for (var i = next(); i > 0; i--) next()];
      if (next() != _version) return null;
      final key = String.fromCharCodes(nextList());
      final tocPages = nextList();
      final chapters = <Float64List>[];
      for (final length in nextList()) {
        chapters.add(
          Float64List.sublistView(data, position, position += length),
        );
      }
      if (position != data.length || chapters.isEmpty) return null;
      return BookLayout._(key, tocPages, chapters);
    } on Object {
      return null;
    }
  }

  static Float64List _encodeChapter(
    List<ReaderPage> pages,
    List<ContentBlock> blocks,
  ) {
    final numbers = <double>[
      pages.length.toDouble(),
      blocks.length.toDouble(),
      _lengthOf(blocks).toDouble(),
    ];
    var block = 0;
    for (final page in pages) {
      numbers
        ..add(page.startOffset.toDouble())
        ..add(page.showsTitle ? 1 : 0)
        ..add(page.items.length.toDouble());
      for (final item in page.items) {
        // Pages keep the order of the blocks.
        while (!identical(blocks[block], item.block)) {
          block++;
        }
        numbers
          ..add(block.toDouble())
          ..add(item.spacingBefore)
          ..add(item.size.width)
          ..add(item.size.height)
          ..add(item.start.toDouble())
          ..add(item.end.toDouble());
      }
    }
    return Float64List.fromList(numbers);
  }

  static int _lengthOf(List<ContentBlock> blocks) =>
      blocks.isEmpty ? 0 : blocks.last.start + blocks.last.length;

  static List<int> _startsOf(List<Float64List> chapters) {
    final starts = [0];
    for (final chapter in chapters) {
      starts.add(starts.last + chapter[0].toInt());
    }
    return starts;
  }
}
