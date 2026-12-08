import 'dart:io';

import 'package:fluenca_reader/src/models/ebook.dart';
import 'package:fluenca_reader/src/models/reading_settings.dart';
import 'package:fluenca_reader/src/screens/pdf_reader_screen.dart';
import 'package:fluenca_reader/src/services/reading_progress_store.dart';
import 'package:fluenca_reader/src/theme/app_icons.dart';
import 'package:fluenca_reader/src/widgets/reader_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pdf_fixture.dart';

void main() {
  setUpPdfium();
  late Directory directory;

  setUp(() => directory = Directory.systemTemp.createTempSync('pdf'));
  tearDown(() => directory.deleteSync(recursive: true));

  /// PDFium answers from another isolate, which needs real time.
  Future<void> wait(WidgetTester tester, [int milliseconds = 600]) async {
    for (var i = 0; i < milliseconds ~/ 50; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<PdfViewerController> open(
    WidgetTester tester, {
    String? content,
    Map<String, Object> saved = const {},
  }) async {
    tester.view
      ..physicalSize = const Size(400, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(saved);
    final file = File(path.join(directory.path, 'book.pdf'))
      ..writeAsStringSync(
        content ?? buildPdf(bookmarks: {'First': 1, 'Second': 3, 'Third': 5}),
      );
    await tester.pumpWidget(
      MaterialApp(
        home: PdfReaderScreen(
          book: Ebook(file: file, type: EbookType.pdf),
          title: 'Real title',
        ),
      ),
    );
    await wait(tester, 1500);
    return tester.widget<PdfViewer>(find.byType(PdfViewer)).controller!;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await wait(tester);
  }

  bool controlsVisible(WidgetTester tester) =>
      tester.widget<Reveal>(find.byType(Reveal).first).visible;

  String indicator(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('reader-page-indicator'))).data!;

  testWidgets('continues at the saved page and saves the next one', (
    tester,
  ) async {
    final controller = await open(tester, saved: {'pdf_page_book.pdf': 3});
    expect(indicator(tester), '3 / 6 页');
    expect(
      controller.visibleRect.top,
      closeTo(controller.layout.pageLayouts[2].top, 5),
    );

    await tester.tap(find.byTooltip('下一页'));
    await wait(tester);
    expect(indicator(tester), '4 / 6 页');
    await close(tester);

    final store = await ReadingProgressStore.create();
    expect(store.pdfPage('book.pdf'), 4);
    expect(store.pdfTotalPages('book.pdf'), 6);
  });

  testWidgets('reaches the last page', (tester) async {
    await open(tester, saved: {'pdf_page_book.pdf': 5});
    await tester.tap(find.byTooltip('下一页'));
    await wait(tester);
    expect(indicator(tester), '6 / 6 页');
    await close(tester);
  });

  testWidgets('jumps through the contents and back', (tester) async {
    await open(tester);
    await tester.tap(find.text('目录'));
    await wait(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Second'));
    await wait(tester);
    expect(indicator(tester), '3 / 6 页');
    expect(controlsVisible(tester), isFalse);

    await tester.tapAt(const Offset(200, 600));
    await wait(tester);
    await tester.tap(find.text('返回原处'));
    await wait(tester);
    expect(indicator(tester), '1 / 6 页');
    await close(tester);
  });

  testWidgets('zooms around the center', (tester) async {
    final controller = await open(tester, saved: {'pdf_page_book.pdf': 3});
    final center = controller.centerPosition;
    final zoom = controller.currentZoom;
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byTooltip('放大'));
      await wait(tester);
    }
    expect(controller.currentZoom, closeTo(zoom * 1.25 * 1.25 * 1.25, 0.01));
    expect((controller.centerPosition - center).distance, lessThan(1));
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byTooltip('缩小'));
      await wait(tester);
    }
    expect(controller.currentZoom, closeTo(zoom, 0.01));
    expect(
      tester
          .widget<IconButton>(find.widgetWithIcon(IconButton, AppIcons.minus))
          .onPressed,
      isNull,
    );
    await close(tester);
  });

  testWidgets('selects a whole word and only offers to copy it', (
    tester,
  ) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    await open(tester);
    await tester.tapAt(const Offset(200, 600));
    await wait(tester);
    expect(controlsVisible(tester), isFalse);

    await tester.longPressAt(const Offset(100, 95));
    await wait(tester);
    expect(find.text('复制'), findsOneWidget);
    expect(find.text('Select all'), findsNothing);

    // Clears the selection instead of showing the controls.
    await tester.tapAt(const Offset(200, 600));
    await wait(tester);
    expect(find.text('复制'), findsNothing);
    expect(controlsVisible(tester), isFalse);

    // Just below the word.
    await tester.longPressAt(const Offset(100, 125));
    await wait(tester);
    await tester.tap(find.text('复制'));
    await wait(tester);
    expect(copied, ['Wonderful']);
    await close(tester);
  });

  testWidgets('shares the background with other books', (tester) async {
    await open(tester, saved: {'reader_theme': 'light'});
    await tester.tap(find.text('显示设置'));
    await wait(tester);
    expect(find.text('字号'), findsNothing);
    await tester.tap(find.text('纸张'));
    await wait(tester);
    await close(tester);
    final store = await ReadingProgressStore.create();
    expect(store.readingSettings.theme, ReadingTheme.paper);
  });

  testWidgets('explains that a file is damaged', (tester) async {
    await open(tester, content: 'damaged');
    expect(find.text('无法打开这本书'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
    await close(tester);
    final store = await ReadingProgressStore.create();
    expect(store.pdfTotalPages('book.pdf'), isNull);
  });
}
