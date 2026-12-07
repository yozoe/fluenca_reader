import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models/ebook.dart';
import '../services/book_metadata_service.dart';
import '../services/ebook_library_service.dart';
import '../services/reading_progress_store.dart';
import '../theme/app_icons.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_sheet.dart';
import '../widgets/book_cover.dart';
import 'book_opening_screen.dart';
import 'pdf_reader_screen.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, this.libraryService});

  final EbookLibraryService? libraryService;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  late final EbookLibraryService _libraryService;
  static const _metadataService = BookMetadataService();
  ReadingProgressStore? _progressStore;
  List<Ebook> _books = const [];
  final Map<String, BookMetadata> _metadata = {};
  bool _loading = true;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    _libraryService = widget.libraryService ?? EbookLibraryService();
    _loadBooks();
  }

  Future<void> _loadBooks() async {
    try {
      final store = _progressStore ?? await ReadingProgressStore.create();
      final books = await _libraryService.loadBooks();
      final lastOpened = {
        for (final book in books) book: store.lastOpened(book.fileName),
      };
      // Recently read books first, the others by name.
      books.sort((a, b) {
        final timeA = lastOpened[a];
        final timeB = lastOpened[b];
        if (timeA != null && timeB != null) return timeB.compareTo(timeA);
        if (timeA != null) return -1;
        if (timeB != null) return 1;
        return a.fileName.toLowerCase().compareTo(b.fileName.toLowerCase());
      });
      if (!mounted) return;
      setState(() {
        _progressStore = store;
        _books = books;
        _loading = false;
      });
      await _loadMetadata(books);
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showMessage('书架加载失败：$error', isError: true);
    }
  }

  Future<void> _loadMetadata(List<Ebook> books) async {
    for (final book in books) {
      final key = book.file.path;
      if (_metadata.containsKey(key)) continue;
      final metadata = await _metadataService.load(book);
      if (!mounted) return;
      setState(() => _metadata[key] = metadata);
    }
  }

  String _titleOf(Ebook book) =>
      _metadata[book.file.path]?.title ?? book.displayName;

  Future<void> _importBooks() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final result = await FilePicker.pickFiles(
        dialogTitle: '选择电子书',
        type: FileType.custom,
        allowedExtensions: const ['epub', 'pdf', 'mobi'],
        allowMultiple: true,
      );
      if (result == null) return;

      var imported = 0;
      final failures = <String>[];
      for (final selected in result.files) {
        if (selected.path == null) {
          failures.add(selected.name);
          continue;
        }
        try {
          await _libraryService.importFile(
            File(selected.path!),
            preferredName: selected.name,
          );
          imported++;
        } catch (_) {
          failures.add(selected.name);
        }
      }

      await _loadBooks();
      if (!mounted) return;
      if (failures.isEmpty) {
        _showMessage('已导入 $imported 本电子书');
      } else {
        _showMessage('已导入 $imported 本，${failures.length} 本失败', isError: true);
      }
    } catch (error) {
      if (mounted) _showMessage('导入失败：$error', isError: true);
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _openBook(Ebook book) async {
    await _progressStore?.markOpened(book.fileName);
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => book.type == EbookType.pdf
            ? PdfReaderScreen(book: book)
            : BookOpeningScreen(
                book: book,
                title: _titleOf(book),
                cover: _metadata[book.file.path]?.cover,
              ),
      ),
    );
    await _loadBooks();
  }

  Future<void> _showBookMenu(Ebook book) async {
    final action = await showAppSheet<Future<void> Function(Ebook)>(
      context,
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return AppSheet(
          title: _titleOf(book),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                leading: const Icon(AppIcons.book),
                title: const Text('打开'),
                onTap: () => Navigator.pop(context, _openBook),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                leading: const Icon(AppIcons.delete),
                title: const Text('删除'),
                iconColor: colors.error,
                textColor: colors.error,
                onTap: () => Navigator.pop(context, _deleteBook),
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
    if (action != null && mounted) await action(book);
  }

  Future<void> _deleteBook(Ebook book) async {
    final confirmed = await confirmDangerousAction(
      context,
      title: '删除电子书？',
      message: '“${_titleOf(book)}”和它的阅读进度将从本应用中删除。',
      confirmLabel: '删除',
    );
    if (!confirmed) return;

    try {
      await _libraryService.deleteBook(book);
      await _metadataService.remove(book);
      _metadata.remove(book.file.path);
      await _progressStore?.removeFor(book.fileName);
      await _loadBooks();
    } catch (error) {
      if (mounted) _showMessage('删除失败：$error', isError: true);
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    final colors = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: isError ? TextStyle(color: colors.onError) : null,
        ),
        backgroundColor: isError ? colors.error : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Text('书架', style: Theme.of(context).textTheme.headlineSmall),
      ),
      body: _buildBody(),
      floatingActionButton: _loading || _books.isEmpty
          ? null
          : FloatingActionButton(
              onPressed: _importing ? null : _importBooks,
              tooltip: '导入电子书',
              child: _importing
                  ? SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                    )
                  : const Icon(AppIcons.add),
            ),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_books.isEmpty) {
      return AppEmptyState(
        icon: AppIcons.books,
        title: '书架还是空的',
        message: '支持 EPUB、PDF 和 MOBI 文件，阅读进度会自动保存在设备上。',
        actionLabel: _importing ? '导入中…' : '导入电子书',
        onAction: _importing ? null : _importBooks,
      );
    }

    return RefreshIndicator(
      onRefresh: _loadBooks,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
        itemCount: _books.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final book = _books[index];
          return _BookCard(
            key: ValueKey(book.file.path),
            book: book,
            title: _titleOf(book),
            metadata: _metadata[book.file.path],
            readFraction: _progressStore?.readFraction(
              book.type,
              book.fileName,
            ),
            onOpen: () => _openBook(book),
            onMenu: () => _showBookMenu(book),
          );
        },
      ),
    );
  }
}

class _BookCard extends StatelessWidget {
  const _BookCard({
    super.key,
    required this.book,
    required this.title,
    required this.metadata,
    required this.readFraction,
    required this.onOpen,
    required this.onMenu,
  });

  final Ebook book;
  final String title;
  final BookMetadata? metadata;
  final double? readFraction;
  final VoidCallback onOpen;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondaryStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final author = metadata?.author;
    final fraction = readFraction;
    final status = switch (fraction) {
      null => '未读',
      >= 1 => '已读完',
      < 0.01 => '刚开始读',
      _ => '已读 ${(fraction * 100).floor()}%',
    };
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        onLongPress: onMenu,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Row(
            children: [
              BookCover(cover: metadata?.cover, width: 64),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    if (author != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: secondaryStyle,
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (fraction != null) ...[
                      LinearProgressIndicator(
                        value: fraction,
                        minHeight: 3,
                        borderRadius: BorderRadius.circular(2),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Text(
                      '${book.type.name.toUpperCase()} · $status',
                      style: secondaryStyle,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                onPressed: onMenu,
                tooltip: '更多',
                icon: const Icon(AppIcons.more),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
