import 'dart:io';

import 'package:flutter/material.dart';

import '../theme/app_icons.dart';

/// A book's cover, or a plain one in the app's colors if it has none.
class BookCover extends StatelessWidget {
  const BookCover({super.key, required this.cover, required this.width});

  final File? cover;
  final double width;

  @override
  Widget build(BuildContext context) {
    final cover = this.cover;
    final placeholder = _buildPlaceholder(context);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          width: width,
          height: width * 1.45,
          child: cover == null
              ? placeholder
              : Image.file(
                  cover,
                  fit: BoxFit.cover,
                  cacheWidth: (width * MediaQuery.devicePixelRatioOf(context))
                      .ceil(),
                  errorBuilder: (_, _, _) => placeholder,
                ),
        ),
      ),
    );
  }

  Widget _buildPlaceholder(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF31473C), Color(0xFF1B2921)],
        ),
      ),
      child: Icon(
        AppIcons.book,
        size: width * 0.42,
        color: const Color(0xFF9CCFAE),
      ),
    );
  }
}
