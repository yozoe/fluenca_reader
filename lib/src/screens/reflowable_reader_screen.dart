import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../models/ebook.dart';
import '../models/reading_settings.dart';
import '../reader/book_layout.dart';
import '../reader/content_block.dart';
import '../reader/content_paginator.dart';
import '../reader/content_parser.dart';
import '../services/book_layout_store.dart';
import '../services/reading_progress_store.dart';
import '../theme/app_icons.dart';
import '../widgets/app_sheet.dart';
import '../widgets/reading_settings_sheet.dart';

/// A place in the book that does not depend on the page layout.
typedef _Position = ({int chapter, int offset});

class ReflowableReaderScreen extends StatefulWidget {
  const ReflowableReaderScreen({
    super.key,
    required this.book,
    required this.content,
    this.layoutStore,
  });

  final Ebook book;
  final ReflowableBook content;

  /// Keeps the page layout for the next time, if given.
  final BookLayoutStore? layoutStore;

  @override
  State<ReflowableReaderScreen> createState() => _ReflowableReaderScreenState();
}

class _ReflowableReaderScreenState extends State<ReflowableReaderScreen> {
  static const _horizontalMargin = 24.0;
  static const _topMargin = 20.0;
  static const _footerHeight = 44.0;
  static const _maxTextWidth = 760.0;

  late final List<ReflowableTocEntry> _toc;
  late final List<ChapterContent?> _chapterContents = List.filled(
    widget.content.chapters.length,
    null,
  );
  final _settings = ValueNotifier(const ReadingSettings());
  ReadingProgressStore? _store;
  Future<void> _saveQueue = Future<void>.value();

  late ContentPaginator _paginator;
  String? _layoutKey;

  /// The pages of every chapter that has been needed or laid out so far.
  List<List<ReaderPage>?> _chapterPages = const [];

  /// The whole book. While this is null, only the pages of [_shownChapter] can
  /// be turned and progress is estimated from the amount of text.
  BookLayout? _layout;
  BookLayout? _storedLayout;
  int _shownChapter = 0;

  /// Identifies the latest scheduled layout step. Earlier ones are obsolete.
  int _layoutRun = 0;
  Timer? _neighborTimer;
  ({int chapter, ChapterLayout layout})? _unfinishedChapter;

  /// How much markup precedes each chapter, followed by the total.
  late final List<int> _textStarts;

  PageController _pageController = PageController();
  _Position _position = (chapter: 0, offset: 0);
  int _currentPage = 0;

  /// The page that is sliding in after a tap or a key press.
  int? _animationTarget;
  bool _jumping = false;

  /// Where the reader was before jumping through the contents or the slider.
  _Position? _returnPosition;
  int _turnsSinceJump = 0;

  bool _showControls = true;

  /// A page, or a share of the book until the layout is complete.
  double? _sliderValue;

  PointerDownEvent? _tapDown;
  int _tapTurningFrom = 0;
  bool _hasSelection = false;

  @override
  void initState() {
    super.initState();
    _toc = widget.content.toc.isNotEmpty
        ? widget.content.toc
        : [
            for (final (index, chapter) in widget.content.chapters.indexed)
              ReflowableTocEntry(title: chapter.title, chapterIndex: index),
          ];
    _textStarts = [0];
    for (final chapter in widget.content.chapters) {
      _textStarts.add(_textStarts.last + chapter.html.length + 1);
    }
    _restoreProgress();
  }

  Future<void> _restoreProgress() async {
    final store = await ReadingProgressStore.create();
    final storedLayout = await widget.layoutStore?.load(widget.book);
    if (!mounted) return;
    final Ebook(:type, :fileName) = widget.book;
    setState(() {
      _store = store;
      _storedLayout = storedLayout;
      _settings.value = store.readingSettings;
      _position = (
        chapter: store
            .reflowableChapter(type, fileName)
            .clamp(0, widget.content.chapters.length - 1),
        offset: math.max(0, store.reflowableOffset(type, fileName)),
      );
    });
  }

  void _enqueueSave(Future<void> Function(ReadingProgressStore store) save) {
    final store = _store;
    if (store == null) return;
    _saveQueue = _saveQueue.then((_) => save(store)).catchError((Object error) {
      debugPrint('保存电子书阅读进度失败：$error');
    });
  }

  void _saveProgress() {
    final position = _position;
    final layout = _layout;
    final fraction = layout == null
        ? null
        : (_currentPage + 1) / layout.pageCount;
    _enqueueSave(
      (store) => store.saveReflowable(
        type: widget.book.type,
        fileName: widget.book.fileName,
        chapter: position.chapter,
        offset: position.offset,
        totalChapters: widget.content.chapters.length,
        fraction: fraction,
      ),
    );
  }

  @override
  void dispose() {
    _saveProgress();
    _cancelLayout();
    _neighborTimer?.cancel();
    _pageController.dispose();
    _settings.dispose();
    super.dispose();
  }

  // Layout

  ChapterContent _contentOf(int chapter) =>
      _chapterContents[chapter] ??= parseChapterContent(
        widget.content.chapters[chapter],
        widget.content.images,
      );

  List<ReaderPage> _pagesOf(int chapter) => _chapterPages[chapter] ??=
      _layout?.pagesOf(chapter, _contentOf(chapter).blocks) ??
      _paginateAtOnce(chapter);

  List<ReaderPage> _paginateAtOnce(int chapter) {
    final layout = _startChapter(chapter);
    while (!layout.isComplete) {
      layout.addNextBlock();
    }
    return layout.finish();
  }

  ChapterLayout _startChapter(int chapter) => _paginator.startChapter(
    chapterIndex: chapter,
    title: widget.content.chapters[chapter].title,
    blocks: _contentOf(chapter).blocks,
    allowsTitle: widget.content.chapters[chapter].showsTitle,
  );

  int get _pageCount => _layout?.pageCount ?? _pagesOf(_shownChapter).length;

  ReaderPage _pageAt(int index) {
    final layout = _layout;
    if (layout == null) return _pagesOf(_shownChapter)[index];
    final chapter = layout.chapterOfPage(index);
    return _pagesOf(chapter)[index - layout.chapterStarts[chapter]];
  }

  void _updateLayout(ContentPaginator paginator) {
    // Colors do not affect the layout, so refresh them on every build.
    _paginator = paginator;
    final key = [
      paginator.pageSize,
      paginator.bodyStyle.fontSize,
      paginator.bodyStyle.height,
      paginator.bodyStyle.fontFamily,
      paginator.bodyStyle.fontWeight,
      paginator.titleStyle.fontSize,
      paginator.textDirection.name,
      paginator.locale,
      // For stored layouts: the text, and the system's fonts.
      widget.content.chapters.length,
      _toc.length,
      _textStarts.last,
      Platform.operatingSystemVersion,
    ].join(':');
    if (_layoutKey == key) return;
    _layoutKey = key;
    _cancelLayout();
    _unfinishedChapter = null;
    _chapterPages = List.filled(widget.content.chapters.length, null);
    _sliderValue = null;

    final stored = _storedLayout;
    final chapter = _position.chapter;
    if (stored != null &&
        stored.key == key &&
        stored.matches(chapter, _contentOf(chapter).blocks)) {
      _layout = stored;
      _showPages();
      _prepareNeighbors();
    } else {
      _layout = null;
      _showPages();
      _continueLayout();
    }
  }

  /// Parses the chapters around the current one once the page has settled, so
  /// that turning to them does not stutter.
  void _prepareNeighbors() {
    _neighborTimer?.cancel();
    _neighborTimer = Timer(const Duration(milliseconds: 400), () {
      if (_layout == null) return;
      final chapter = _position.chapter;
      if (chapter + 1 < _chapterPages.length) _pagesOf(chapter + 1);
      if (chapter > 0) _pagesOf(chapter - 1);
    });
  }

  /// Lays out the remaining chapters between frames. Chapters start on a new
  /// page, so the current page looks the same afterwards.
  void _continueLayout() {
    final run = ++_layoutRun;
    final scheduler = SchedulerBinding.instance;
    scheduler.addPostFrameCallback((_) {
      if (run != _layoutRun) return;
      // Anything that moves needs most of the time for itself.
      final isBusy =
          scheduler.transientCallbackCount > 0 ||
          _isTurning ||
          _tapDown != null ||
          _sliderValue != null;
      final budget = isBusy ? 3 : 24;
      final watch = Stopwatch()..start();
      while (_layOutNextBlock()) {
        if (watch.elapsedMilliseconds >= budget) {
          _continueLayout();
          return;
        }
      }
      // Replacing the pages would interrupt a page turn or a selection.
      if (isBusy || _hasSelection) {
        _continueLayout();
      } else {
        _completeLayout();
      }
    });
    scheduler.scheduleFrame();
  }

  /// Returns false when there is nothing left to do.
  bool _layOutNextBlock() {
    var unfinished = _unfinishedChapter;
    if (unfinished == null || _chapterPages[unfinished.chapter] != null) {
      final chapter = _chapterPages.indexOf(null);
      if (chapter < 0) return false;
      unfinished = (chapter: chapter, layout: _startChapter(chapter));
      _unfinishedChapter = unfinished;
    }
    if (unfinished.layout.isComplete) {
      _chapterPages[unfinished.chapter] = unfinished.layout.finish();
      _unfinishedChapter = null;
    } else {
      unfinished.layout.addNextBlock();
    }
    return true;
  }

  void _completeLayout() {
    final chapters = [for (final pages in _chapterPages) pages!];
    final starts = [0];
    for (final pages in chapters) {
      starts.add(starts.last + pages.length);
    }
    final layout = BookLayout.fromPages(
      key: _layoutKey!,
      tocPages: [
        for (final entry in _toc)
          starts[entry.chapterIndex] + _pageInChapter(_positionOf(entry)),
      ],
      chapters: chapters,
      blocks: [for (final content in _chapterContents) content!.blocks],
    );
    setState(() {
      _layout = _storedLayout = layout;
      _showPages();
    });
    _saveProgress();
    final layoutStore = widget.layoutStore;
    if (layoutStore != null) {
      _enqueueSave((_) => layoutStore.save(widget.book, layout));
    }
  }

  void _cancelLayout() => _layoutRun++;

  void _showPages() {
    _shownChapter = _position.chapter;
    _currentPage = _findPage(_position);
    _animationTarget = null;
    _hasSelection = false;
    final previous = _pageController;
    _pageController = PageController(initialPage: _currentPage);
    WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
  }

  int _pageInChapter(_Position position) => math.max(
    0,
    _pagesOf(
      position.chapter,
    ).lastIndexWhere((page) => page.startOffset <= position.offset),
  );

  int _findPage(_Position position) =>
      (_layout?.chapterStarts[position.chapter] ?? 0) +
      _pageInChapter(position);

  int _lengthOf(int chapter) {
    final last = _contentOf(chapter).blocks.lastOrNull;
    return last == null ? 1 : math.max(1, last.start + last.length);
  }

  /// An estimate that does not need the layout.
  double _fractionOf(_Position position) {
    final start = _textStarts[position.chapter];
    final size = _textStarts[position.chapter + 1] - start;
    final share = position.offset / _lengthOf(position.chapter);
    return ((start + size * share) / _textStarts.last).clamp(0, 1);
  }

  _Position _positionAt(double fraction) {
    final target = fraction * _textStarts.last;
    final chapter = _textStarts
        .lastIndexWhere((start) => start <= target)
        .clamp(0, widget.content.chapters.length - 1);
    final start = _textStarts[chapter];
    final share = (target - start) / (_textStarts[chapter + 1] - start);
    return (chapter: chapter, offset: (share * _lengthOf(chapter)).floor());
  }

  // Navigation

  bool get _isTurning =>
      _pageController.hasClients &&
      _pageController.position.isScrollingNotifier.value;

  /// Quick taps and key presses continue from the page that is sliding in.
  int get _turningFrom => _animationTarget ?? _currentPage;

  void _turnPage(int delta, {int? from}) {
    final target = (from ?? _turningFrom) + delta;
    if (target < 0 || target >= _pageCount) {
      final chapter = _position.chapter + delta;
      if (_layout == null &&
          chapter >= 0 &&
          chapter < widget.content.chapters.length) {
        _goTo((
          chapter: chapter,
          offset: delta > 0 ? 0 : _pagesOf(chapter).last.startOffset,
        ));
      }
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _pageController.jumpToPage(target);
    } else {
      _animationTarget = target;
      _pageController
          .animateToPage(
            target,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
            if (_animationTarget == target) _animationTarget = null;
          });
    }
  }

  void _goTo(_Position position) {
    if (_layout == null) {
      setState(() {
        _position = position;
        _showPages();
      });
    } else {
      // Animating across a long book would build every page on the way.
      _jumping = true;
      _pageController.jumpToPage(_findPage(position));
      _jumping = false;
      setState(() => _position = position);
    }
    _saveProgress();
  }

  void _jumpTo(_Position position) {
    _returnPosition ??= _position;
    _turnsSinceJump = 0;
    _goTo(position);
  }

  void _handleSliderEnd(double value) {
    _sliderValue = null;
    if (_layout == null) {
      _jumpTo(_positionAt(value));
      return;
    }
    final page = _pageAt(value.round());
    _jumpTo((chapter: page.chapterIndex, offset: page.startOffset));
  }

  void _returnFromJump() {
    final position = _returnPosition;
    if (position == null) return;
    _returnPosition = null;
    _goTo(position);
  }

  void _handlePageChanged(int page) {
    final readerPage = _pageAt(page);
    setState(() {
      _currentPage = page;
      _hasSelection = false;
      _position = (
        chapter: readerPage.chapterIndex,
        offset: readerPage.startOffset,
      );
      if (_jumping) return;
      _showControls = false;
      // After a few pages the reader has settled at the new place.
      if (++_turnsSinceJump >= 5) _returnPosition = null;
    });
    if (_layout != null) _prepareNeighbors();
    if (!_jumping) _saveProgress();
  }

  _Position _positionOf(ReflowableTocEntry entry) => (
    chapter: entry.chapterIndex,
    offset: _contentOf(entry.chapterIndex).anchors[entry.anchor] ?? 0,
  );

  /// The last contents entry that starts before [offset] in [chapter].
  int _lastEntryBefore(int chapter, num offset) => _toc.lastIndexWhere(
    (entry) =>
        entry.chapterIndex < chapter ||
        entry.chapterIndex == chapter && _positionOf(entry).offset < offset,
  );

  int _entryOnPage(int index) {
    final tocPages = _layout?.tocPages;
    if (tocPages != null) {
      return tocPages.lastIndexWhere((page) => page <= index);
    }
    final pages = _pagesOf(_shownChapter);
    return _lastEntryBefore(
      _shownChapter,
      index + 1 < pages.length ? pages[index + 1].startOffset : double.infinity,
    );
  }

  String _entryTitle(int entry) =>
      entry < 0 ? widget.content.title : _toc[entry].title;

  // Input

  void _toggleControls() => setState(() => _showControls = !_showControls);

  // Selectable text claims taps in the gesture arena, so follow the pointer
  // itself.
  void _handlePointerDown(PointerDownEvent event) {
    final isTap =
        _tapDown == null && event.buttons == kPrimaryButton && !_hasSelection;
    _tapDown = isTap ? event : null;
    // Touching the page stops its animation, so remember where it was going.
    _tapTurningFrom = _turningFrom;
  }

  void _handlePointerUp(PointerUpEvent event, double width) {
    final down = _tapDown;
    _tapDown = null;
    if (down == null ||
        down.pointer != event.pointer ||
        (event.position - down.position).distance > kTouchSlop ||
        event.timeStamp - down.timeStamp >= kLongPressTimeout) {
      return;
    }
    final x = event.localPosition.dx / width;
    if (_showControls || x >= 0.3 && x <= 0.7) {
      _toggleControls();
    } else {
      _turnPage(x < 0.3 ? -1 : 1, from: _tapTurningFrom);
    }
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowRight ||
          LogicalKeyboardKey.pageDown ||
          LogicalKeyboardKey.space:
        _turnPage(1);
      case LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.pageUp:
        _turnPage(-1);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // Sheets

  Future<void> _showContents(BuildContext context) async {
    final selected = await showAppSheet<ReflowableTocEntry>(
      context,
      builder: (context) => _ContentsSheet(
        entries: _toc,
        currentIndex: _entryOnPage(_currentPage),
        pages: _layout?.tocPages,
      ),
    );
    if (selected == null || !mounted) return;
    _jumpTo(_positionOf(selected));
    setState(() => _showControls = false);
  }

  void _showSettings(BuildContext context) {
    // Keep the text visible, so that changes can be judged right away.
    setState(() => _showControls = false);
    showAppSheet<void>(
      context,
      barrierColor: Colors.transparent,
      builder: (context) => ReadingSettingsSheet(
        settings: _settings,
        onChanged: (settings) {
          setState(() => _settings.value = settings);
          _enqueueSave((store) => store.saveReadingSettings(settings));
        },
      ),
    );
  }

  // Building

  @override
  Widget build(BuildContext context) {
    final theme = themeForReading(_settings.value.theme);
    final iconBrightness = theme.brightness == Brightness.dark
        ? Brightness.light
        : Brightness.dark;
    return Theme(
      data: theme,
      child: AnnotatedRegion(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarBrightness: theme.brightness,
          statusBarIconBrightness: iconBrightness,
          systemNavigationBarIconBrightness: iconBrightness,
        ),
        child: Scaffold(
          body: _store == null
              ? null
              : Focus(
                  autofocus: true,
                  onKeyEvent: _handleKey,
                  child: LayoutBuilder(builder: _buildReader),
                ),
        ),
      ),
    );
  }

  Widget _buildReader(BuildContext context, BoxConstraints constraints) {
    final theme = Theme.of(context);
    final settings = _settings.value;
    final safeArea = MediaQuery.viewPaddingOf(context);
    final margins = EdgeInsets.fromLTRB(
      safeArea.left + _horizontalMargin,
      safeArea.top + _topMargin,
      safeArea.right + _horizontalMargin,
      safeArea.bottom + _footerHeight,
    );
    // Apply the accessibility settings here, so that measuring and displaying
    // text cannot disagree about them.
    final textScaler = MediaQuery.textScalerOf(context);
    final serif = settings.font == ReadingFont.serif;
    final bodyStyle = theme.textTheme.bodyLarge!.copyWith(
      fontSize: textScaler.scale(settings.fontSize),
      height: settings.lineHeight,
      fontWeight: MediaQuery.boldTextOf(context) ? FontWeight.bold : null,
      fontFamily: serif ? 'serif' : null,
      fontFamilyFallback: serif
          ? const ['Georgia', 'Songti SC', 'Noto Serif CJK SC', 'SimSun']
          : null,
    );
    final titleStyle = bodyStyle.copyWith(
      fontSize: textScaler.scale(settings.fontSize + 6),
      height: 1.35,
      fontWeight: FontWeight.w700,
    );
    _updateLayout(
      ContentPaginator(
        pageSize: Size(
          (constraints.maxWidth - margins.horizontal).clamp(80, _maxTextWidth),
          math.max(80, constraints.maxHeight - margins.vertical),
        ),
        titleStyle: titleStyle,
        bodyStyle: bodyStyle,
        textDirection: Directionality.of(context),
        locale: Localizations.maybeLocaleOf(context),
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _handlePointerDown,
          onPointerUp: (event) => _handlePointerUp(event, constraints.maxWidth),
          onPointerCancel: (_) => _tapDown = null,
          child: PageView.builder(
            // A new controller needs a new scroll position.
            key: ObjectKey(_pageController),
            controller: _pageController,
            itemCount: _pageCount,
            onPageChanged: _handlePageChanged,
            itemBuilder: (context, index) =>
                _buildPage(_pageAt(index), margins),
          ),
        ),
        Positioned(
          left: margins.left,
          right: margins.right,
          bottom: safeArea.bottom,
          height: _footerHeight,
          child: _buildFooter(theme),
        ),
        Align(
          alignment: Alignment.topCenter,
          child: _Reveal(
            visible: _showControls,
            hiddenOffset: const Offset(0, -1),
            child: _buildTopBar(theme),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: _Reveal(
            visible: _showControls,
            hiddenOffset: const Offset(0, 1),
            child: _buildBottomBar(context),
          ),
        ),
      ],
    );
  }

  Widget _buildPage(ReaderPage page, EdgeInsets margins) {
    return SelectionArea(
      onSelectionChanged: (content) =>
          _hasSelection = content != null && content.plainText.isNotEmpty,
      child: Padding(
        padding: margins,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxTextWidth),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (page.showsTitle) ...[
                  Text(
                    widget.content.chapters[page.chapterIndex].title,
                    style: _paginator.titleStyle,
                    textScaler: TextScaler.noScaling,
                  ),
                  const SizedBox(height: ContentPaginator.titleSpacing),
                ],
                for (final item in page.items)
                  _PageItemView(item: item, paginator: _paginator),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Always visible. Screen readers use it to reach the controls.
  Widget _buildFooter(ThemeData theme) {
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Semantics(
      container: true,
      button: true,
      onTapHint: _showControls ? '隐藏工具栏' : '显示工具栏',
      onTap: _toggleControls,
      child: IgnorePointer(
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.5,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _entryTitle(_entryOnPage(_currentPage)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
              const SizedBox(width: 16),
              Text(
                switch (_layout) {
                  null => _percentage(_fractionOf(_position)),
                  final layout => '${_currentPage + 1} / ${layout.pageCount} 页',
                },
                key: const Key('reader-page-indicator'),
                style: style,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _percentage(double fraction) => '${(fraction * 100).floor()}%';

  Widget _buildTopBar(ThemeData theme) {
    return _ControlBar(
      border: Border(
        bottom: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 20, 8),
          child: Row(
            children: [
              const BackButton(),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.content.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.content.author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = _layout;
    final sliderValue = _sliderValue;
    final double value;
    final double maxValue;
    final int shownEntry;
    final String progress;
    if (layout != null) {
      maxValue = math.max(1, layout.pageCount - 1).toDouble();
      value = (sliderValue ?? _currentPage.toDouble()).clamp(0, maxValue);
      shownEntry = _entryOnPage(value.round());
      progress = '${value.round() + 1} / ${layout.pageCount}';
    } else {
      maxValue = 1;
      value = sliderValue ?? _fractionOf(_position);
      progress = _percentage(value);
      if (sliderValue == null) {
        shownEntry = _entryOnPage(_currentPage);
      } else {
        final target = _positionAt(sliderValue);
        shownEntry = _lastEntryBefore(target.chapter, target.offset + 1);
      }
    }
    final page = _pageAt(_currentPage);
    final previousEntry = _lastEntryBefore(page.chapterIndex, page.startOffset);
    final nextEntry = _entryOnPage(_currentPage) + 1;
    return _ControlBar(
      border: Border(top: BorderSide(color: colors.outlineVariant)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _entryTitle(shownEntry),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Text(
                      progress,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  IconButton(
                    onPressed: previousEntry >= 0
                        ? () => _jumpTo(_positionOf(_toc[previousEntry]))
                        : null,
                    tooltip: '上一章',
                    icon: const Icon(AppIcons.back, size: 20),
                  ),
                  Expanded(
                    child: Slider(
                      value: value,
                      max: maxValue,
                      semanticFormatterCallback: (value) => layout == null
                          ? _percentage(value)
                          : '第 ${value.round() + 1} 页',
                      onChanged: layout?.pageCount == 1
                          ? null
                          : (value) => setState(() => _sliderValue = value),
                      onChangeEnd: _handleSliderEnd,
                    ),
                  ),
                  IconButton(
                    onPressed: nextEntry < _toc.length
                        ? () => _jumpTo(_positionOf(_toc[nextEntry]))
                        : null,
                    tooltip: '下一章',
                    icon: const Icon(AppIcons.forward, size: 20),
                  ),
                ],
              ),
              Row(
                children: [
                  _ControlButton(
                    icon: AppIcons.contents,
                    label: '目录',
                    onPressed: () => _showContents(context),
                  ),
                  _ControlButton(
                    icon: AppIcons.undo,
                    label: '返回原处',
                    onPressed: _returnPosition == null ? null : _returnFromJump,
                  ),
                  _ControlButton(
                    icon: AppIcons.textSize,
                    label: '显示设置',
                    onPressed: () => _showSettings(context),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Slides the controls in and out without moving the text.
class _Reveal extends StatelessWidget {
  const _Reveal({
    required this.visible,
    required this.hiddenOffset,
    required this.child,
  });

  final bool visible;
  final Offset hiddenOffset;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: ExcludeFocus(
        excluding: !visible,
        child: ExcludeSemantics(
          excluding: !visible,
          child: AnimatedSlide(
            offset: visible ? Offset.zero : hiddenOffset,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: child,
          ),
        ),
      ),
    );
  }
}

class _ControlBar extends StatelessWidget {
  const _ControlBar({required this.border, required this.child});

  final Border border;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      shape: border,
      child: SizedBox(width: double.infinity, child: child),
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = onPressed == null
        ? colors.onSurface.withValues(alpha: 0.32)
        : colors.onSurface;
    return Expanded(
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 22, color: color),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ContentsSheet extends StatefulWidget {
  const _ContentsSheet({
    required this.entries,
    required this.currentIndex,
    required this.pages,
  });

  final List<ReflowableTocEntry> entries;
  final int currentIndex;

  /// The page of each entry, counted from 0. Null while the book is still
  /// being laid out.
  final List<int>? pages;

  @override
  State<_ContentsSheet> createState() => _ContentsSheetState();
}

class _ContentsSheetState extends State<_ContentsSheet> {
  ScrollController? _scrollController;

  @override
  void dispose() {
    _scrollController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // Room for two lines. The fixed height makes long lists open in place.
    final itemHeight = math.max(
      52.0,
      MediaQuery.textScalerOf(context).scale(14) * 1.35 * 2 + 12,
    );
    // Open near the current entry, with a few earlier ones visible.
    _scrollController ??= ScrollController(
      initialScrollOffset: math.max(0, widget.currentIndex - 3) * itemHeight,
    );
    return AppSheet(
      title: '目录',
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Scrollbar(
          controller: _scrollController,
          child: ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.only(bottom: 12),
            itemExtent: itemHeight,
            itemCount: widget.entries.length,
            itemBuilder: (context, index) {
              final entry = widget.entries[index];
              final selected = index == widget.currentIndex;
              final page = widget.pages?[index];
              return ListTile(
                selected: selected,
                selectedTileColor: colors.primary.withValues(alpha: 0.1),
                minVerticalPadding: 0,
                contentPadding: EdgeInsetsDirectional.only(
                  start: 20 + 16.0 * math.min(entry.level, 4),
                  end: 20,
                ),
                title: Text(
                  entry.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.35,
                    fontWeight: selected || entry.level == 0
                        ? FontWeight.w700
                        : FontWeight.w400,
                  ),
                ),
                trailing: page == null
                    ? null
                    : Text(
                        '${page + 1}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: selected
                              ? colors.primary
                              : colors.onSurfaceVariant,
                        ),
                      ),
                onTap: () => Navigator.pop(context, entry),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PageItemView extends StatelessWidget {
  const _PageItemView({required this.item, required this.paginator});

  final PageItem item;
  final ContentPaginator paginator;

  @override
  Widget build(BuildContext context) {
    final block = item.block;
    return Padding(
      padding: EdgeInsetsDirectional.only(
        top: item.spacingBefore,
        start: block is TextBlock ? paginator.indentFor(block) : 0,
      ),
      child: switch (block) {
        TextBlock() => _buildText(block),
        ImageBlock() => Center(child: _buildImage(context, block)),
        RuleBlock() => Divider(
          height: ContentPaginator.ruleHeight,
          thickness: ContentPaginator.ruleHeight,
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      },
    );
  }

  Widget _buildText(TextBlock block) {
    final span = paginator.spanFor(block, item.start, item.end);
    final alignment = paginator.alignmentFor(block);
    final text = span.text;
    if (text != null) {
      return Text(
        text,
        style: span.style,
        textAlign: alignment,
        textScaler: TextScaler.noScaling,
      );
    }
    return Text.rich(
      TextSpan(children: span.children),
      style: span.style,
      textAlign: alignment,
      textScaler: TextScaler.noScaling,
    );
  }

  Widget _buildImage(BuildContext context, ImageBlock block) {
    final image = block.image;
    final displayedPixels =
        (item.size.width * MediaQuery.devicePixelRatioOf(context)).ceil();
    return Image.memory(
      image.bytes,
      width: item.size.width,
      height: item.size.height,
      fit: BoxFit.contain,
      // Decode large scans at the size they are displayed to save memory.
      cacheWidth: displayedPixels < image.width ? displayedPixels : null,
      semanticLabel: block.description.isEmpty ? null : block.description,
      errorBuilder: (context, error, stackTrace) => SizedBox.fromSize(
        size: item.size,
        child: const Center(child: Icon(AppIcons.image)),
      ),
    );
  }
}
