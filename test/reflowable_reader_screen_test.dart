import 'dart:io';
import 'dart:typed_data';

import 'package:fluenca_reader/src/models/ebook.dart';
import 'package:fluenca_reader/src/models/reading_settings.dart';
import 'package:fluenca_reader/src/reader/book_layout.dart';
import 'package:fluenca_reader/src/screens/reflowable_reader_screen.dart';
import 'package:fluenca_reader/src/services/book_layout_store.dart';
import 'package:fluenca_reader/src/services/reading_progress_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('does not render an identical chapter heading twice', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final book = Ebook(
      file: File('/tmp/repeated-heading.mobi'),
      type: EbookType.mobi,
    );
    const content = ReflowableBook(
      title: 'Book title',
      author: 'Book author',
      chapters: [
        ReflowableChapter(
          title: 'Repeated heading',
          html: '<h1>Repeated heading</h1><p>Body copy.</p>',
          order: 0,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ReflowableReaderScreen(book: book, content: content),
      ),
    );
    await tester.pumpAndSettle();

    final renderedText = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(SelectionArea),
            matching: find.byType(Text),
          ),
        )
        .map((widget) => widget.data ?? widget.textSpan?.toPlainText() ?? '')
        .join('\n');
    expect(RegExp('Repeated heading').allMatches(renderedText), hasLength(1));
    expect(renderedText, contains('Body copy.'));
    final bodyText = tester
        .widgetList<Text>(find.byType(Text))
        .firstWhere((widget) => widget.data == 'Body copy.');
    expect(bodyText.style?.color, isNot(const Color(0xFFFF0000)));
    expect(bodyText.style?.decoration, isNot(TextDecoration.underline));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('paginates long chapter text to the screen viewport', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 700);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    final book = Ebook(
      file: File('/tmp/long-chapter.mobi'),
      type: EbookType.mobi,
    );
    final body = List.filled(
      300,
      'This paragraph must be split across actual screen pages.',
    ).join(' ');
    final content = ReflowableBook(
      title: 'Paginated book',
      author: 'Book author',
      chapters: [
        ReflowableChapter(
          title: 'Long chapter',
          html: '<h1>Long chapter</h1><p>$body</p>',
          order: 0,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ReflowableReaderScreen(book: book, content: content),
      ),
    );
    await tester.pumpAndSettle();

    final firstIndicator = tester.widget<Text>(
      find.byKey(const Key('reader-page-indicator')),
    );
    final match = RegExp(r'^1 / (\d+) 页$').firstMatch(firstIndicator.data!);
    expect(match, isNotNull);
    expect(int.parse(match!.group(1)!), greaterThan(12));
    expect(find.byType(SingleChildScrollView), findsNothing);
    expect(tester.takeException(), isNull);

    Future<void> tapAt(double x) async {
      await tester.tapAt(Offset(x, 350));
      await tester.pumpAndSettle();
    }

    // The first tap hides the controls, then the sides turn pages.
    await tapAt(400);
    expect(
      tester.widget<Text>(find.byKey(const Key('reader-page-indicator'))).data,
      startsWith('1 / '),
    );
    await tapAt(400);

    final secondIndicator = tester.widget<Text>(
      find.byKey(const Key('reader-page-indicator')),
    );
    expect(secondIndicator.data, startsWith('2 / '));

    for (var page = 0; page < 12; page++) {
      await tapAt(400);
      expect(tester.takeException(), isNull);
    }
    // Taps that interrupt the animation still count.
    await tester.tapAt(const Offset(400, 350));
    await tester.pump(const Duration(milliseconds: 20));
    await tapAt(400);
    await tapAt(20);
    expect(
      tester.widget<Text>(find.byKey(const Key('reader-page-indicator'))).data,
      startsWith('15 / '),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('opens contents entries in the middle of a chapter', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final filler = '<p>${'Filler text. ' * 40}</p>' * 10;
    final content = ReflowableBook(
      title: 'Stories',
      author: 'Author',
      chapters: [
        ReflowableChapter(
          title: 'Previous story',
          html: '$filler<h2 id="two">Second story</h2>$filler',
          order: 0,
          showsTitle: false,
        ),
      ],
      toc: const [
        ReflowableTocEntry(title: 'First entry', chapterIndex: 0),
        ReflowableTocEntry(
          title: 'Second entry',
          chapterIndex: 0,
          anchor: 'two',
          level: 1,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ReflowableReaderScreen(
          book: Ebook(file: File('/tmp/toc.epub'), type: EbookType.epub),
          content: content,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Previous story'), findsNothing);
    expect(find.text('Second story'), findsNothing);

    await tester.tap(find.text('目录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Second entry'));
    await tester.pumpAndSettle();
    expect(find.text('Second story'), findsOneWidget);

    // The middle of the page brings the controls back.
    await tester.tapAt(const Offset(400, 300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('返回原处'));
    await tester.pumpAndSettle();
    expect(find.text('Second story'), findsNothing);

    await tester.tap(find.byTooltip('下一章'));
    await tester.pumpAndSettle();
    expect(find.text('Second story'), findsOneWidget);

    await tester.tap(find.text('目录'));
    await tester.pumpAndSettle();
    final current = tester.widget<ListTile>(
      find.widgetWithText(ListTile, 'Second entry'),
    );
    expect(current.selected, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('applies and remembers the display settings', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final content = ReflowableBook(
      title: 'Settings',
      author: 'Author',
      chapters: [
        ReflowableChapter(
          title: 'Chapter',
          html: '<p>Body copy.</p>${'<p>${'More text. ' * 60}</p>' * 20}',
          order: 0,
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ReflowableReaderScreen(
          book: Ebook(file: File('/tmp/settings.epub'), type: EbookType.epub),
          content: content,
        ),
      ),
    );
    await tester.pumpAndSettle();
    TextStyle bodyStyle() =>
        tester.widget<Text>(find.text('Body copy.')).style!;
    final before = bodyStyle();

    await tester.tap(find.text('显示设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('增大字号'));
    await tester.tap(find.text('宽松'));
    await tester.tap(find.text('纸张'));
    await tester.pumpAndSettle();

    expect(bodyStyle().fontSize, before.fontSize! + 1);
    expect(bodyStyle().height, 2.1);
    expect(bodyStyle().color, isNot(before.color));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final settings = (await ReadingProgressStore.create()).readingSettings;
    expect(settings.fontSize, 18);
    expect(settings.lineHeight, 2.1);
    expect(settings.theme, ReadingTheme.paper);
  });

  testWidgets('can be used before the layout is complete, and reuses it', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = _MemoryLayoutStore();
    final content = ReflowableBook(
      title: 'Long book',
      author: 'Author',
      chapters: [
        for (var chapter = 0; chapter < 40; chapter++)
          ReflowableChapter(
            title: 'Chapter $chapter',
            html: '<p>Start of $chapter.</p>${'<p>${'Text. ' * 150}</p>' * 30}',
            order: chapter,
          ),
      ],
    );
    Future<void> open() async {
      await tester.pumpWidget(
        MaterialApp(
          home: ReflowableReaderScreen(
            book: Ebook(file: File('/tmp/long.epub'), type: EbookType.epub),
            content: content,
            layoutStore: store,
          ),
        ),
      );
      // Enough to read the stored data, but not to lay out the whole book.
      await tester.pump();
      await tester.pump();
    }

    String indicator() => tester
        .widget<Text>(find.byKey(const Key('reader-page-indicator')))
        .data!;

    await open();
    expect(indicator(), '0%');
    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged!(0.5);
    await tester.pump();
    slider.onChangeEnd!(0.5);
    await tester.pump();
    expect(indicator(), anyOf('49%', '50%'));
    expect(find.text('Chapter 20'), findsWidgets);

    await tester.pumpAndSettle();
    final completed = indicator();
    expect(completed, matches(RegExp(r'^\d+ / \d+ 页$')));
    expect(store.saved, hasLength(1));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await open();
    expect(indicator(), completed);
    await tester.tap(find.byTooltip('下一章'));
    await tester.pumpAndSettle();
    expect(find.text('Start of 21.'), findsOneWidget);
    expect(store.saved, hasLength(1));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}

class _MemoryLayoutStore implements BookLayoutStore {
  final saved = <Uint8List>[];

  @override
  Future<BookLayout?> load(Ebook book) async =>
      saved.isEmpty ? null : BookLayout.fromBytes(saved.last);

  @override
  Future<void> save(Ebook book, BookLayout layout) async =>
      saved.add(layout.toBytes());
}
