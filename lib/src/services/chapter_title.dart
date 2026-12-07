import 'package:html/dom.dart' as dom;

/// Chooses a chapter's title and whether the reader should display it.
///
/// Books often split files in the middle of a chapter, so the title of a later
/// section must not appear above the end of the previous one.
({String title, bool showsTitle}) resolveChapterTitle(
  dom.Element body, {
  required bool hasToc,
  required ({String title, String? anchor})? firstEntry,
  required String? continuedTitle,
  required List<String> fallbacks,
}) {
  if (firstEntry != null && _startsAt(body, firstEntry.anchor)) {
    return (title: firstEntry.title, showsTitle: true);
  }
  final heading = body.querySelector('h1, h2, h3');
  final headingText = cleanInlineText(heading?.text ?? '');
  if (headingText.isNotEmpty && !_hasTextBefore(body, heading!)) {
    return (title: headingText, showsTitle: true);
  }
  return (
    title: [
      ?continuedTitle,
      headingText,
      ...fallbacks,
    ].firstWhere((candidate) => candidate.isNotEmpty),
    showsTitle: !hasToc && headingText.isEmpty,
  );
}

String cleanInlineText(String value) {
  return value.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Whether [anchor] refers to the beginning of the document. An anchor that
/// does not exist leads there as well.
bool _startsAt(dom.Element body, String? anchor) {
  if (anchor == null) return true;
  for (final element in body.querySelectorAll('*')) {
    if (element.id == anchor || element.attributes['name'] == anchor) {
      return !_hasTextBefore(body, element);
    }
  }
  return true;
}

bool _hasTextBefore(dom.Element body, dom.Element target) {
  // True once text is found, false once the target is reached.
  bool? search(dom.Node node) {
    for (final child in node.nodes) {
      if (identical(child, target)) return false;
      if (child is dom.Text && child.data.trim().isNotEmpty) return true;
      if (child is dom.Element &&
          const {'script', 'style'}.contains(child.localName)) {
        continue;
      }
      final result = search(child);
      if (result != null) return result;
    }
    return null;
  }

  return search(body) ?? false;
}
