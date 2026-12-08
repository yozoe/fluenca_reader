import 'package:fluenca_reader/src/theme/app_theme.dart';
import 'package:fluenca_reader/src/widgets/bookcase.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<String> events;
  setUp(() => events = []);

  Future<void> pumpBooks(
    WidgetTester tester,
    int count, {
    Size size = const Size(360, 700),
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: Bookcase(
            books: [
              for (var index = 0; index < count; index++)
                ShelvedBook(
                  id: '$index',
                  title: 'Book $index',
                  label: 'PDF · $index%',
                  readFraction: index.isEven ? index / 100 : null,
                  onOpen: () => events.add('open $index'),
                  onMenu: () => events.add('menu $index'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('opens books with a tap and their menu with a long press', (
    tester,
  ) async {
    await pumpBooks(tester, 4);
    await tester.tap(find.text('Book 1'));
    await tester.longPress(find.text('Book 3'));
    expect(events, ['open 1', 'menu 3']);
    // Three books per shelf.
    expect(
      tester.getTopLeft(find.text('PDF · 2%')).dy,
      tester.getTopLeft(find.text('PDF · 0%')).dy,
    );
    expect(
      tester.getTopLeft(find.text('PDF · 3%')).dy,
      greaterThan(tester.getTopLeft(find.text('PDF · 0%')).dy),
    );
  });

  testWidgets('scrolls only when there are more books than fit', (
    tester,
  ) async {
    ScrollPosition position() =>
        tester.state<ScrollableState>(find.byType(Scrollable)).position;

    await pumpBooks(tester, 2);
    expect(position().maxScrollExtent, 0);

    await pumpBooks(tester, 40);
    position().jumpTo(position().maxScrollExtent);
    await tester.pump();
    await tester.tap(find.text('Book 39'));
    expect(events, ['open 39']);
  });

  for (final (size, textScale) in [
    (const Size(320, 480), 2.0),
    (const Size(800, 360), 1.0),
    (const Size(1400, 900), 1.3),
  ]) {
    testWidgets('fits $size with text scale $textScale', (tester) async {
      for (final count in [1, 30]) {
        await pumpBooks(tester, count, size: size, textScale: textScale);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
