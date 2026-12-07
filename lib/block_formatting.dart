part of 'markdown_formatting.dart';

enum BlockFormat implements FormatCommand {
  paragraph,
  h1,
  h2,
  h3,
  h4,
  h5,
  h6,
  bullet,
  ordered,
  task,
  quote,
  unchecked,
  checked,
  toggle,
  decreaseQuote,
  clearQuote,
  codeBlock,
  rule;

  bool get section => this == codeBlock || this == rule;

  bool get changesQuote =>
      this == quote || this == decreaseQuote || this == clearQuote;

  bool get heading => index <= h6.index;
}

typedef BlockStatus = ({
  int? heading,
  BlockFormat? list,
  bool quote,
  bool hasTask,
  bool? checked,
  String? reason
});
const _unsafeBlock = FormatUnavailable('选区涉及代码、表格或不确定的块结构，请调整选区。');
const _continuation = FormatUnavailable('请同时选择续行所属的列表项。');

class _ListOwner {
  const _ListOwner(this.start, this.indent, this.column, this.depth,
      this.parent, this.number);
  final int start, indent, column, depth;
  final int? number;
  final _ListOwner? parent;
}

// Source offsets refer to the original line, including its quote containers.
class _PrefixLine {
  _PrefixLine(this.raw, this.start, _ListOwner? previous, bool previousBlank,
      bool previousTable,
      {required bool fenced}) {
    var pos = 0;
    while (true) {
      final q = _quote.matchAsPrefix(raw, pos);
      if (q == null) break;
      if (depth == 0) quoteEnd = q.end;
      depth++;
      pos = q.end;
    }
    containerEnd = pos;
    while (pos < raw.length && raw[pos] == ' ') {
      pos++;
    }
    markerStart = pos;
    final marker = _list.matchAsPrefix(raw, pos);
    if (marker != null) {
      number = int.tryParse(marker[1] ?? '');
      kind = number == null ? BlockFormat.bullet : BlockFormat.ordered;
      pos = marker.end;
      bulletEnd = pos;
      final box = _task.matchAsPrefix(raw, pos);
      if (box != null) {
        kind = BlockFormat.task;
        checked = box[1] != ' ';
        pos = box.end;
      }
    } else {
      bulletEnd = pos;
    }
    body = pos;
    final h = _heading.matchAsPrefix(raw, pos);
    level = h?[1]?.length ?? 0;
    headingEnd = h?.end ?? pos;
    blank = raw.trim().isEmpty;
    var ancestor = previous;
    while (ancestor != null &&
        (ancestor.depth != depth || indent < ancestor.column)) {
      ancestor = ancestor.parent;
    }
    // An unindented paragraph may lazily continue a preceding list item.
    lazy = !previousBlank &&
        previous != null &&
        previous.depth == depth &&
        kind == null &&
        level == 0 &&
        !blank &&
        ancestor == null &&
        !_special.hasMatch(raw.substring(body));
    parent = lazy ? previous : ancestor;
    priorSibling = previous;
    while (priorSibling != null && priorSibling!.indent > indent) {
      priorSibling = priorSibling!.parent;
    }
    if (previousBlank ||
        priorSibling?.depth != depth ||
        priorSibling?.indent != indent) {
      priorSibling = null;
    }
    nextOwner = blank
        ? previous
        : kind == null
            ? parent
            : _ListOwner(
                start, indent, bulletEnd - containerEnd, depth, parent, number);
    final contents = raw.substring(body);
    // A more deeply quoted container or a tab-indented child may still
    // belong to a list whose marker is being resized. Its indentation
    // cannot be inferred from this line's post-quote space count.
    var outer = raw;
    for (var p = 0; p < (previous?.depth ?? 0); p++) {
      final q = _quote.matchAsPrefix(outer);
      if (q == null) break;
      outer = outer.substring(q.end);
    }
    if (previous != null &&
        (outer.startsWith('\t') ||
            depth > previous.depth &&
                outer.length - outer.trimLeft().length >= previous.column)) {
      uncertainOwner = previous;
    }
    table = contents.contains('|') &&
        (previousTable || _separator.hasMatch(contents));
    unsafe = fenced ||
        uncertainOwner != null ||
        raw.substring(0, body).contains('\t') ||
        _tabMarker.matchAsPrefix(raw, markerStart) != null ||
        previous != null &&
            previous.depth == depth &&
            indent > previous.indent &&
            indent < previous.column ||
        contents.startsWith('\t') ||
        indent - (parent?.column ?? 0) >= 4 ||
        table ||
        md.isHr(raw.substring(markerStart)) ||
        !previousBlank && _underline.hasMatch(raw.substring(markerStart)) ||
        _special.hasMatch(contents) ||
        (marker != null &&
            (_list.matchAsPrefix(contents) != null ||
                contents.startsWith('>') ||
                marker[0]!.trimRight().length + 4 < marker[0]!.length));
  }

  static final _quote = RegExp(r' {0,3}> ?');
  static final _list = RegExp(r'(?:[-+*]|(\d{1,9})[.)])(?: +|$)');
  static final _task = RegExp(r'\[([ xX])\](?: +|$)');
  static final _tabMarker = RegExp(r'(?:[-+*]|\d{1,9}[.)])\t');
  static final _separator = RegExp(r'^[ |:\t-]*-[ |:\t-]*$');
  static final _underline = RegExp(r'^(?:=+|-+)[ \t]*$');
  static final _heading = RegExp(r'(#{1,6})(?:[ \t]+|$)');
  static final _special =
      RegExp(r'^(?:`{3,}|~{3,}|(?:=+|-+)[ \t]*$|<|\[[^\]]+\]:|\$\$)');
  final String raw;
  final int start;
  int depth = 0, quoteEnd = 0;
  late final int containerEnd, markerStart, bulletEnd, body, level, headingEnd;
  int get indent => markerStart - containerEnd;
  BlockFormat? kind;
  int? number;
  bool checked = false;
  late final bool blank, unsafe, lazy, table;
  _ListOwner? parent, nextOwner, priorSibling, uncertainOwner;
}

typedef _PrefixEdit = ({int start, int end, String text});

extension BlockFormatting on MarkdownFormatting {
  ({List<_PrefixLine> rows, int last}) _selectionRows(TextEditingValue v) {
    _validate(v);
    final s = v.selection;
    final rows = <_PrefixLine>[];
    var i = _lineAt(s.start);
    while (true) {
      final row = _row(i);
      if (row.end >= s.start) {
        if (rows.isEmpty) _prefixLine = i;
        rows.add(row.prefix);
        if (row.prefix.unsafe) throw _unsafeBlock;
        // Setext underlines belong to the preceding paragraph even when only
        // that paragraph is selected.
        if (!row.prefix.blank && row.end < v.text.length) {
          if (row.prefix.level == 0 &&
              _setext.matchAsPrefix(v.text, row.end + 1) != null) {
            throw _unsafeBlock;
          }
          if (row.prefix.raw.contains('|') &&
              _tableRuler.matchAsPrefix(v.text, row.end + 1) != null) {
            throw _unsafeBlock;
          }
        }
      }
      if (row.end == v.text.length ||
          s.end <= row.end ||
          !s.isCollapsed && s.end == row.end + 1) {
        break;
      }
      i++;
    }
    return (rows: rows, last: i);
  }

  static final _setext =
      RegExp(r'(?: {0,3}> ?)* {0,3}(?:=+|-+)[ \t]*(?:\r?\n|$)');
  static final _tableRuler =
      RegExp(r'(?: {0,3}> ?)*[ |:\t-]*\|[ |:\t-]*(?:\r?\n|$)');
  static final _closing = RegExp(r'[ \t]+#+[ \t]*$');

  BlockStatus _summarize(List<_PrefixLine> rows) {
    final used = rows.length == 1 ? rows : rows.where((r) => !r.blank).toList();
    if (used.isEmpty) throw _unsafeBlock;
    final items =
        used.where((r) => r.kind != null || r.parent == null).toList();
    return (
      heading: used.every((r) => r.level == used.first.level)
          ? used.first.level
          : null,
      list: items.isNotEmpty && items.every((r) => r.kind == items.first.kind)
          ? items.first.kind
          : null,
      quote: used.every((r) => r.depth > 0),
      hasTask: items.any((r) => r.kind == BlockFormat.task),
      checked: items.isNotEmpty &&
              items.every((r) =>
                  r.kind == BlockFormat.task &&
                  r.checked == items.first.checked)
          ? items.first.checked
          : null,
      reason: null
    );
  }

  BlockStatus blockStatus(TextEditingValue v) {
    try {
      return _summarize(_selectionRows(v).rows);
    } on FormatUnavailable catch (e) {
      return (
        heading: null,
        list: null,
        quote: false,
        hasTask: false,
        checked: null,
        reason: e.reason
      );
    }
  }

  TextEditingValue _applyBlock(TextEditingValue v, BlockFormat cmd) {
    final selection = _selectionRows(v);
    final rows = selection.rows;
    final state = _summarize(rows);
    final edits = <_PrefixEdit>[];
    final deltas = <int, int>{};
    final removed = <int>{};
    final targeted = <int>{};
    final quotedOwners = <int>{};
    final numbers = <(int?, int, int), int>{};
    int? lastDepth;

    void edit(_PrefixLine r, int a, int b, String text) {
      if (r.raw.substring(a, b) != text) {
        edits.add((start: r.start + a, end: r.start + b, text: text));
      }
    }

    bool adjustIndent(_PrefixLine r) {
      var change = 0;
      var owned = false;
      for (var p = r.parent; p != null; p = p.parent) {
        if (removed.contains(p.start) &&
            r.kind != null &&
            !targeted.contains(r.start)) {
          throw const FormatUnavailable('取消父列表前，请同时选择其子列表。');
        }
        if (deltas.containsKey(p.start)) {
          owned = true;
          change += deltas[p.start]!;
        }
      }
      if (owned && r.unsafe) throw _unsafeBlock;
      if (change != 0 && !r.lazy) {
        if (r.indent + change < 0) throw _unsafeBlock;
        edit(r, r.containerEnd, r.markerStart, ' ' * (r.indent + change));
      }
      return owned;
    }

    for (final r in rows) {
      if (r.blank && rows.length > 1 && !cmd.changesQuote) {
        numbers.clear();
        continue;
      }
      if (lastDepth != r.depth) numbers.clear();
      lastDepth = r.depth;
      targeted.add(r.start);
      if (cmd.heading) {
        if (r.lazy && cmd != BlockFormat.paragraph) throw _continuation;
        if (r.level != cmd.index) {
          edit(r, r.body, r.headingEnd,
              cmd.index == 0 ? '' : '#' * cmd.index + ' ');
          if (cmd.index == 0 && r.level != 0) {
            final text = r.raw.substring(r.headingEnd);
            final closing = _closing.firstMatch(text);
            if (RegExp(r'^#+[ \t]*$').hasMatch(text)) {
              edit(r, r.headingEnd, r.raw.length, '');
            } else if (closing != null) {
              edit(r, r.headingEnd + closing.start, r.raw.length, '');
            }
          }
        }
      } else if (cmd.changesQuote) {
        final adding = cmd == BlockFormat.quote;
        if (!adding && r.depth == 0) continue;
        if (r.parent != null && !targeted.contains(r.parent!.start)) {
          throw const FormatUnavailable('请同时选择要更改引用层级的父列表项。');
        }
        if (r.kind != null) quotedOwners.add(r.start);
        // Remove only the quote container, leaving the inner content's own
        // indentation intact. Adding and then removing a layer round-trips.
        if (adding) {
          edit(r, 0, 0, '> ');
        } else {
          edit(r, 0,
              cmd == BlockFormat.clearQuote ? r.containerEnd : r.quoteEnd, '');
        }
      } else {
        adjustIndent(r);
        if (r.kind == null && r.parent != null) {
          if (!targeted.contains(r.parent!.start) &&
              cmd != BlockFormat.toggle) {
            throw _continuation;
          }
          continue;
        }
        if (cmd == BlockFormat.toggle && r.kind != BlockFormat.task) continue;
        final remove = state.list == cmd;
        final isTask = cmd == BlockFormat.task ||
            cmd == BlockFormat.unchecked ||
            cmd == BlockFormat.checked ||
            cmd == BlockFormat.toggle;
        final key = (r.parent?.start, r.indent, r.depth);
        String marker;
        if (remove) {
          marker = '';
          removed.add(r.start);
        } else if (isTask && r.kind == BlockFormat.task) {
          if (cmd == BlockFormat.task) continue;
          final checked = cmd == BlockFormat.toggle
              ? !r.checked
              : cmd == BlockFormat.checked;
          if (checked != r.checked) {
            edit(r, r.bulletEnd + 1, r.bulletEnd + 2, checked ? 'x' : ' ');
          }
          continue;
        } else if (cmd == BlockFormat.ordered) {
          final n =
              numbers[key] ?? r.number ?? ((r.priorSibling?.number ?? 0) + 1);
          if (n > 999999999) throw _unsafeBlock;
          numbers[key] = n + 1;
          marker = '$n. ';
        } else {
          if (cmd == BlockFormat.bullet && r.kind == BlockFormat.bullet) {
            continue;
          }
          marker = '- ';
        }
        final task = isTask && !remove
            ? (cmd == BlockFormat.checked ? '[x] ' : '[ ] ')
            : '';
        edit(r, r.markerStart, r.body, marker + task);
        final delta = marker.length - (r.bulletEnd - r.markerStart);
        if (delta != 0 && r.kind != null) deltas[r.start] = delta;
      }
    }
    // Include descendants beyond the selection if their owner's content
    // column moved. Never rewrite their text or number as a side effect.
    if (deltas.isNotEmpty || quotedOwners.isNotEmpty) {
      for (var i = selection.last + 1; i < _lines.length; i++) {
        final row = _row(i);
        if (row.prefix.blank) continue;
        for (var p = row.prefix.uncertainOwner; p != null; p = p.parent) {
          if (deltas.containsKey(p.start) || quotedOwners.contains(p.start)) {
            throw _unsafeBlock;
          }
        }
        for (var p = row.prefix.parent; p != null; p = p.parent) {
          if (quotedOwners.contains(p.start)) {
            throw const FormatUnavailable('请同时选择该列表项的续行和子列表，再更改引用层级。');
          }
        }
        if (!adjustIndent(row.prefix)) break;
      }
    }
    if (edits.isEmpty) return v;
    final out = StringBuffer();
    var cursor = 0;
    for (final e in edits) {
      if (e.start < cursor) throw _unsafeBlock;
      out.write(v.text.substring(cursor, e.start));
      out.write(e.text);
      cursor = e.end;
    }
    out.write(v.text.substring(cursor));
    int map(int offset) {
      var delta = 0;
      for (final e in edits) {
        if (offset < e.start) break;
        if (!v.selection.isCollapsed &&
            offset == v.selection.end &&
            offset == e.start &&
            offset > 0 &&
            v.text.codeUnitAt(offset - 1) == 10) {
          break;
        }
        if (offset < e.end) return e.start + delta + e.text.length;
        delta += e.text.length - (e.end - e.start);
      }
      return offset + delta;
    }

    final s = v.selection;
    return v.copyWith(
        text: out.toString(),
        selection: s.copyWith(
            baseOffset: map(s.baseOffset), extentOffset: map(s.extentOffset)));
  }
}
