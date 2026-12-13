part of 'markdown_formatting.dart';

const _uncertainFence = FormatUnavailable('围栏未闭合、选区只包含一端，或围栏归属不明确。');
const _container = FormatUnavailable('请在列表、引用、表格或其他复合结构之外执行此操作。');

extension SectionFormatting on MarkdownFormatting {
  static bool partialLines(TextEditingValue v) {
    final s = v.selection;
    if (s.isCollapsed) return false;
    final t = v.text;
    return (s.start > 0 && t.codeUnitAt(s.start - 1) != 10) ||
        (s.end < t.length &&
            !t.startsWith('\r\n', s.end) &&
            t.codeUnitAt(s.end) != 10 &&
            t.codeUnitAt(s.end - 1) != 10);
  }

  int _atOffset(int offset) {
    var i = _lineAt(offset);
    while (_row(i).end < offset) {
      i++;
    }
    return i;
  }

  (int, int) _range(TextEditingValue v, {bool table = false}) {
    _validate(v);
    final s = v.selection;
    final first = _atOffset(s.start);
    _prefixLine = first;
    final last = _atOffset(s.isCollapsed ? s.end : s.end - 1);
    // Protect a code payload, but allow operations on a whole paragraph
    // containing code. Table editing targets the surrounding table itself.
    if (!table && first == last) {
      final r = _row(first);
      if (!r.blocked && r.content.contains('`') && s.start >= r.body) {
        final at = s.start - r.body;
        final tags = _parse(r.content).near(at);
        if (tags.any((t) =>
            t.format == InlineFormat.code &&
            at >= t.start + t.marker.length &&
            s.end - r.body <= t.end - t.marker.length)) {
          throw _protected;
        }
      }
    }
    return (first, last);
  }

  int _close(int open) {
    final r = _row(open).prefix;
    if (r.depth != 0 ||
        r.parent != null ||
        r.kind != null ||
        r.indent > 3 ||
        md.fenceOpen(r.raw.substring(r.indent)) == null) {
      throw _container;
    }
    var end = _fenceEnds[open];
    if (end == null) {
      for (var i = open;; i++) {
        final line = _row(i);
        end = _fenceEnds[open];
        if (end != null) break;
        if (line.end == _source.length || line.fenceLine != open) {
          _fenceEnds[open] = -1;
          throw _uncertainFence;
        }
      }
    }
    if (end < 0) throw _uncertainFence;
    return end;
  }

  bool _inside(TextEditingValue v, int first, int last, int open, int close) =>
      v.selection.isCollapsed ||
      first == open && last == close ||
      first > open && last < close;

  bool inClosedFence(TextEditingValue v) {
    try {
      final (first, last) = _range(v);
      return _sectionPlan(v, BlockFormat.codeBlock, first, last) != null;
    } on FormatUnavailable {
      return false;
    }
  }

  String _eol(_Row row) {
    if (row.end < _source.length) {
      return row.end > row.start && _source.codeUnitAt(row.end - 1) == 13
          ? '\r\n'
          : '\n';
    }
    return row.start >= 2 && _source.startsWith('\r\n', row.start - 2)
        ? '\r\n'
        : '\n';
  }

  void _checkPlain(int i) {
    final r = _row(i), p = r.prefix;
    if (p.unsafe || p.kind != null || p.parent != null || p.depth != 0) {
      throw _container;
    }
    if (r.end < _source.length) {
      if (!p.blank &&
          (BlockFormatting._setext.matchAsPrefix(_source, r.end + 1) != null ||
              p.raw.contains('|') &&
                  BlockFormatting._tableRuler
                          .matchAsPrefix(_source, r.end + 1) !=
                      null)) {
        throw _container;
      }
      if (p.blank && _row(i + 1).prefix.parent != null) throw _container;
    }
  }

  bool _insertionPoint(TextEditingValue v, int last) {
    if (!v.selection.isCollapsed) return false;
    final row = _row(last);
    return row.prefix.blank ||
        v.selection.start == row.start + row.prefix.raw.length;
  }

  // Validate the original rows only. A non-null range means unwrap, not insert.
  (int, int)? _sectionPlan(
      TextEditingValue v, BlockFormat cmd, int first, int last) {
    final a = _row(first), b = _row(last);
    if (cmd == BlockFormat.rule) {
      if (!_insertionPoint(v, last)) {
        throw const FormatUnavailable('请将光标放在行末或空白行。');
      }
      if (b.fenceLine case final open?) {
        if (_close(open) != last) throw _uncertainFence;
      } else {
        _checkPlain(last);
      }
      return null;
    }
    final opener = a.fenceLine;
    if (opener != null) {
      final close = _close(opener);
      if (_inside(v, first, last, opener, close)) {
        return (opener, close);
      }
    }
    if (v.selection.isCollapsed && !_insertionPoint(v, last)) {
      throw const FormatUnavailable('请将光标放在行末或空白行，或选择要转换的内容。');
    }
    for (var i = first; i <= last; i++) {
      final open = _row(i).fenceLine;
      if (open != null) {
        if (open != i) throw _uncertainFence;
        i = _close(open);
        if (i > last) throw _uncertainFence;
      } else {
        _checkPlain(i);
      }
    }
    return null;
  }

  TextEditingValue _applySection(TextEditingValue v, BlockFormat cmd) {
    final (first, last) = _range(v);
    final unwrap = _sectionPlan(v, cmd, first, last);
    final s = v.selection;
    final a = _row(first), b = _row(last);
    final end = b.start + b.prefix.raw.length;
    final nl = _eol(b);
    TextEditingValue insert(int at, String text, int caret) => v.copyWith(
        text: v.text.replaceRange(at, at, text),
        selection: TextSelection.collapsed(offset: caret));
    if (cmd == BlockFormat.rule) {
      final separated =
          b.prefix.blank && (last == 0 || _row(last - 1).prefix.blank);
      final before = separated
          ? ''
          : b.prefix.blank
              ? nl
              : nl + nl;
      final needsBlank = b.end < v.text.length && !_row(last + 1).prefix.blank;
      return insert(
          end, '$before---${needsBlank ? nl : ''}', end + before.length + 3);
    }
    if (unwrap case (final opener, final close)) {
      final opening = _row(opener), closing = _row(close);
      final bodyStart = opening.end + 1;
      final bodyEnd = close == opener + 1
          ? bodyStart
          : _row(close - 1).start + _row(close - 1).prefix.raw.length;
      final body = v.text.substring(bodyStart, bodyEnd);
      final cutEnd = close == opener + 1 && closing.end < v.text.length
          ? closing.end + 1
          : closing.start + closing.prefix.raw.length;
      int map(int p) => p >= cutEnd
          ? p - (cutEnd - opening.start) + body.length
          : opening.start + (p - bodyStart).clamp(0, body.length);
      return v.copyWith(
          text: v.text.replaceRange(opening.start, cutEnd, body),
          selection: s.copyWith(
              baseOffset: map(s.baseOffset),
              extentOffset: map(s.extentOffset)));
    }
    if (s.isCollapsed) {
      final prefix = b.prefix.raw.isEmpty ? '' : nl;
      final start = '$prefix```$nl';
      return insert(end, '$start$nl```', end + start.length);
    }
    final content = v.text.substring(a.start, end);
    int length(String char) {
      var len = 3;
      for (final run in RegExp('$char+').allMatches(content)) {
        if (run.end - run.start >= len) len = run.end - run.start + 1;
      }
      return len;
    }

    final ticks = length('`'), waves = length('~');
    final fence = ticks <= waves ? '`' * ticks : '~' * waves;
    final start = '$fence${_eol(a)}';
    int map(int p) => p.clamp(a.start, end) + start.length;
    return v.copyWith(
        text: v.text.replaceRange(a.start, end, '$start$content$nl$fence'),
        selection: s.copyWith(
            baseOffset: map(s.baseOffset), extentOffset: map(s.extentOffset)));
  }
}
