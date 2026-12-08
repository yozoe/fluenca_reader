import 'dart:io';

import 'package:flutter/material.dart';

import '../theme/app_icons.dart';

/// A book's cover, or a plain one in the app's colors if it has none.
class BookCover extends StatelessWidget {
  const BookCover({
    super.key,
    required this.cover,
    required this.width,
    this.title,
  });

  static const aspectRatio = 1 / 1.45;

  final File? cover;
  final double width;

  /// Printed on the plain cover. Without it, the cover shows an icon.
  final String? title;

  @override
  Widget build(BuildContext context) {
    final cover = this.cover;
    final placeholder = _buildPlaceholder();
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: const BorderRadius.horizontal(
          left: Radius.circular(3),
          right: Radius.circular(5),
        ),
        child: SizedBox(
          width: width,
          height: width / aspectRatio,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (cover == null)
                placeholder
              else
                Image.file(
                  cover,
                  fit: BoxFit.cover,
                  cacheWidth: (width * MediaQuery.devicePixelRatioOf(context))
                      .ceil(),
                  errorBuilder: (_, _, _) => placeholder,
                ),
              // The fold next to the spine.
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    stops: [0, 0.02, 0.05, 0.08, 0.14],
                    colors: [
                      Color(0x40000000),
                      Color(0x30FFFFFF),
                      Color(0x38000000),
                      Color(0x18FFFFFF),
                      Color(0x00FFFFFF),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlaceholder() {
    const foreground = Color(0xFF9CCFAE);
    final title = this.title;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3A5547), Color(0xFF22342A)],
        ),
      ),
      child: title == null
          ? Icon(AppIcons.book, size: width * 0.42, color: foreground)
          : Padding(
              padding: EdgeInsets.fromLTRB(
                width * 0.16,
                width * 0.14,
                width * 0.1,
                width * 0.1,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      // Part of the picture, so it does not grow with the
                      // system's text size.
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontSize: width * 0.115,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFFF4F7F2),
                      ),
                    ),
                  ),
                  Icon(AppIcons.book, size: width * 0.2, color: foreground),
                ],
              ),
            ),
    );
  }
}
