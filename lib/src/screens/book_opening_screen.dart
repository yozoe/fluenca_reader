import 'dart:io';

import 'package:flutter/material.dart';

import '../models/ebook.dart';
import '../services/book_layout_store.dart';
import '../services/epub_service.dart';
import '../services/mobi_service.dart';
import '../theme/app_icons.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/book_cover.dart';
import 'reflowable_reader_screen.dart';

/// Parses a book, then turns into its reader.
class BookOpeningScreen extends StatefulWidget {
  const BookOpeningScreen({
    super.key,
    required this.book,
    required this.title,
    this.cover,
  });

  final Ebook book;
  final String title;
  final File? cover;

  @override
  State<BookOpeningScreen> createState() => _BookOpeningScreenState();
}

class _BookOpeningScreenState extends State<BookOpeningScreen> {
  late Future<ReflowableBook> _content = _parse();

  Future<ReflowableBook> _parse() {
    final filePath = widget.book.file.path;
    return switch (widget.book.type) {
      EbookType.epub => const EpubService().parseFile(filePath),
      EbookType.mobi => const MobiService().parseFile(filePath),
      EbookType.pdf => throw StateError('PDF 应直接使用 PDF 阅读器打开'),
    };
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _content,
      builder: (context, snapshot) {
        final content = snapshot.data;
        if (content != null) {
          return ReflowableReaderScreen(
            book: widget.book,
            content: content,
            layoutStore: const BookLayoutStore(),
          );
        }
        return Scaffold(
          appBar: AppBar(),
          body: snapshot.hasError
              ? AppEmptyState(
                  icon: AppIcons.error,
                  title: '无法打开这本书',
                  message: '${snapshot.error}',
                  actionLabel: '重试',
                  onAction: () => setState(() {
                    _content = _parse();
                  }),
                )
              : _buildLoading(context),
        );
      },
    );
  }

  Widget _buildLoading(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 0, 32, kToolbarHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BookCover(cover: widget.cover, width: 120),
            const SizedBox(height: 24),
            Text(
              widget.title,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: 120,
              child: LinearProgressIndicator(
                semanticsLabel: '正在打开',
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
