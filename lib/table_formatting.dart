part of 'markdown_formatting.dart';

enum ColumnAlignment {
  left(':---'),
  center(':---:'),
  right('---:');

  const ColumnAlignment(this.marker);
  final String marker;
}

enum TableOperation { before, after, delete }

const _unsafeTable = FormatUnavailable('无法安全确定表格边界，请检查行列数、竖线及嵌套结构。');

/// Cells are source slices, including their whitespace and inline markup.
/// Keep the original line for row-only edits and header promotion.
class _TableLine {
  _TableLine(this.cells, [this.original]);
  final List<String> cells;
  final String? original;
  String get source => original ?? '|${cells.join('|')}|';

  static _TableLine read(String raw) {
    var text = raw.trim();
    if (text.startsWith('|')) text = text.substring(1);
    if (text.endsWith('|')) text = text.substring(0, text.length - 1);
    final cells = <String>[];
    // A raw pipe inside a label or destination is ambiguous even if
    // the resulting column count happens to match the ruler.
    var brackets = 0, destination = 0;
    var start = 0;
    var i = 0;
    while (i < text.length) {
      if (text[i] == '\\') {
        if (i + 1 == text.length) throw _unsafeTable;
        i += 2;
      } else if (text.codeUnitAt(i) == 96) {
        final code = md.codeSpanAt(text, i);
        if (code == null) throw _unsafeTable;
        i = code.close + code.run;
      } else if (text[i] == '|') {
        if (brackets != 0 || destination != 0) throw _unsafeTable;
        cells.add(text.substring(start, i));
        start = ++i;
      } else {
        if (destination > 0) {
          if (text[i] == '(') destination++;
          if (text[i] == ')') destination--;
        } else if (text[i] == '[') {
          brackets++;
        } else if (text[i] == ']') {
          if (brackets == 0) throw _unsafeTable;
          brackets--;
          if (brackets == 0 && text.startsWith('](', i)) {
            destination++;
            i++;
          }
        }
        i++;
      }
    }
    if (brackets != 0 || destination != 0) throw _unsafeTable;
    cells.add(text.substring(start));
    return _TableLine(cells, raw);
  }
}

class MarkdownTable {
  MarkdownTable._(this._rows, this._ruler);
  factory MarkdownTable.empty(int rows, int columns) {
    if (rows < 1 || columns < 1) throw _unsafeTable;
    return MarkdownTable._(
      List.generate(rows, (_) => _TableLine(List.filled(columns, ''))),
      _TableLine(List.filled(columns, ColumnAlignment.left.marker)),
    );
  }

  final List<_TableLine> _rows;
  final _TableLine _ruler;
  int get rows => _rows.length;
  int get columns => _ruler.cells.length;
  String cell(int row, int column) => _rows[row].cells[column];
  String source([String newline = '\n']) => [
        _rows.first.source,
        _ruler.source,
        for (final row in _rows.skip(1)) row.source,
      ].join(newline);

  factory MarkdownTable.parse(List<String> lines) =>
      MarkdownTable._read(lines).._checkRenderer();

  factory MarkdownTable._read(List<String> lines) {
    if (lines.length < 2) throw _unsafeTable;
    final rows = lines.map(_TableLine.read).toList();
    final ruler = rows.removeAt(1);
    final count = ruler.cells.length;
    if (ruler.cells.any((s) => !RegExp(r'^:?-+:?$').hasMatch(s.trim())) ||
        rows.any((r) => r.cells.length != count)) {
      throw _unsafeTable;
    }
    return MarkdownTable._(rows, ruler);
  }

  // Only run the preview parser when actually opening the structure editor.
  void _checkRenderer() {
    // Check against the renderer as well. In particular, math may hide pipes
    // and nested links must never be cut into two source cells.
    final blocks =
        Plusparse.parse(source(), useDollarSignsForLatex: true).children;
    if (blocks.length != 1 || blocks.single is! MdTable) throw _unsafeTable;
    final parsed = blocks.single as MdTable;
    if (parsed.aligns.length != columns ||
        parsed.header.cells.length != columns ||
        parsed.rows.length != rows - 1 ||
        parsed.rows.any((r) => r.cells.length != columns)) {
      throw _unsafeTable;
    }
  }

  ColumnAlignment alignment(int index) {
    final raw = _ruler.cells[index].trim();
    if (!raw.endsWith(':')) return ColumnAlignment.left;
    return raw.startsWith(':') ? ColumnAlignment.center : ColumnAlignment.right;
  }

  MarkdownTable align(Set<int> selected, ColumnAlignment value) {
    final markers = [..._ruler.cells];
    for (final i in selected) {
      if (alignment(i) != value) {
        markers[i] = markers[i].replaceFirst(RegExp(r':?-+:?'), value.marker);
      }
    }
    return MarkdownTable._(_rows, _TableLine(markers));
  }

  bool hasContent(bool byRow, Set<int> selected) {
    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < columns; col++) {
        if (selected.contains(byRow ? row : col) &&
            cell(row, col).trim().isNotEmpty) {
          return true;
        }
      }
    }
    return false;
  }

  MarkdownTable change(bool byRow, Set<int> selected, TableOperation op) {
    if (selected.isEmpty ||
        op == TableOperation.delete &&
            selected.length >= (byRow ? rows : columns)) {
      throw _unsafeTable;
    }
    // Traverse original indices once. Each new element belongs to one original.
    List<T> transform<T>(List<T> input, T Function(T) create) => [
          for (var i = 0; i < input.length; i++) ...[
            if (selected.contains(i) && op == TableOperation.before)
              create(input[i]),
            if (!selected.contains(i) || op != TableOperation.delete) input[i],
            if (selected.contains(i) && op == TableOperation.after)
              create(input[i]),
          ]
        ];
    if (byRow) {
      final updated =
          transform(_rows, (_) => _TableLine(List.filled(columns, '')));
      if (op == TableOperation.delete && selected.contains(0)) {
        // A promoted row without outer pipes could start with a heading marker.
        updated[0] = _TableLine(updated.first.cells);
      }
      return MarkdownTable._(updated, _ruler);
    }
    return MarkdownTable._(
      [for (final row in _rows) _TableLine(transform(row.cells, (_) => ''))],
      _TableLine(transform(_ruler.cells, (marker) => marker)),
    );
  }
}

class TableTarget {
  const TableTarget._(
      this.range, this.newline, this.table, this.before, this.after);
  final TextRange range;
  final String newline, before, after;
  final MarkdownTable? table;

  TextEditingValue replace(TextEditingValue original, MarkdownTable next) {
    final source = next.source(newline);
    final text = original.text
        .replaceRange(range.start, range.end, '$before$source$after');
    final start = range.start + before.length;
    int map(int offset) {
      var i = (offset - range.start).clamp(0, source.length);
      if (i > 0 && i < source.length) {
        final unit = source.codeUnitAt(i);
        if (unit >= 0xdc00 && unit <= 0xdfff ||
            source.startsWith('\r\n', i - 1)) {
          i++;
        }
      }
      return start + i;
    }

    final s = original.selection;
    return TextEditingValue(
        text: text,
        selection: table == null
            ? TextSelection.collapsed(offset: start + 1)
            : s.copyWith(
                baseOffset: map(s.baseOffset),
                extentOffset: map(s.extentOffset)));
  }
}

extension TableFormatting on MarkdownFormatting {
  bool canTable(TextEditingValue value) {
    try {
      _tableContext(value);
      return true;
    } on FormatUnavailable {
      return false;
    }
  }

  TableTarget? _existingTable(int first) {
    if (_recentTable case (final top, final bottom, final target)
        when top <= first && first <= bottom) {
      if (target == null) throw _unsafeTable;
      return target;
    }
    var top = first, bottom = first;
    while (top > 0 && _row(top - 1).prefix.raw.contains('|')) {
      top--;
    }
    while (_row(bottom).end < _source.length &&
        _row(bottom + 1).prefix.raw.contains('|')) {
      bottom++;
    }
    final nl = _eol(_row(top));
    final lines = [for (var i = top; i <= bottom; i++) _row(i).prefix.raw];
    if (lines.any(_PrefixLine._separator.hasMatch)) {
      // Cache even a failed validation until the source changes.
      _recentTable = (top, bottom, null);
      if (lines.length < 2 || !_PrefixLine._separator.hasMatch(lines[1])) {
        throw _unsafeTable;
      }
      for (var i = top; i <= bottom; i++) {
        final item = _row(i);
        final p = item.prefix;
        if (item.fenceLine != null ||
            p.depth > 0 ||
            p.parent != null ||
            p.kind != null ||
            p.indent > 3 ||
            p.raw.startsWith('\t') ||
            i < bottom && _eol(item) != nl) {
          throw _unsafeTable;
        }
      }
      final target = TableTarget._(
          TextRange(
              start: _row(top).start,
              end: _row(bottom).start + lines.last.length),
          nl,
          MarkdownTable._read(lines),
          '',
          '');
      _recentTable = (top, bottom, target);
      return target;
    }
    return null;
  }

  (TableTarget?, int) _tableContext(TextEditingValue value) {
    final (first, last) = _range(value, table: true);
    final row = _row(first);
    final selection = value.selection;
    if (row.fenceLine != null) throw _protected;
    if (row.prefix.raw.contains('|')) {
      final target = _existingTable(first);
      if (target != null) {
        if (_row(last).start > target.range.end) throw _unsafeTable;
        return (target, first);
      }
    }
    if (!selection.isCollapsed) {
      throw const FormatUnavailable('请先将光标放在要插入表格的位置。');
    }
    _checkPlain(first);
    final pos = selection.extentOffset;
    final lineEnd = row.start + row.prefix.raw.length;
    if (pos > row.start && pos < lineEnd) {
      if (row.blocked ||
          row.body != row.start ||
          !row.plain && _parse(row.content).at(pos - row.start).isNotEmpty) {
        throw _ambiguous;
      }
    }
    return (null, first);
  }

  TableTarget tableTarget(TextEditingValue value) {
    final (existing, first) = _tableContext(value);
    if (existing != null) {
      existing.table!._checkRenderer();
      return existing;
    }
    final row = _row(first);
    final nl = _eol(row);
    final pos = value.selection.extentOffset;
    final lineEnd = row.start + row.prefix.raw.length;
    final left = _source.substring(row.start, pos);
    final right = _source.substring(pos, lineEnd);
    final before = left.trim().isNotEmpty
        ? nl + nl
        : first > 0 && !_row(first - 1).prefix.blank
            ? nl
            : '';
    final after = right.trim().isNotEmpty
        ? nl + nl
        : row.end < _source.length && !_row(first + 1).prefix.blank
            ? nl
            : '';
    return TableTarget._(TextRange.collapsed(pos), nl, null, before, after);
  }
}
