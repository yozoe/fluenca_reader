import 'package:html/dom.dart' as dom;

/// The small part of CSS that the reader can display.
///
/// Supports tag, class, and id selectors combined with descendant spaces.
/// Other selectors and all at-rules are ignored.
class EpubStylesheet {
  const EpubStylesheet._(this._rules);

  factory EpubStylesheet.parse(String source) {
    final css = source.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');
    final rules = <_Rule>[];
    var position = 0;
    while (position < css.length) {
      final open = css.indexOf('{', position);
      if (open < 0) break;
      // Statements such as @charset and @import end before the next rule.
      final prelude = css.substring(position, open).split(';').last.trim();
      final close = _closingBrace(css, open);
      if (!prelude.startsWith('@')) {
        final declarations = _declarations(css.substring(open + 1, close));
        if (declarations.isNotEmpty) {
          for (final selector in prelude.split(',')) {
            final parts = _parseSelector(selector.trim());
            if (parts != null) rules.add(_Rule(parts, declarations));
          }
        }
      }
      position = close + 1;
    }
    return EpubStylesheet._(rules);
  }

  static const _supportedProperties = {
    'display',
    'font-style',
    'font-weight',
    'height',
    'list-style',
    'list-style-type',
    'text-align',
    'text-decoration',
    'text-decoration-line',
    'vertical-align',
    'width',
  };

  final List<_Rule> _rules;

  /// Writes the styles that apply to each element into its `style` attribute.
  static void inlineInto(
    dom.Document document,
    List<EpubStylesheet> stylesheets,
  ) {
    // Index rules by the element they end on, so that large stylesheets do not
    // have to be checked in full against every element.
    final rulesByKey = <String, List<(int, _Rule)>>{};
    var order = 0;
    for (final stylesheet in stylesheets) {
      for (final rule in stylesheet._rules) {
        rulesByKey.putIfAbsent(rule.parts.last.key, () => []).add((
          order++,
          rule,
        ));
      }
    }

    final body = document.body;
    if (body == null) return;
    for (final element in [body, ...body.querySelectorAll('*')]) {
      final matches = <(int, _Rule)>[
        for (final key in {
          '*',
          element.localName ?? '',
          '#${element.id}',
          for (final name in element.classes) '.$name',
        })
          for (final candidate in rulesByKey[key] ?? const <(int, _Rule)>[])
            if (candidate.$2.matches(element)) candidate,
      ];
      matches.sort((a, b) {
        final bySpecificity = a.$2.specificity.compareTo(b.$2.specificity);
        return bySpecificity != 0 ? bySpecificity : a.$1.compareTo(b.$1);
      });

      final styles = <String, String>{
        for (final match in matches) ...match.$2.declarations,
        ..._declarations(element.attributes['style'] ?? ''),
      };
      if (styles.isEmpty) {
        element.attributes.remove('style');
      } else {
        element.attributes['style'] = styles.entries
            .map((entry) => '${entry.key}:${entry.value}')
            .join(';');
      }
    }
  }

  static int _closingBrace(String css, int open) {
    var depth = 0;
    for (var index = open; index < css.length; index++) {
      final character = css[index];
      if (character == '{') depth++;
      if (character == '}' && --depth == 0) return index;
    }
    return css.length;
  }

  static Map<String, String> _declarations(String source) {
    return {
      for (final entry in parseInlineStyle(source).entries)
        if (_supportedProperties.contains(entry.key)) entry.key: entry.value,
    };
  }

  static List<_SelectorPart>? _parseSelector(String selector) {
    if (selector.isEmpty) return null;
    final parts = <_SelectorPart>[];
    for (final source in selector.split(RegExp(r'\s+'))) {
      final match = RegExp(
        r'^(\*|[a-zA-Z][\w-]*)?((?:[.#][\w\-\u0080-￿]+)*)$',
      ).firstMatch(source);
      if (match == null) return null;
      final tag = match[1];
      final names = RegExp(
        r'[.#][^.#]+',
      ).allMatches(match[2]!).map((name) => name[0]!).toList();
      parts.add(
        _SelectorPart(
          tag: tag == '*' ? null : tag?.toLowerCase(),
          id: names
              .where((name) => name.startsWith('#'))
              .map((name) => name.substring(1))
              .firstOrNull,
          classes: names
              .where((name) => name.startsWith('.'))
              .map((name) => name.substring(1))
              .toList(),
        ),
      );
    }
    return parts;
  }
}

/// Splits a `style` attribute into lowercase property names and values.
Map<String, String> parseInlineStyle(String source) {
  final styles = <String, String>{};
  for (final declaration in source.split(';')) {
    final colon = declaration.indexOf(':');
    if (colon <= 0) continue;
    final value = declaration
        .substring(colon + 1)
        .toLowerCase()
        .replaceAll('!important', '')
        .trim();
    if (value.isEmpty) continue;
    styles[declaration.substring(0, colon).trim().toLowerCase()] = value;
  }
  return styles;
}

class _Rule {
  _Rule(this.parts, this.declarations)
    : specificity = parts.fold(0, (sum, part) => sum + part.specificity);

  final List<_SelectorPart> parts;
  final Map<String, String> declarations;
  final int specificity;

  bool matches(dom.Element element) {
    if (!parts.last.matches(element)) return false;
    var ancestor = element.parent;
    for (var index = parts.length - 2; index >= 0; index--) {
      while (ancestor != null && !parts[index].matches(ancestor)) {
        ancestor = ancestor.parent;
      }
      if (ancestor == null) return false;
      ancestor = ancestor.parent;
    }
    return true;
  }
}

class _SelectorPart {
  const _SelectorPart({
    required this.tag,
    required this.id,
    required this.classes,
  });

  final String? tag;
  final String? id;
  final List<String> classes;

  String get key {
    if (id != null) return '#$id';
    if (classes.isNotEmpty) return '.${classes.first}';
    return tag ?? '*';
  }

  int get specificity =>
      (id == null ? 0 : 10000) + classes.length * 100 + (tag == null ? 0 : 1);

  bool matches(dom.Element element) {
    return (tag == null || element.localName == tag) &&
        (id == null || element.id == id) &&
        classes.every(element.classes.contains);
  }
}
