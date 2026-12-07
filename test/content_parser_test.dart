import 'dart:typed_data';

import 'package:fluenca_reader/src/models/ebook.dart';
import 'package:fluenca_reader/src/reader/content_block.dart';
import 'package:fluenca_reader/src/reader/content_paginator.dart';
import 'package:fluenca_reader/src/reader/content_parser.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _images = {
  'photo': ReflowableImage(bytes: Uint8List(0), width: 800, height: 600),
  'glyph': ReflowableImage(bytes: Uint8List(0), width: 20, height: 20),
};

List<ContentBlock> _parse(String html, {String title = 'Title'}) {
  return parseChapterContent(
    ReflowableChapter(title: title, html: html, order: 0),
    _images,
  ).blocks;
}

List<String> _texts(List<ContentBlock> blocks) =>
    blocks.whereType<TextBlock>().map((block) => block.text).toList();

void main() {
  test('keeps inline formatting and collapses source whitespace', () {
    final block =
        _parse(
              '<p style="text-align:center">\n  Some <b>bold\n <i>both</i></b>'
              ' <span style="font-style:italic">slanted</span> </p>',
            ).single
            as TextBlock;

    expect(block.text, 'Some bold both slanted');
    expect(block.alignment, BlockAlignment.center);
    expect(block.runs.map((run) => run.text), [
      'Some ',
      'bold ',
      'both',
      ' ',
      'slanted',
    ]);
    expect(block.runs[1].style, const InlineStyle(bold: true));
    expect(block.runs[2].style, const InlineStyle(bold: true, italic: true));
    expect(block.runs[4].style, const InlineStyle(italic: true));
  });

  test('separates pictures from text but keeps small glyphs in the line', () {
    final blocks = _parse(
      '<p>Before <img src="photo" alt="A view"> after</p>'
      '<p>Rare <img src="glyph"> glyph</p>'
      '<p><img src="missing" alt="Lost"></p>',
    );

    expect(blocks[0], isA<TextBlock>());
    expect((blocks[1] as ImageBlock).description, 'A view');
    expect((blocks[2] as TextBlock).text, 'after');
    expect((blocks[3] as TextBlock).text, 'Rare ￼ glyph');
    expect((blocks[4] as TextBlock).text, '[图片：Lost]');
  });

  test('formats lists, tables, line breaks, and preformatted text', () {
    final blocks = _parse(
      '<ol start="3"><li>Three</li><li><p>Four</p></li></ol>'
      '<ul><li>Dot</li></ul>'
      '<table><tr><th>A</th><td><p>B</p></td></tr></table>'
      '<p>One<br/>Two</p><hr/><pre>x\n  y</pre>'
      '<p style="display:none">Hidden</p>',
    );

    expect(_texts(blocks), [
      '3. Three',
      '4. Four',
      '• Dot',
      'A | B',
      'One\nTwo',
      'x\n  y',
    ]);
    expect(blocks.whereType<RuleBlock>(), hasLength(1));
    expect((blocks.first as TextBlock).indent, 1);
  });

  test('counts positions as earlier versions did', () {
    final blocks = _parse('<h1>Title</h1><p>First</p><p>Second</p>');

    expect(_texts(blocks), ['First', 'Second']);
    expect(blocks.last.start, 'First\n\n'.length);
  });

  test('resolves anchors to the content that follows them', () {
    final content = parseChapterContent(
      const ReflowableChapter(
        title: 'Second',
        html:
            '<p>First<a name="second"></a></p><h2 id="heading">Second</h2>'
            '<p>Some <span id="word">text</span></p><p id="end"></p>',
        order: 0,
        showsTitle: false,
      ),
      _images,
    );

    expect(_texts(content.blocks), ['First', 'Second', 'Some text']);
    final [_, heading, paragraph] = content.blocks;
    expect(content.anchors, {
      'second': heading.start,
      'heading': heading.start,
      'word': paragraph.start + 'Some '.length,
    });
  });

  testWidgets('paginates mixed content without losing or overflowing it', (
    tester,
  ) async {
    final html = [
      for (var index = 0; index < 30; index++) ...[
        if (index % 7 == 0) '<h2>Section $index</h2>',
        '<p>${'Mixed <b>bold</b> and <i>italic</i> <img src="glyph"> 中文 ' * (index % 9 + 1)}</p>',
        if (index % 5 == 0) '<p><img src="photo"></p>',
        if (index % 11 == 0) '<hr>',
      ],
    ].join();
    final blocks = _parse(html);

    for (final size in const [Size(280, 180), Size(320, 560), Size(760, 900)]) {
      final paginator = ContentPaginator(
        pageSize: size,
        titleStyle: const TextStyle(fontSize: 23, height: 1.35),
        bodyStyle: const TextStyle(fontSize: 17, height: 1.8),
        textDirection: TextDirection.ltr,
      );
      final pages = paginator.paginateChapter(
        chapterIndex: 0,
        title: 'Title',
        blocks: blocks,
      );

      final displayed = <ContentBlock, StringBuffer>{};
      for (final page in pages) {
        final height = page.items.fold<double>(
          0,
          (sum, item) => sum + item.spacingBefore + item.size.height,
        );
        expect(height, lessThanOrEqualTo(size.height + 0.01));
        for (final item in page.items) {
          final text = displayed.putIfAbsent(item.block, StringBuffer.new);
          if (item.block case final TextBlock block) {
            text.write(block.text.substring(item.start, item.end));
          }
        }
        final last = page.items.lastOrNull?.block;
        if (page != pages.last && last is TextBlock) {
          expect(last.headingLevel, 0, reason: 'heading left at page end');
        }
      }
      expect(displayed.keys, blocks);
      for (final block in blocks.whereType<TextBlock>()) {
        expect(displayed[block].toString(), block.text);
      }
      final offsets = pages.map((page) => page.startOffset).toList();
      expect(offsets, [...offsets]..sort());
    }
  });

  testWidgets('shows an image-only chapter without a title', (tester) async {
    final pages =
        ContentPaginator(
          pageSize: const Size(300, 500),
          titleStyle: const TextStyle(fontSize: 23),
          bodyStyle: const TextStyle(fontSize: 17),
          textDirection: TextDirection.ltr,
        ).paginateChapter(
          chapterIndex: 0,
          title: 'Cover',
          blocks: _parse('<img src="photo">'),
        );

    expect(pages.single.showsTitle, isFalse);
    expect(pages.single.items.single.size, const Size(300, 225));
  });
}
