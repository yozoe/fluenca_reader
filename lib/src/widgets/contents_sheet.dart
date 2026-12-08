import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_sheet.dart';

/// A line in a table of contents. The page is counted from 1, and null while
/// it is unknown.
typedef ContentsEntry = ({String title, int level, int? page});

/// A book's table of contents. Returns the index of the selected entry.
class ContentsSheet extends StatefulWidget {
  const ContentsSheet({
    super.key,
    required this.entries,
    required this.currentIndex,
  });

  final List<ContentsEntry> entries;
  final int currentIndex;

  @override
  State<ContentsSheet> createState() => _ContentsSheetState();
}

class _ContentsSheetState extends State<ContentsSheet> {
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
              final page = entry.page;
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
                        '$page',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: selected
                              ? colors.primary
                              : colors.onSurfaceVariant,
                        ),
                      ),
                onTap: () => Navigator.pop(context, index),
              );
            },
          ),
        ),
      ),
    );
  }
}
