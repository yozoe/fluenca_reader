import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:path/path.dart' as path;
import 'package:xml/xml.dart';

import '../models/ebook.dart';
import 'chapter_title.dart';
import 'epub_stylesheet.dart';
import 'image_size.dart';

class EpubService {
  const EpubService({
    this.maxCompressedBytes = 200 * 1024 * 1024,
    this.maxUncompressedBytes = 512 * 1024 * 1024,
    this.maxArchiveEntries = 10000,
  }) : assert(maxCompressedBytes > 0),
       assert(maxUncompressedBytes > 0),
       assert(maxArchiveEntries > 0);

  final int maxCompressedBytes;
  final int maxUncompressedBytes;
  final int maxArchiveEntries;

  Future<ReflowableBook> parseFile(String filePath) async {
    final compressedLimit = maxCompressedBytes;
    final uncompressedLimit = maxUncompressedBytes;
    final entryLimit = maxArchiveEntries;
    return Isolate.run(
      () => _parseFile(
        filePath,
        maxCompressedBytes: compressedLimit,
        maxUncompressedBytes: uncompressedLimit,
        maxArchiveEntries: entryLimit,
      ),
    );
  }

  static Future<ReflowableBook> _parseFile(
    String filePath, {
    required int maxCompressedBytes,
    required int maxUncompressedBytes,
    required int maxArchiveEntries,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) throw const EpubException('EPUB 文件不存在');

    try {
      final fileSize = await file.length();
      if (fileSize > maxCompressedBytes) {
        throw EpubException(
          'EPUB 文件过大（最大 ${_formatBytes(maxCompressedBytes)}）',
        );
      }
      final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
      _validateArchiveLimits(
        archive,
        maxUncompressedBytes: maxUncompressedBytes,
        maxArchiveEntries: maxArchiveEntries,
      );
      final container = _findArchiveFile(archive, 'META-INF/container.xml');
      if (container == null) {
        throw const EpubException('无效的 EPUB：缺少 container.xml');
      }

      final containerDocument = XmlDocument.parse(_decode(container));
      final rootFile = _elements(containerDocument, 'rootfile').firstOrNull;
      final packagePath = rootFile?.getAttribute('full-path');
      if (packagePath == null || packagePath.isEmpty) {
        throw const EpubException('无效的 EPUB：找不到内容清单');
      }

      final packageFile = _findArchiveFile(archive, packagePath);
      if (packageFile == null) {
        throw const EpubException('无效的 EPUB：内容清单不存在');
      }

      final packageDocument = XmlDocument.parse(_decode(packageFile));
      final packageDirectory = path.posix.dirname(packagePath);
      final title =
          _firstText(packageDocument, 'title') ??
          path.basenameWithoutExtension(filePath);
      final author = _firstText(packageDocument, 'creator') ?? '未知作者';

      final manifest = <String, _ManifestItem>{};
      for (final item in _elements(packageDocument, 'item')) {
        final id = item.getAttribute('id');
        final href = item.getAttribute('href');
        if (id == null || href == null) continue;
        manifest[id] = _ManifestItem(
          href: href,
          mediaType: item.getAttribute('media-type') ?? '',
          properties: (item.getAttribute('properties') ?? '')
              .split(RegExp(r'\s+'))
              .where((property) => property.isNotEmpty)
              .toSet(),
        );
      }

      final navigation = _readNavigation(
        archive,
        packageDirectory,
        manifest.values,
      );

      var readingOrder = <_ManifestItem>[];
      for (final itemReference in _elements(packageDocument, 'itemref')) {
        final id = itemReference.getAttribute('idref');
        final item = id == null ? null : manifest[id];
        if (item != null) readingOrder.add(item);
      }

      if (readingOrder.isEmpty) {
        readingOrder = manifest.values
            .where((item) => _isHtmlMediaType(item.mediaType, item.href))
            .toList();
      }

      final navigationByPath = <String, List<_NavigationEntry>>{};
      for (final entry in navigation) {
        navigationByPath.putIfAbsent(entry.path, () => []).add(entry);
      }
      final chapterIndexes = <String, int>{};
      String? continuedTitle;

      final resources = _EpubResources(archive);
      final chapters = <ReflowableChapter>[];
      for (final item in readingOrder) {
        if (!_isHtmlMediaType(item.mediaType, item.href)) continue;
        final hrefPath = _hrefPath(item.href);
        final chapterPath = path.posix.normalize(
          path.posix.join(packageDirectory, hrefPath),
        );
        final chapterFile = _findArchiveFile(archive, chapterPath);
        if (chapterFile == null) continue;

        final document = html_parser.parse(
          _expandSelfClosingTags(_decode(chapterFile)),
        );
        final body = document.body;
        if (body == null) continue;

        final entries = navigationByPath[chapterPath] ?? const [];
        final firstEntry = entries.firstOrNull;
        final (:title, :showsTitle) = resolveChapterTitle(
          body,
          hasToc: navigation.isNotEmpty,
          firstEntry: firstEntry == null
              ? null
              : (title: firstEntry.title, anchor: firstEntry.anchor),
          continuedTitle: continuedTitle,
          fallbacks: [
            cleanInlineText(document.querySelector('title')?.text ?? ''),
            '第 ${chapters.length + 1} 章',
          ],
        );
        if (entries.isNotEmpty) continuedTitle = entries.last.title;
        chapterIndexes.putIfAbsent(chapterPath, () => chapters.length);
        final chapterDirectory = path.posix.dirname(chapterPath);
        resources.inlineStyles(document, chapterDirectory);
        resources.resolveImages(body, chapterDirectory);
        chapters.add(
          ReflowableChapter(
            title: title,
            showsTitle: showsTitle,
            html: _chapterMarkup(body),
            order: chapters.length,
          ),
        );
      }

      if (chapters.isEmpty) {
        throw const EpubException('EPUB 中没有可阅读的章节');
      }

      return ReflowableBook(
        title: title,
        author: author,
        chapters: chapters,
        toc: [
          for (final entry in navigation)
            if (chapterIndexes[entry.path] case final chapterIndex?)
              ReflowableTocEntry(
                title: entry.title,
                chapterIndex: chapterIndex,
                anchor: entry.anchor,
                level: entry.level,
              ),
        ],
        images: resources.images,
        cover: _readCover(
          packageDocument,
          packageDirectory,
          manifest,
          resources,
        ),
      );
    } on EpubException {
      rethrow;
    } on ArchiveException catch (error) {
      throw EpubException('无法解压 EPUB：$error');
    } on XmlParserException catch (error) {
      throw EpubException('EPUB 内容清单格式错误：$error');
    } on FormatException catch (error) {
      throw EpubException('EPUB 文件格式错误：$error');
    }
  }

  static ReflowableImage? _readCover(
    XmlDocument packageDocument,
    String packageDirectory,
    Map<String, _ManifestItem> manifest,
    _EpubResources resources,
  ) {
    // EPUB 3 marks the image itself, EPUB 2 names its manifest id.
    var item = manifest.values
        .where((item) => item.properties.contains('cover-image'))
        .firstOrNull;
    if (item == null) {
      for (final meta in _elements(packageDocument, 'meta')) {
        if (meta.getAttribute('name') != 'cover') continue;
        item = manifest[meta.getAttribute('content')];
        break;
      }
    }
    final target = item == null
        ? null
        : _resolveHref(packageDirectory, item.href);
    return target == null ? null : resources.loadImage(target);
  }

  static void _validateArchiveLimits(
    Archive archive, {
    required int maxUncompressedBytes,
    required int maxArchiveEntries,
  }) {
    if (archive.files.length > maxArchiveEntries) {
      throw EpubException('EPUB 内文件数量过多（最大 $maxArchiveEntries 个）');
    }

    var uncompressedBytes = 0;
    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      uncompressedBytes += entry.size;
      if (uncompressedBytes > maxUncompressedBytes) {
        throw EpubException(
          'EPUB 解压后内容过大（最大 ${_formatBytes(maxUncompressedBytes)}）',
        );
      }
    }
  }

  /// Reads the table of contents, preferring EPUB 3 navigation over EPUB 2 NCX.
  static List<_NavigationEntry> _readNavigation(
    Archive archive,
    String packageDirectory,
    Iterable<_ManifestItem> manifestItems,
  ) {
    for (final item in manifestItems.where(
      (item) => item.properties.contains('nav'),
    )) {
      try {
        final navigationPath = _resolveHref(packageDirectory, item.href);
        if (navigationPath == null) continue;
        final navigationFile = _findArchiveFile(archive, navigationPath);
        if (navigationFile == null) continue;
        final document = html_parser.parse(
          _expandSelfClosingTags(_decode(navigationFile)),
        );
        final navigationElements = document.querySelectorAll('nav');
        final tableOfContents = navigationElements.firstWhere(
          (element) =>
              element.attributes['epub:type'] == 'toc' ||
              element.attributes['role'] == 'doc-toc',
          orElse: () => navigationElements.first,
        );
        final entries = <_NavigationEntry>[];
        for (final anchor in tableOfContents.querySelectorAll('a[href]')) {
          var level = -1;
          for (
            var ancestor = anchor.parent;
            ancestor != null && ancestor != tableOfContents;
            ancestor = ancestor.parent
          ) {
            if (ancestor.localName == 'ol') level++;
          }
          _addNavigationEntry(
            entries,
            directory: path.posix.dirname(navigationPath),
            href: anchor.attributes['href'],
            title: anchor.text,
            level: level,
          );
        }
        if (entries.isNotEmpty) return entries;
      } on Object {
        // A broken optional navigation document should not make the book
        // unreadable; the chapter heading remains available as a fallback.
      }
    }

    for (final item in manifestItems.where(
      (item) =>
          item.mediaType == 'application/x-dtbncx+xml' ||
          path.posix.extension(_hrefPath(item.href)).toLowerCase() == '.ncx',
    )) {
      try {
        final navigationPath = _resolveHref(packageDirectory, item.href);
        if (navigationPath == null) continue;
        final navigationFile = _findArchiveFile(archive, navigationPath);
        if (navigationFile == null) continue;
        final document = XmlDocument.parse(_decode(navigationFile));
        final navigationMap = _elements(document, 'navMap').firstOrNull;
        if (navigationMap == null) continue;
        final entries = <_NavigationEntry>[];
        for (final point in _elements(navigationMap, 'navPoint')) {
          final label = _elements(point, 'navLabel').firstOrNull;
          _addNavigationEntry(
            entries,
            directory: path.posix.dirname(navigationPath),
            href: _elements(point, 'content').firstOrNull?.getAttribute('src'),
            title: (label == null ? null : _firstText(label, 'text')) ?? '',
            level: point.ancestorElements
                .where((ancestor) => ancestor.name.local == 'navPoint')
                .length,
          );
        }
        if (entries.isNotEmpty) return entries;
      } on Object {
        // EPUB 2 navigation is optional for reading; retain heading fallback.
      }
    }

    return const [];
  }

  static void _addNavigationEntry(
    List<_NavigationEntry> entries, {
    required String directory,
    required String? href,
    required String title,
    required int level,
  }) {
    final target = href == null ? null : _resolveHref(directory, href);
    final cleanTitle = cleanInlineText(title);
    if (target == null || cleanTitle.isEmpty) return;
    entries.add(
      _NavigationEntry(
        path: target,
        anchor: _hrefAnchor(href!),
        title: cleanTitle,
        level: level < 0 ? 0 : level,
      ),
    );
  }

  static String? _hrefAnchor(String href) {
    final separator = href.indexOf('#');
    if (separator < 0 || separator == href.length - 1) return null;
    final anchor = href.substring(separator + 1);
    try {
      return Uri.decodeComponent(anchor);
    } on ArgumentError {
      return anchor;
    }
  }

  static String? _resolveHref(String baseDirectory, String href) {
    final hrefPath = _hrefPath(href);
    if (hrefPath.isEmpty) return null;
    return _normalizeArchivePath(path.posix.join(baseDirectory, hrefPath));
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).ceil()} KB';
    }
    return '${(bytes / (1024 * 1024)).ceil()} MB';
  }

  static Iterable<XmlElement> _elements(XmlNode node, String localName) {
    return node.descendants.whereType<XmlElement>().where(
      (element) => element.name.local == localName,
    );
  }

  static String? _firstText(XmlNode node, String localName) {
    final value = _elements(node, localName).firstOrNull?.innerText.trim();
    return value == null || value.isEmpty ? null : value;
  }

  static ArchiveFile? _findArchiveFile(Archive archive, String requestedPath) {
    final normalized = _normalizeArchivePath(requestedPath);
    for (final file in archive.files) {
      if (_normalizeArchivePath(file.name) == normalized) return file;
    }
    return null;
  }

  static String _normalizeArchivePath(String value) {
    final slashes = value.replaceAll('\\', '/');
    final withoutLeadingSlash = slashes.startsWith('/')
        ? slashes.substring(1)
        : slashes;
    return path.posix.normalize(withoutLeadingSlash);
  }

  /// The HTML parser ignores XHTML's self-closing syntax on ordinary elements,
  /// so `<b/>` would otherwise make the rest of the chapter bold.
  static String _expandSelfClosingTags(String markup) {
    return markup.replaceAllMapped(
      RegExp(
        r'<(title|script|style|a|abbr|b|big|cite|code|del|div|em|h[1-6]|i|ins|'
        r'li|ol|p|pre|s|section|small|span|strike|strong|sub|sup|td|th|tt|u|ul)'
        r'(\s(?:[^<>"\x27]|"[^"]*"|\x27[^\x27]*\x27)*?)?/>',
        caseSensitive: false,
      ),
      (match) => '<${match[1]}${match[2] ?? ''}></${match[1]}>',
    );
  }

  /// Keeps styles set on `<body>`, which its inner markup would lose.
  static String _chapterMarkup(dom.Element body) {
    final style = body.attributes['style'];
    if (style == null) return body.innerHtml;
    final wrapper = dom.Element.tag('div')..attributes['style'] = style;
    body.reparentChildren(wrapper);
    return wrapper.outerHtml;
  }

  static String _decode(ArchiveFile file) {
    final bytes = file.content as List<int>;
    return utf8.decode(bytes, allowMalformed: true).replaceAll('\uFEFF', '');
  }

  static String _hrefPath(String href) {
    try {
      return Uri.decodeComponent(Uri.parse(href).path);
    } on FormatException {
      return href.split('#').first;
    } on ArgumentError {
      // Malformed percent escapes, such as a literal "100%.jpg".
      return href.split('#').first;
    }
  }

  static bool _isHtmlMediaType(String mediaType, String href) {
    if (mediaType == 'application/xhtml+xml' || mediaType == 'text/html') {
      return true;
    }
    final extension = path.posix.extension(_hrefPath(href)).toLowerCase();
    return extension == '.xhtml' || extension == '.html' || extension == '.htm';
  }
}

class EpubException implements Exception {
  const EpubException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Loads the stylesheets and images that chapters refer to, once per book.
class _EpubResources {
  _EpubResources(Archive archive)
    : _files = {
        for (final file in archive.files)
          if (file.isFile) EpubService._normalizeArchivePath(file.name): file,
      };

  final Map<String, ArchiveFile> _files;
  final Map<String, EpubStylesheet> _stylesheets = {};
  final Set<String> _unreadableImages = {};
  int _dataImageCount = 0;
  final Map<String, ReflowableImage> images = {};

  void inlineStyles(dom.Document document, String directory) {
    final stylesheets = <EpubStylesheet>[];
    for (final element in document.querySelectorAll('link, style')) {
      if (element.localName == 'style') {
        stylesheets.add(EpubStylesheet.parse(element.text));
        continue;
      }
      final relations = (element.attributes['rel'] ?? '').toLowerCase().split(
        RegExp(r'\s+'),
      );
      if (!relations.contains('stylesheet') ||
          relations.contains('alternate')) {
        continue;
      }
      final href = element.attributes['href'];
      final target = href == null
          ? null
          : EpubService._resolveHref(directory, href);
      final file = target == null ? null : _files[target];
      if (file == null) continue;
      stylesheets.add(
        _stylesheets.putIfAbsent(
          target!,
          () => EpubStylesheet.parse(EpubService._decode(file)),
        ),
      );
    }
    EpubStylesheet.inlineInto(document, stylesheets);
  }

  /// Points every image at its key in [images]. SVG wrappers, which many books
  /// use for covers, are replaced by the bitmap that they contain.
  void resolveImages(dom.Element body, String directory) {
    for (final svg in body.querySelectorAll('svg')) {
      final replacements = <dom.Element>[];
      for (final image in svg.querySelectorAll('image')) {
        // The key is a plain string or a namespaced `xlink:href`.
        for (final attribute in image.attributes.entries) {
          final name = attribute.key.toString();
          if (name != 'href' && !name.endsWith(':href')) continue;
          replacements.add(
            dom.Element.tag('img')..attributes['src'] = attribute.value,
          );
          break;
        }
      }
      final parent = svg.parentNode;
      if (replacements.isEmpty || parent == null) continue;
      for (final replacement in replacements) {
        parent.insertBefore(replacement, svg);
      }
      svg.remove();
    }

    for (final image in body.querySelectorAll('img')) {
      final source = image.attributes['src']?.trim();
      if (source == null || source.isEmpty) continue;
      if (source.startsWith('data:')) {
        image.attributes['src'] = _addDataImage(source);
        continue;
      }
      final target = EpubService._resolveHref(directory, source);
      if (target == null) continue;
      image.attributes['src'] = target;
      loadImage(target);
    }
  }

  ReflowableImage? loadImage(String target) {
    if (!images.containsKey(target) && !_unreadableImages.contains(target)) {
      final file = _files[target];
      if (file == null || !_addImage(target, () => file.content)) {
        _unreadableImages.add(target);
      }
    }
    return images[target];
  }

  String _addDataImage(String source) {
    final key = 'inline-image-${_dataImageCount++}';
    _addImage(key, () => UriData.parse(source).contentAsBytes());
    return key;
  }

  bool _addImage(String key, Uint8List Function() read) {
    try {
      final bytes = read();
      final size = readImageSize(bytes);
      if (size == null) return false;
      images[key] = ReflowableImage(
        bytes: bytes,
        width: size.width,
        height: size.height,
      );
      return true;
    } on Object {
      // One damaged image should not make the whole book unreadable.
      return false;
    }
  }
}

class _NavigationEntry {
  const _NavigationEntry({
    required this.path,
    required this.anchor,
    required this.title,
    required this.level,
  });

  final String path;
  final String? anchor;
  final String title;
  final int level;
}

class _ManifestItem {
  const _ManifestItem({
    required this.href,
    required this.mediaType,
    required this.properties,
  });

  final String href;
  final String mediaType;
  final Set<String> properties;
}
