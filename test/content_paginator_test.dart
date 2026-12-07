import 'dart:io';

import 'package:fluenca_reader/src/models/ebook.dart';
import 'package:fluenca_reader/src/reader/content_block.dart';
import 'package:fluenca_reader/src/reader/content_paginator.dart';
import 'package:fluenca_reader/src/reader/content_parser.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final font = File('assets/fonts/Atkinson-Regular.ttf').readAsBytesSync();
    final loader = FontLoader('Atkinson')
      ..addFont(Future.value(ByteData.sublistView(font)));
    await loader.load();
  });

  const sentence =
      'It was a <i>cold</i> evening, and “nobody” spoke — not AVA, not '
      'even the well-known <b>Mr. Toad</b>; extraordinarily so. ';
  for (final (name, html) in [
    ('styled text', '<p>${sentence * 60}</p>' * 3),
    ('centered text', '<p style="text-align:center">${sentence * 60}</p>'),
    ('indented text', '<blockquote><p>${sentence * 60}</p></blockquote>'),
    ('Chinese text', '<p>${'天色已晚，没有人说话。“走吧！”他说（声音很轻）。' * 80}</p>'),
    (
      'right-to-left words',
      '<p>${'Then שלום עולם and مرحبا again. ' * 90}</p>',
    ),
    ('line breaks', '<p>${'Roses are red,<br>violets are blue.<br>' * 60}</p>'),
    ('words wider than the page', '<p>${'Extraordinary' * 120}</p>'),
  ]) {
    test('pages fit and lose nothing: $name', () {
      const pageSize = Size(312, 400);
      final paginator = ContentPaginator(
        pageSize: pageSize,
        titleStyle: const TextStyle(fontFamily: 'Atkinson', fontSize: 24),
        bodyStyle: const TextStyle(
          fontFamily: 'Atkinson',
          fontSize: 17,
          height: 1.8,
        ),
        textDirection: TextDirection.ltr,
      );
      final blocks = parseChapterContent(
        ReflowableChapter(title: 'Title', html: html, order: 0),
        const {},
      ).blocks;
      final pages = paginator.paginateChapter(
        chapterIndex: 0,
        title: 'Title',
        blocks: blocks,
        allowsTitle: false,
      );
      expect(pages.length, greaterThan(2));

      final shown = StringBuffer();
      for (final page in pages) {
        var height = 0.0;
        for (final item in page.items) {
          final block = item.block as TextBlock;
          shown.write(block.text.substring(item.start, item.end));
          // Measure each piece on its own, as it is displayed.
          final painter = TextPainter(
            text: paginator.spanFor(block, item.start, item.end),
            textAlign: paginator.alignmentFor(block),
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: pageSize.width - paginator.indentFor(block));
          expect(painter.height, closeTo(item.size.height, 0.01));
          height += item.spacingBefore + painter.height;
          painter.dispose();
        }
        expect(height, lessThanOrEqualTo(pageSize.height + 0.01));
      }
      String withoutBreaks(String text) => text.replaceAll('\n', '');
      expect(
        withoutBreaks(shown.toString()),
        withoutBreaks(blocks.map((block) => (block as TextBlock).text).join()),
      );
    });
  }
}
