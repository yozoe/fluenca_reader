import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';

import '../models/ebook.dart';
import '../models/reading_settings.dart';
import '../services/reading_progress_store.dart';
import '../theme/app_icons.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_sheet.dart';
import '../widgets/contents_sheet.dart';
import '../widgets/reader_controls.dart';
import '../widgets/reading_settings_sheet.dart';

/// An outline entry that leads somewhere. [top] is the distance from the top of
/// the page in PDF points.
typedef _Bookmark = ({String title, int level, int page, double? top});

class PdfReaderScreen extends StatefulWidget {
  const PdfReaderScreen({
    super.key,
    required this.book,
    this.title,
    this.author,
  });

  final Ebook book;
  final String? title;
  final String? author;

  @override
  State<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

class _PdfReaderScreenState extends State<PdfReaderScreen> {
  static const _footerHeight = 36.0;
  static const _pageMargin = 4.0;
  static const _maxZoom = 8.0;
  static const _zoomStep = 1.25;

  /// How far from a word a long press may land, in pixels on the screen.
  static const _wordReach = 24.0;

  final _controller = PdfViewerController();
  final _settings = ValueNotifier(const ReadingSettings());
  ReadingProgressStore? _store;
  Future<void> _saveQueue = Future<void>.value();

  List<_Bookmark> _outline = const [];
  int _currentPage = 1;

  /// 0 until the document is ready.
  int _totalPages = 0;
  double? _sliderPage;

  /// Where the reader was before jumping, in the viewer's coordinates.
  ({Offset offset, int page})? _returnPosition;
  int _turnsSinceJump = 0;

  bool _showControls = true;
  bool _hasSelection = false;

  String get _title => widget.title ?? widget.book.displayName;

  @override
  void initState() {
    super.initState();
    _restoreProgress();
  }

  Future<void> _restoreProgress() async {
    final store = await ReadingProgressStore.create();
    if (!mounted) return;
    setState(() {
      _store = store;
      _settings.value = store.readingSettings;
      _currentPage = math.max(1, store.pdfPage(widget.book.fileName));
    });
  }

  @override
  void dispose() {
    _saveProgress();
    _settings.dispose();
    super.dispose();
  }

  // Progress

  void _enqueueSave(Future<void> Function(ReadingProgressStore store) save) {
    final store = _store;
    if (store == null) return;
    _saveQueue = _saveQueue.then((_) => save(store)).catchError((Object error) {
      debugPrint('保存 PDF 阅读进度失败：$error');
    });
  }

  void _saveProgress() {
    if (_totalPages == 0) return;
    final page = _currentPage;
    final totalPages = _totalPages;
    _enqueueSave(
      (store) => store.savePdf(
        fileName: widget.book.fileName,
        page: page,
        totalPages: totalPages,
      ),
    );
  }

  // Document

  int _initialPage(PdfDocument document, PdfViewerController controller) =>
      _currentPage.clamp(1, document.pages.length);

  Future<void> _handleReady(
    PdfDocument document,
    PdfViewerController controller,
  ) async {
    setState(() {
      _totalPages = document.pages.length;
      _currentPage = _currentPage.clamp(1, _totalPages);
    });
    _saveProgress();
    // The viewer centers pages that are shorter than the screen.
    unawaited(_goTo(_currentPage));
    try {
      final nodes = await document.loadOutline();
      if (!mounted) return;
      setState(() => _outline = _flatten(nodes, document.pages).toList());
    } on Object catch (error) {
      // The book can be read without its contents.
      debugPrint('读取 PDF 目录失败：$error');
    }
  }

  static Iterable<_Bookmark> _flatten(
    List<PdfOutlineNode> nodes,
    List<PdfPage> pages, [
    int level = 0,
  ]) sync* {
    for (final node in nodes) {
      final target = _targetOf(node.dest, pages);
      final title = node.title
          .replaceAll(RegExp(r'[\s\x00-\x1f]+'), ' ')
          .trim();
      final listed = target != null && title.isNotEmpty;
      if (listed) {
        yield (title: title, level: level, page: target.page, top: target.top);
      }
      yield* _flatten(node.children, pages, listed ? level + 1 : level);
    }
  }

  static ({int page, double? top})? _targetOf(
    PdfDest? dest,
    List<PdfPage> pages,
  ) {
    if (dest == null || dest.pageNumber < 1 || dest.pageNumber > pages.length) {
      return null;
    }
    final params = dest.params ?? const [];
    final y = switch (dest.command) {
      PdfDestCommand.xyz => params.elementAtOrNull(1),
      PdfDestCommand.fitH || PdfDestCommand.fitBH => params.firstOrNull,
      _ => null,
    };
    return (
      page: dest.pageNumber,
      top: y == null ? null : pages[dest.pageNumber - 1].height - y,
    );
  }

  void _handlePageChanged(int? page) {
    if (!mounted || page == null || page == _currentPage) return;
    setState(() {
      _currentPage = page;
      // After a few pages the reader has settled at the new place.
      if (++_turnsSinceJump >= 5) _returnPosition = null;
    });
    _saveProgress();
  }

  // Navigation

  /// Shows [page] from [top] on, without changing the zoom.
  Future<void> _goTo(
    int page, {
    double? top,
    Duration duration = Duration.zero,
  }) {
    final rect = _controller.layout.pageLayouts[page - 1];
    final pageHeight = _controller.pages[page - 1].height;
    final y = top == null || top <= 0 || top >= pageHeight
        ? 0.0
        : top / pageHeight * rect.height;
    return _goToOffset(
      Offset(_controller.visibleRect.left, rect.top + y - _pageMargin),
      page,
      duration,
    );
  }

  Future<void> _goToOffset(Offset offset, int page, Duration duration) async {
    await _controller.goToPosition(documentOffset: offset, duration: duration);
    // The last pages cannot reach the top of the screen, so say which is meant.
    if (mounted) _controller.setCurrentPageNumber(page);
  }

  void _jumpTo(int page, {double? top}) {
    setState(() {
      _returnPosition ??= (
        offset: _controller.visibleRect.topLeft,
        page: _currentPage,
      );
      _turnsSinceJump = 0;
    });
    _goTo(page, top: top);
  }

  void _turnPage(int delta) =>
      _goTo(_currentPage + delta, duration: const Duration(milliseconds: 200));

  void _returnFromJump() {
    final position = _returnPosition;
    if (position == null) return;
    setState(() => _returnPosition = null);
    _goToOffset(position.offset, position.page, Duration.zero);
  }

  void _handleLink(PdfLink link) {
    final target = _targetOf(link.dest, _controller.pages);
    if (target == null) {
      _toggleControls();
    } else {
      _jumpTo(target.page, top: target.top);
    }
  }

  void _zoomBy(double factor) => _controller.setZoom(
    _controller.centerPosition,
    (_controller.currentZoom * factor).clamp(_controller.minScale, _maxZoom),
  );

  // Input

  void _toggleControls() => setState(() => _showControls = !_showControls);

  bool _handleTap(
    BuildContext context,
    PdfViewerController controller,
    PdfViewerGeneralTapHandlerDetails details,
  ) {
    switch (details.type) {
      case PdfViewerGeneralTapType.tap when !_hasSelection:
        _toggleControls();
        return true;
      case PdfViewerGeneralTapType.doubleTap:
        final fit = controller.coverScale;
        controller.zoomOnLocalPosition(
          localPosition: details.localPosition,
          newZoom: controller.currentZoom > fit * 1.05 ? fit : fit * 2,
        );
        return true;
      case PdfViewerGeneralTapType.longPress
          when details.tapOn != PdfViewerPart.selectedText:
        _selectWordNear(details.documentPosition);
        return true;
      default:
        return false;
    }
  }

  /// Fingers often land between two words or lines, so take the nearest word.
  Future<void> _selectWordNear(Offset position) async {
    final index = _controller.layout.pageLayouts.indexWhere(
      (rect) => rect.contains(position),
    );
    if (index < 0) return;
    final page = _controller.pages[index];
    final text = await page.loadStructuredText();
    if (!mounted) return;
    final pageRect = _controller.layout.pageLayouts[index];
    Rect? nearest;
    var shortest = _wordReach / _controller.currentZoom;
    for (final fragment in text.fragments) {
      if (fragment.text.trim().isEmpty) continue;
      final rect = fragment.bounds.toRectInDocument(
        page: page,
        pageRect: pageRect,
      );
      final distance = Offset(
        math.max(0, (position.dx - rect.center.dx).abs() - rect.width / 2),
        math.max(0, (position.dy - rect.center.dy).abs() - rect.height / 2),
      ).distance;
      if (distance < shortest) {
        shortest = distance;
        nearest = rect;
      }
    }
    if (nearest == null) return;
    HapticFeedback.selectionClick();
    await _controller.textSelectionDelegate.selectWord(nearest.center);
  }

  void _handleDrag(ScaleUpdateDetails details) {
    if (_showControls && (details.focalPointDelta != Offset.zero)) {
      setState(() => _showControls = false);
    }
  }

  void _handleSelection(PdfTextSelection selection) =>
      _hasSelection = selection.hasSelectedText;

  static void _limitMenu(
    PdfViewerContextMenuBuilderParams params,
    List<ContextMenuButtonItem> items,
  ) {
    final copy = items
        .where((item) => item.type == ContextMenuButtonType.copy)
        .map((item) => item.copyWith(label: '复制'))
        .toList();
    items
      ..clear()
      ..addAll(copy);
  }

  // Sheets

  int _bookmarkOn(int page) =>
      _outline.lastIndexWhere((bookmark) => bookmark.page <= page);

  Future<void> _showContents(BuildContext context) async {
    final selected = await showAppSheet<int>(
      context,
      builder: (_) => ContentsSheet(
        entries: [
          for (final (:title, :level, :page, top: _) in _outline)
            (title: title, level: level, page: page),
        ],
        currentIndex: _bookmarkOn(_currentPage),
      ),
    );
    if (selected == null || !mounted) return;
    final bookmark = _outline[selected];
    _jumpTo(bookmark.page, top: bookmark.top);
    setState(() => _showControls = false);
  }

  Future<void> _showPagePicker(BuildContext context) async {
    final page = await showAppSheet<int>(
      context,
      builder: (_) =>
          _PagePicker(currentPage: _currentPage, totalPages: _totalPages),
    );
    if (page != null && mounted) _jumpTo(page);
  }

  void _showSettings(BuildContext context) {
    // Keep the page visible, so that changes can be judged right away.
    setState(() => _showControls = false);
    showAppSheet<void>(
      context,
      barrierColor: Colors.transparent,
      builder: (_) => ReadingSettingsSheet(
        settings: _settings,
        hasTextOptions: false,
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
    final readingTheme = _settings.value.theme;
    final theme = themeForReading(readingTheme);
    final colors = theme.colorScheme;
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
          // Sets the pages apart.
          backgroundColor: readingTheme == ReadingTheme.dark
              ? colors.surfaceContainerLowest
              : colors.surfaceContainerHighest,
          resizeToAvoidBottomInset: false,
          body: _store == null ? null : Builder(builder: _buildReader),
        ),
      ),
    );
  }

  Widget _buildReader(BuildContext context) {
    final safeArea = MediaQuery.viewPaddingOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          left: safeArea.left,
          top: safeArea.top,
          right: safeArea.right,
          bottom: safeArea.bottom + _footerHeight,
          child: _buildViewer(context),
        ),
        if (_totalPages > 0)
          Positioned(
            left: safeArea.left + 20,
            right: safeArea.right + 20,
            bottom: safeArea.bottom,
            height: _footerHeight,
            child: ReaderFooter(
              title: _titleOn(_currentPage),
              progress: '$_currentPage / $_totalPages 页',
              controlsVisible: _showControls,
              onTap: _toggleControls,
            ),
          ),
        Align(
          alignment: Alignment.topCenter,
          child: Reveal(
            visible: _showControls,
            hiddenOffset: const Offset(0, -1),
            child: ReaderTopBar(
              title: _title,
              author: widget.author,
              actions: [
                if (_totalPages > 0)
                  // Follows pinching as well as the buttons.
                  ListenableBuilder(
                    listenable: _controller,
                    builder: (context, _) => _buildZoomButtons(),
                  ),
              ],
            ),
          ),
        ),
        if (_totalPages > 0)
          Align(
            alignment: Alignment.bottomCenter,
            child: Reveal(
              visible: _showControls,
              hiddenOffset: const Offset(0, 1),
              child: _buildBottomBar(context),
            ),
          ),
      ],
    );
  }

  String _titleOn(int page) {
    final index = _bookmarkOn(page);
    return index < 0 ? _title : _outline[index].title;
  }

  Widget _buildViewer(BuildContext context) {
    final theme = Theme.of(context);
    final hasTouch = switch (theme.platform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => false,
    };
    final filter = switch (_settings.value.theme) {
      ReadingTheme.dark => _darkFilter,
      ReadingTheme.paper => _paperFilter,
      ReadingTheme.light => null,
    };
    return Theme(
      data: theme.copyWith(
        textSelectionTheme: TextSelectionThemeData(
          selectionColor: theme.colorScheme.primary.withValues(alpha: 0.4),
        ),
      ),
      child: PdfViewer.file(
        widget.book.file.path,
        controller: _controller,
        params: PdfViewerParams(
          backgroundColor: Colors.transparent,
          margin: _pageMargin,
          pageDropShadow: null,
          sizeDelegateProvider: const PdfViewerSizeDelegateProviderLegacy(
            maxScale: _maxZoom,
          ),
          calculateInitialPageNumber: _initialPage,
          onViewerReady: _handleReady,
          onPageChanged: _handlePageChanged,
          onGeneralTap: _handleTap,
          onInteractionUpdate: _handleDrag,
          customizeContextMenuItems: _limitMenu,
          textSelectionParams: PdfTextSelectionParams(
            showContextMenuAutomatically: hasTouch,
            magnifier: PdfViewerSelectionMagnifierParams(enabled: hasTouch),
            onTextSelectionChange: _handleSelection,
            buildSelectionHandle: _buildSelectionHandle,
          ),
          linkHandlerParams: PdfLinkHandlerParams(
            onLinkTap: _handleLink,
            linkColor: Colors.transparent,
            enableAutoLinkDetection: false,
          ),
          // The page is drawn between these two.
          pageBackgroundPaintCallbacks: [
            if (filter != null)
              (canvas, page, _) =>
                  canvas.saveLayer(page, Paint()..colorFilter = filter),
          ],
          pagePaintCallbacks: [
            if (filter != null) (canvas, _, _) => canvas.restore(),
          ],
          loadingBannerBuilder: (_, _, _) =>
              const Center(child: CircularProgressIndicator()),
          errorBannerBuilder: (_, error, _, _) => AppEmptyState(
            icon: AppIcons.error,
            title: '无法打开这本书',
            message: error is PdfPasswordException
                ? '这个 PDF 设有密码，暂不支持打开。'
                : '文件可能已损坏。（$error）',
          ),
        ),
      ),
    );
  }

  static final _paperFilter = ColorFilter.mode(
    themeForReading(ReadingTheme.paper).colorScheme.surfaceContainerLowest,
    BlendMode.modulate,
  );

  /// Turns white paper into a dark gray and black text into a light one, but
  /// keeps the hues of pictures.
  static final _darkFilter = () {
    const background = 0x1E;
    const text = 0xDC;
    const scale = (text - background) / 255;
    // Inverts colors and turns their hues back by half a circle.
    return const ColorFilter.matrix([
      0.574 * scale, -1.430 * scale, -0.144 * scale, 0, text * 1.0, //
      -0.426 * scale, -0.430 * scale, -0.144 * scale, 0, text * 1.0, //
      -0.426 * scale, -1.430 * scale, 0.856 * scale, 0, text * 1.0, //
      0, 0, 0, 1, 0,
    ]);
  }();

  static Widget _buildSelectionHandle(
    BuildContext context,
    PdfTextSelectionAnchor anchor,
    PdfViewerTextSelectionAnchorHandleState state,
  ) {
    const radius = Radius.circular(11);
    final isStart = anchor.type == PdfTextSelectionAnchorType.a;
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary,
        // The sharp corner points at the text.
        borderRadius: isStart
            ? const BorderRadius.all(radius).copyWith(bottomRight: Radius.zero)
            : const BorderRadius.all(radius).copyWith(topLeft: Radius.zero),
      ),
    );
  }

  Widget _buildZoomButtons() {
    final zoom = _controller.currentZoom;
    return Row(
      children: [
        IconButton(
          onPressed: zoom > _controller.minScale * 1.01
              ? () => _zoomBy(1 / _zoomStep)
              : null,
          tooltip: '缩小',
          icon: const Icon(AppIcons.minus),
        ),
        IconButton(
          onPressed: zoom < _maxZoom * 0.99 ? () => _zoomBy(_zoomStep) : null,
          tooltip: '放大',
          icon: const Icon(AppIcons.add),
        ),
      ],
    );
  }

  Widget _buildBottomBar(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final shownPage = _sliderPage?.round() ?? _currentPage;
    return ControlBar(
      border: Border(top: BorderSide(color: colors.outlineVariant)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _titleOn(shownPage),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  Tooltip(
                    message: '跳转页面',
                    child: TextButton(
                      onPressed: () => _showPagePicker(context),
                      child: Text('$shownPage / $_totalPages'),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  IconButton(
                    onPressed: _currentPage > 1 ? () => _turnPage(-1) : null,
                    tooltip: '上一页',
                    icon: const Icon(AppIcons.back, size: 20),
                  ),
                  Expanded(
                    child: Slider(
                      value: shownPage.toDouble(),
                      min: 1,
                      max: math.max(2, _totalPages).toDouble(),
                      semanticFormatterCallback: (value) =>
                          '第 ${value.round()} 页',
                      onChanged: _totalPages > 1
                          ? (value) => setState(() => _sliderPage = value)
                          : null,
                      onChangeEnd: (value) {
                        _sliderPage = null;
                        _jumpTo(value.round());
                      },
                    ),
                  ),
                  IconButton(
                    onPressed: _currentPage < _totalPages
                        ? () => _turnPage(1)
                        : null,
                    tooltip: '下一页',
                    icon: const Icon(AppIcons.forward, size: 20),
                  ),
                ],
              ),
              Row(
                children: [
                  ControlButton(
                    icon: AppIcons.contents,
                    label: '目录',
                    onPressed: _outline.isEmpty
                        ? null
                        : () => _showContents(context),
                  ),
                  ControlButton(
                    icon: AppIcons.undo,
                    label: '返回原处',
                    onPressed: _returnPosition == null ? null : _returnFromJump,
                  ),
                  ControlButton(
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

class _PagePicker extends StatefulWidget {
  const _PagePicker({required this.currentPage, required this.totalPages});

  final int currentPage;
  final int totalPages;

  @override
  State<_PagePicker> createState() => _PagePickerState();
}

class _PagePickerState extends State<_PagePicker> {
  late final _controller = TextEditingController(text: '${widget.currentPage}')
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: '${widget.currentPage}'.length,
    );
  bool _invalid = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final page = int.tryParse(_controller.text.trim());
    if (page == null || page < 1 || page > widget.totalPages) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.pop(context, page);
  }

  @override
  Widget build(BuildContext context) {
    final range = '1–${widget.totalPages}';
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: AppSheet(
        title: '跳转到页面',
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _controller,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  helperText: '范围：$range',
                  errorText: _invalid ? '请输入 $range 之间的页码' : null,
                ),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: _submit, child: const Text('跳转')),
            ],
          ),
        ),
      ),
    );
  }
}
