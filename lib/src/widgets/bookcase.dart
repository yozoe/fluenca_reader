import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'book_cover.dart';

/// A book as it stands in a [Bookcase].
class ShelvedBook {
  const ShelvedBook({
    required this.id,
    required this.title,
    required this.label,
    required this.onOpen,
    required this.onMenu,
    this.author,
    this.cover,
    this.readFraction,
  });

  final String id;
  final String title;
  final String? author;
  final File? cover;

  /// Written on the edge of the shelf below the book.
  final String label;

  /// Null if the book was never opened.
  final double? readFraction;
  final VoidCallback onOpen;
  final VoidCallback onMenu;
}

/// Shows books on shelves that always fill the screen.
class Bookcase extends StatelessWidget {
  const Bookcase({super.key, required this.books});

  static const _sideMargin = 20.0;
  static const _gap = 20.0;
  static const _headroom = 28.0;

  /// Room for the round button below the last book.
  static const _bottomMargin = 88.0;

  final List<ShelvedBook> books;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final safeArea = MediaQuery.paddingOf(context);
        final width =
            constraints.maxWidth - safeArea.horizontal - _sideMargin * 2;
        final columns = math.max(3, ((width + _gap) / (124 + _gap)).floor());
        final bookWidth = (width - _gap * (columns - 1)) / columns;
        final boardHeight =
            MediaQuery.textScalerOf(context).scale(_Board.fontSize) * 1.4 + 20;
        final shelfHeight =
            _headroom + bookWidth / BookCover.aspectRatio + boardHeight;

        final usedShelves = (books.length / columns).ceil();
        final visibleShelves = (constraints.maxHeight / shelfHeight).ceil();
        final usedHeight = usedShelves * shelfHeight + _bottomMargin;
        // Empty shelves only fill the screen. They are nothing to scroll to.
        final fits = usedHeight <= constraints.maxHeight;

        return ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          itemExtent: fits ? null : shelfHeight,
          // An empty shelf at the end leaves room for the button.
          itemCount: fits ? 1 : usedShelves + 1,
          itemBuilder: (context, index) {
            if (!fits) {
              return _buildShelf(index, columns, bookWidth, boardHeight);
            }
            return SizedBox(
              height: constraints.maxHeight,
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  maxHeight: double.infinity,
                  child: Column(
                    children: [
                      for (var shelf = 0; shelf < visibleShelves; shelf++)
                        SizedBox(
                          height: shelfHeight,
                          child: _buildShelf(
                            shelf,
                            columns,
                            bookWidth,
                            boardHeight,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildShelf(
    int shelf,
    int columns,
    double bookWidth,
    double boardHeight,
  ) {
    final shelved = books.skip(shelf * columns).take(columns).toList();
    return Stack(
      fit: StackFit.expand,
      children: [
        // The back of the bookcase, in the shadow of the shelf above.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0, 0.16, 1],
              colors: [Color(0xFF0E0A08), Color(0xFF1A1411), Color(0xFF241B16)],
            ),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: _Board(height: boardHeight),
        ),
        SafeArea(
          top: false,
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: _sideMargin),
            child: Row(
              spacing: _gap,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final book in shelved)
                  _Book(
                    key: ValueKey(book.id),
                    book: book,
                    width: bookWidth,
                    boardHeight: boardHeight,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The shelf seen slightly from above: its top side, then its front edge.
class _Board extends StatelessWidget {
  const _Board({required this.height});

  static const fontSize = 11.0;

  /// The part of the top side in front of the books.
  static const ledge = 7.0;

  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: ledge,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF3A2A1F), Color(0xFF6B4E39)],
                ),
              ),
            ),
          ),
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: Color(0xFF8A684D))),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF523B2B), Color(0xFF38281D)],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Book extends StatefulWidget {
  const _Book({
    super.key,
    required this.book,
    required this.width,
    required this.boardHeight,
  });

  final ShelvedBook book;
  final double width;
  final double boardHeight;

  @override
  State<_Book> createState() => _BookState();
}

class _BookState extends State<_Book> {
  bool _pressed = false;
  bool _focused = false;

  void _setPressed(bool pressed) => setState(() => _pressed = pressed);

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    final colors = Theme.of(context).colorScheme;
    final fraction = book.readFraction;
    return Semantics(
      button: true,
      label: [book.title, ?book.author, book.label].join('，'),
      onLongPressHint: '更多操作',
      excludeSemantics: true,
      onTap: book.onOpen,
      onLongPress: book.onMenu,
      child: Tooltip(
        message: book.title,
        // A long press opens the menu, so this is for the mouse only.
        triggerMode: TooltipTriggerMode.manual,
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowFocusHighlight: (focused) => setState(() => _focused = focused),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) => book.onOpen(),
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _setPressed(true),
            onTapUp: (_) => _setPressed(false),
            onTapCancel: () => _setPressed(false),
            onTap: book.onOpen,
            onLongPress: book.onMenu,
            onSecondaryTap: book.onMenu,
            child: SizedBox(
              width: widget.width,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  AnimatedScale(
                    scale: _pressed ? 0.96 : 1,
                    alignment: Alignment.bottomCenter,
                    duration: const Duration(milliseconds: 120),
                    child: Container(
                      foregroundDecoration: _focused
                          ? BoxDecoration(
                              border: Border.all(
                                color: colors.primary,
                                width: 2,
                              ),
                            )
                          : null,
                      decoration: const BoxDecoration(
                        boxShadow: [
                          BoxShadow(
                            color: Color(0x99000000),
                            blurRadius: 10,
                            offset: Offset(5, 1),
                          ),
                        ],
                      ),
                      child: BookCover(
                        cover: book.cover,
                        width: widget.width,
                        title: book.title,
                      ),
                    ),
                  ),
                  SizedBox(
                    height: widget.boardHeight,
                    child: Padding(
                      // The books stand a little behind the front edge.
                      padding: const EdgeInsets.only(top: _Board.ledge),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            book.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: _Board.fontSize,
                              height: 1.4,
                              color: colors.onSurface.withValues(alpha: 0.9),
                            ),
                          ),
                          const SizedBox(height: 2),
                          SizedBox(
                            height: 2,
                            child: fraction == null
                                ? null
                                : LinearProgressIndicator(
                                    value: fraction,
                                    backgroundColor: Colors.white12,
                                    borderRadius: BorderRadius.circular(1),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
