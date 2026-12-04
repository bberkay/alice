/// Turns one XHTML file of an EPUB into blocks.
library;

import 'package:html/dom.dart' as dom;

import '../book/model.dart';
import 'style_hints.dart';

/// Registers the image at [source] and returns its block, or null if Feather
/// cannot show it.
typedef ImageResolver = ImageBlock? Function(String source, String? alt);

/// What an element passes down to the text inside it.
class _Context {
  const _Context({
    this.style = 0,
    this.link,
    this.alignment = TextAlignment.start,
    this.indent = 0,
    this.level = 0,
    this.preformatted = false,
  });

  final int style;
  final String? link;
  final TextAlignment alignment;
  final int indent;

  /// 1 to 6 inside a heading, otherwise 0.
  final int level;
  final bool preformatted;
}

class _List {
  _List(this.ordered, this.next);

  final bool ordered;
  int next;
}

class ChapterBuilder {
  ChapterBuilder({required this.hints, required this.resolveLink, required this.resolveImage});

  final StyleHints hints;

  /// Turns an href found in this file into a path from the book's root, with
  /// any #fragment kept. Addresses outside the book are returned unchanged.
  final String Function(String href) resolveLink;
  final ImageResolver resolveImage;

  final List<Block> blocks = [];
  final Map<String, Anchor> anchors = {};

  static const _skipped = {
    'script',
    'style',
    'head',
    'title',
    'template',
    'noscript',
    'iframe',
    'object',
    'audio',
    'video',
  };
  static const _blockTags = {
    'p',
    'div',
    'section',
    'article',
    'aside',
    'header',
    'footer',
    'main',
    'nav',
    'figure',
    'figcaption',
    'address',
    'center',
    'dl',
    'dt',
    'dd',
    'details',
    'summary',
    'form',
    'fieldset',
    'caption',
    'table',
    'thead',
    'tbody',
    'tfoot',
    'blockquote',
    'pre',
    'ul',
    'ol',
    'li',
    'tr',
    'body',
    'html',
  };
  static const _italicTags = {'i', 'em', 'cite', 'var', 'dfn'};
  static const _boldTags = {'b', 'strong'};
  static const _codeTags = {'code', 'tt', 'kbd', 'samp'};
  static const _cellSeparator = '  ·  ';

  // The text block being collected.
  final List<Span> _spans = [];
  final StringBuffer _run = StringBuffer();
  int _runStyle = 0;
  String? _runLink;
  int _collected = 0;
  bool _open = false;
  bool _spaceBefore = true;
  TextKind _kind = TextKind.paragraph;
  int _level = 0;
  TextAlignment _alignment = TextAlignment.start;
  int _indent = 0;

  final List<_List> _lists = [];
  int _itemDepth = 0;
  String? _pendingMarker;
  int _rowDepth = 0;
  int _cells = 0;

  Chapter build(dom.Element body) {
    // Tables of contents often point at the id of the page itself.
    for (final element in [body.parent, body].whereType<dom.Element>()) {
      final id = element.attributes['id'];
      if (id != null && id.isNotEmpty) _anchor(id);
    }
    _children(body, const _Context());
    _flush();
    // An anchor at the very end has no block of its own to point at.
    final last = blocks.isEmpty ? 0 : blocks.length - 1;
    final fixed = {
      for (final entry in anchors.entries) entry.key: entry.value.block > last ? (block: last, offset: 0) : entry.value,
    };
    return Chapter(blocks, fixed);
  }

  void _children(dom.Node node, _Context context) {
    for (final child in node.nodes) {
      if (child is dom.Text) {
        _text(child.data, context);
      } else if (child is dom.Element) {
        _element(child, context);
      }
    }
  }

  void _element(dom.Element element, _Context context) {
    final tag = element.localName?.toLowerCase() ?? '';
    if (_skipped.contains(tag)) return;

    var hint = hints.lookup(tag, element.classes);
    final inline = element.attributes['style'];
    if (inline != null) hint = hint.merge(StyleHints.declarations(inline));
    if (hint.hidden) return;

    final id = element.attributes['id'];
    if (id != null && id.isNotEmpty) _anchor(id);
    if (tag == 'a') {
      final name = element.attributes['name'];
      if (name != null && name.isNotEmpty) _anchor(name);
    }

    final type = _attribute(element, 'epub', 'type') ?? '';
    // The page numbers of the printed edition are not part of the text.
    if (type.contains('pagebreak')) return;

    switch (tag) {
      case 'br':
        if (_open) {
          _append('\n', context);
          _spaceBefore = true;
        }
        return;
      case 'hr':
        _flush();
        blocks.add(const RuleBlock());
        return;
      case 'img' || 'image':
        final source = element.attributes['src'] ?? _attribute(element, 'xlink', 'href') ?? element.attributes['href'];
        if (source == null) return;
        final image = resolveImage(source, element.attributes['alt']);
        if (image == null) return;
        _flush();
        blocks.add(image);
        return;
    }

    var style = context.style;
    if (_italicTags.contains(tag)) style |= SpanStyle.italic;
    if (_boldTags.contains(tag)) style |= SpanStyle.bold;
    if (_codeTags.contains(tag)) style |= SpanStyle.code;
    if (tag == 'sup') style |= SpanStyle.superscript;
    if (tag == 'sub') style |= SpanStyle.subscript;
    if (tag == 'small') style |= SpanStyle.small;
    if (tag == 'u' || tag == 'ins') style |= SpanStyle.underline;
    style = hint.apply(style);

    var link = context.link;
    if (tag == 'a') {
      final href = element.attributes['href'];
      if (href != null && href.isNotEmpty) {
        link = resolveLink(href);
        if (type.contains('noteref')) style |= SpanStyle.noteRef;
      }
    }

    final heading = tag.length == 2 && tag[0] == 'h' ? (int.tryParse(tag[1]) ?? 0) : 0;
    final isBlock = heading > 0 || _blockTags.contains(tag);

    // Inside a table row everything stays on the row's one line.
    if (!isBlock || (_rowDepth > 0 && tag != 'tr')) {
      var inner = _Context(
        style: style,
        link: link,
        alignment: context.alignment,
        indent: context.indent,
        level: context.level,
        preformatted: context.preformatted,
      );
      if (tag == 'td' || tag == 'th') {
        if (_cells++ > 0 && _open) _append(_cellSeparator, const _Context());
        inner = _Context(style: style, link: link);
      }
      _children(element, inner);
      return;
    }

    _flush();
    var alignment = hint.alignment ?? context.alignment;
    if (tag == 'center') alignment = TextAlignment.center;
    switch (element.attributes['align']?.toLowerCase()) {
      case 'center':
        alignment = TextAlignment.center;
      case 'right':
        alignment = TextAlignment.end;
    }
    var indent = context.indent + (hint.indent ? 1 : 0);
    if (tag == 'blockquote' || tag == 'dd') indent++;
    // A list inside a list item is set in one more step.
    if ((tag == 'ul' || tag == 'ol') && _itemDepth > 0) indent++;
    final inner = _Context(
      style: style,
      link: link,
      alignment: alignment,
      indent: indent,
      level: heading > 0 ? heading : context.level,
      preformatted: context.preformatted || tag == 'pre',
    );

    switch (tag) {
      case 'ul' || 'ol':
        _lists.add(_List(tag == 'ol', int.tryParse(element.attributes['start'] ?? '') ?? 1));
        _children(element, inner);
        _lists.removeLast();
      case 'li':
        final list = _lists.isEmpty ? null : _lists.last;
        _pendingMarker = list != null && list.ordered ? '${list.next++}.' : '•';
        _itemDepth++;
        _children(element, inner);
        _flush();
        _itemDepth--;
        _pendingMarker = null;
      case 'tr':
        _rowDepth++;
        _cells = 0;
        _children(element, inner);
        _flush();
        _rowDepth--;
      default:
        _children(element, inner);
    }
    _flush();
  }

  static String? _attribute(dom.Element element, String prefix, String name) {
    for (final entry in element.attributes.entries) {
      final key = entry.key;
      if (key is dom.AttributeName) {
        if (key.prefix == prefix && key.name == name) return entry.value;
      } else if (key == '$prefix:$name') {
        return entry.value;
      }
    }
    return null;
  }

  void _anchor(String id) {
    anchors.putIfAbsent(id, () => (block: blocks.length, offset: _open ? _collected + _run.length : 0));
  }

  void _text(String data, _Context context) {
    if (context.preformatted) {
      if (data.isNotEmpty) _append(data, context);
      return;
    }
    final collapsed = StringBuffer();
    for (final unit in data.codeUnits) {
      final isSpace = unit == 0x20 || unit == 0x0A || unit == 0x09 || unit == 0x0D || unit == 0x0C;
      if (!isSpace) {
        collapsed.writeCharCode(unit);
        _spaceBefore = false;
      } else if (!_spaceBefore) {
        collapsed.writeCharCode(0x20);
        _spaceBefore = true;
      }
    }
    if (collapsed.isNotEmpty) _append(collapsed.toString(), context);
  }

  void _append(String text, _Context context) {
    if (!_open) {
      _open = true;
      _alignment = context.alignment;
      _indent = context.indent;
      _level = context.level;
      if (_rowDepth > 0) {
        _kind = TextKind.tableRow;
      } else if (context.level > 0) {
        _kind = TextKind.heading;
      } else if (context.preformatted) {
        _kind = TextKind.preformatted;
      } else if (_itemDepth > 0) {
        _kind = TextKind.listItem;
      } else {
        _kind = TextKind.paragraph;
      }
    }
    if (context.style != _runStyle || context.link != _runLink) {
      _closeRun();
      _runStyle = context.style;
      _runLink = context.link;
    }
    _run.write(text);
  }

  void _closeRun() {
    if (_run.isEmpty) return;
    final text = _run.toString();
    _spans.add(Span(text, style: _runStyle, link: _runLink));
    _collected += text.length;
    _run.clear();
  }

  /// Ends the text block being collected and adds it, unless it is empty.
  void _flush() {
    _closeRun();
    if (_open) {
      while (_spans.isNotEmpty) {
        final last = _spans.last;
        final trimmed = last.text.trimRight();
        if (trimmed.isEmpty) {
          _spans.removeLast();
          continue;
        }
        if (trimmed.length != last.text.length) _spans.last = Span(trimmed, style: last.style, link: last.link);
        break;
      }
      // Leading no-break spaces are an old way to set a paragraph in.
      while (_spans.isNotEmpty) {
        final first = _spans.first;
        final trimmed = first.text.trimLeft();
        if (trimmed.isEmpty) {
          _spans.removeAt(0);
          continue;
        }
        if (trimmed.length != first.text.length) _spans.first = Span(trimmed, style: first.style, link: first.link);
        break;
      }
      if (_spans.isNotEmpty) {
        final isItem = _kind == TextKind.listItem;
        blocks.add(
          TextBlock(
            List.of(_spans),
            kind: _kind,
            level: _kind == TextKind.heading ? _level : 0,
            alignment: _alignment,
            indent: _indent,
            marker: isItem ? _pendingMarker : null,
          ),
        );
        if (isItem) _pendingMarker = null;
      }
    }
    _spans.clear();
    _collected = 0;
    _open = false;
    _spaceBefore = true;
    _runStyle = 0;
    _runLink = null;
  }
}
