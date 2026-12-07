import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';

import '../models/ebook.dart';
import '../services/reading_progress_store.dart';
import '../theme/app_icons.dart';
import '../widgets/app_sheet.dart';

class PdfReaderScreen extends StatefulWidget {
  const PdfReaderScreen({super.key, required this.book});

  final Ebook book;

  @override
  State<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

class _PdfReaderScreenState extends State<PdfReaderScreen> {
  final PdfViewerController _controller = PdfViewerController();
  Future<ReadingProgressStore>? _progressStore;
  Future<void> _saveQueue = Future<void>.value();
  int _currentPage = 1;
  int _totalPages = 0;
  int? _pendingRestoredPage;
  bool _progressRestored = false;
  double _zoom = 1;
  double? _sliderPage;

  Future<ReadingProgressStore> _store() async {
    return _progressStore ??= ReadingProgressStore.create();
  }

  Future<void> _handleDocumentLoaded(int totalPages) async {
    if (!mounted) return;
    setState(() => _totalPages = totalPages);

    final store = await _store();
    final page = store.pdfPage(widget.book.fileName).clamp(1, _totalPages);
    await store.savePdfTotalPages(
      fileName: widget.book.fileName,
      totalPages: totalPages,
    );
    if (!mounted) return;

    setState(() => _currentPage = page);
    if (page > 1) {
      _pendingRestoredPage = page;
      _controller.jumpToPage(page);
    } else {
      _progressRestored = true;
    }
  }

  Future<void> _writeProgress(int page, int totalPages) async {
    final store = await _store();
    await store.savePdf(
      fileName: widget.book.fileName,
      page: page,
      totalPages: totalPages,
    );
  }

  void _queueProgressSave() {
    if (!_progressRestored) return;
    final page = _currentPage;
    final totalPages = _totalPages;
    _saveQueue = _saveQueue
        .then((_) => _writeProgress(page, totalPages))
        .catchError((Object error, StackTrace stackTrace) {
          debugPrint('保存 PDF 阅读进度失败：$error');
        });
  }

  void _changeZoom(double delta) {
    setState(() {
      _zoom = (_zoom + delta).clamp(0.75, 3);
      _controller.zoomLevel = _zoom;
    });
  }

  Future<void> _showPagePicker() async {
    final page = await showAppSheet<int>(
      context,
      builder: (_) =>
          _PagePicker(currentPage: _currentPage, totalPages: _totalPages),
    );
    if (page != null && page >= 1 && page <= _totalPages) {
      _controller.jumpToPage(page);
    }
  }

  @override
  void dispose() {
    _queueProgressSave();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 4,
        title: Text(
          widget.book.displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        actions: [
          IconButton(
            onPressed: _zoom > 0.75 ? () => _changeZoom(-0.25) : null,
            tooltip: '缩小',
            icon: const Icon(AppIcons.minus),
          ),
          IconButton(
            onPressed: _zoom < 3 ? () => _changeZoom(0.25) : null,
            tooltip: '放大',
            icon: const Icon(AppIcons.add),
          ),
        ],
      ),
      body: SfPdfViewer.file(
        widget.book.file,
        controller: _controller,
        canShowScrollHead: true,
        canShowScrollStatus: true,
        enableTextSelection: true,
        onDocumentLoaded: (details) {
          _handleDocumentLoaded(details.document.pages.count);
        },
        onDocumentLoadFailed: (details) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('PDF 加载失败：${details.description}')),
          );
        },
        onPageChanged: (details) {
          setState(() => _currentPage = details.newPageNumber);
          if (_pendingRestoredPage case final restoredPage?) {
            if (details.newPageNumber == restoredPage) {
              _pendingRestoredPage = null;
              _progressRestored = true;
              _queueProgressSave();
            }
            return;
          }
          _queueProgressSave();
        },
      ),
      bottomNavigationBar: _totalPages == 0 ? null : _buildBottomBar(context),
    );
  }

  Widget _buildBottomBar(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final shownPage = _sliderPage?.round() ?? _currentPage;
    return Material(
      color: colors.surface,
      shape: Border(top: BorderSide(color: colors.outlineVariant)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: _currentPage > 1
                        ? _controller.previousPage
                        : null,
                    tooltip: '上一页',
                    icon: const Icon(AppIcons.back, size: 20),
                  ),
                  Expanded(
                    child: Slider(
                      value: (_sliderPage ?? _currentPage.toDouble()).clamp(
                        1,
                        _totalPages.toDouble(),
                      ),
                      min: 1,
                      max: math.max(2, _totalPages).toDouble(),
                      semanticFormatterCallback: (value) =>
                          '第 ${value.round()} 页',
                      onChanged: _totalPages > 1
                          ? (value) => setState(() => _sliderPage = value)
                          : null,
                      onChangeEnd: (value) {
                        setState(() => _sliderPage = null);
                        _controller.jumpToPage(value.round());
                      },
                    ),
                  ),
                  IconButton(
                    onPressed: _currentPage < _totalPages
                        ? _controller.nextPage
                        : null,
                    tooltip: '下一页',
                    icon: const Icon(AppIcons.forward, size: 20),
                  ),
                ],
              ),
              Tooltip(
                message: '跳转页面',
                child: TextButton(
                  onPressed: _showPagePicker,
                  style: TextButton.styleFrom(
                    foregroundColor: colors.onSurfaceVariant,
                  ),
                  child: Text('$shownPage / $_totalPages 页'),
                ),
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
