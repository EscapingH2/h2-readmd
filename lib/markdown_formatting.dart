import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gpt_markdown/plusparse/inline_parser.dart' show parseInline;
import 'package:gpt_markdown/plusparse/plusparse.dart';
import 'package:gpt_markdown/plusparse/scanner.dart' as md;

part 'block_formatting.dart';
part 'section_formatting.dart';
part 'table_formatting.dart';

sealed class FormatCommand {}

enum InlineFormat implements FormatCommand {
  bold('**'),
  italic('*'),
  strike('~~'),
  code('`');

  const InlineFormat(this.marker);
  final String marker;
  int get bit => 1 << index;
}

const ambiguousFormat = '选区包含不完整或无法安全转换的 Markdown 标记，请调整选区。';
const protectedFormat = '此处是代码或受保护的 Markdown 结构。';

class FormatUnavailable implements Exception {
  const FormatUnavailable(this.reason);
  final String reason;
}

typedef FormatStatus = ({int active, int enabled, String? reason});
const _all = 15;
const _ambiguous = FormatUnavailable(ambiguousFormat);
const _protected = FormatUnavailable(protectedFormat);

class _Tag {
  _Tag(this.format, this.marker, this.start);
  final InlineFormat format;
  final String marker;
  final int start;
  late int end;
}

class _Atom {
  _Atom(this.start, this.end, this.raw, this.tags, {this.opaque = false});
  final int start, end;
  final String raw;
  final List<_Tag> tags;
  final bool opaque;
  bool has(InlineFormat f) => tags.any((t) => t.format == f);
  bool get space => raw.trim().isEmpty;
}

// Align the installed renderer’s inline AST to the original spelling.
// Never guess a position by searching for repeated visible text.
class _InlineLine {
  _InlineLine.plain(this.text) : plain = true;
  final bool plain;
  _InlineLine(this.text) : plain = false {
    void walk(List<MdNode> nodes, List<_Tag> tags) {
      for (final node in nodes) {
        switch (node) {
          case MdText(:final text):
            for (final rune in text.runes) {
              final ch = String.fromCharCode(rune);
              final from = pos;
              if (this.text.startsWith('\\', pos) &&
                  pos + 1 < this.text.length &&
                  md.isAsciiPunctuation(this.text.codeUnitAt(pos + 1)) &&
                  this.text.startsWith(ch, pos + 1)) {
                pos++;
              }
              consume(ch);
              atoms.add(_Atom(from, pos, this.text.substring(from, pos), tags));
            }
          case MdInlineCode():
            final start = pos;
            final span = md.codeSpanAt(text, pos);
            if (span == null) throw _ambiguous;
            final tag = _Tag(InlineFormat.code, '`' * span.run, start);
            final raw = text.substring(start + span.run, span.close);
            if (md.codeSpanContent(raw) != node.text) throw _ambiguous;
            pos += span.run;
            if (raw.length > node.text.length) pos++;
            for (final rune in node.text.runes) {
              final ch = String.fromCharCode(rune);
              final from = pos;
              consume(ch);
              atoms.add(_Atom(from, pos, ch, [...tags, tag]));
            }
            pos = tag.end = span.close + span.run;
          case MdBold() || MdItalic() || MdStrike():
            final (format, children) = switch (node) {
              MdBold(:final children) => (InlineFormat.bold, children),
              MdItalic(:final children) => (InlineFormat.italic, children),
              MdStrike(:final children) => (InlineFormat.strike, children),
              _ => throw _ambiguous,
            };
            if (pos >= text.length) throw _ambiguous;
            final c = text[pos];
            if (format == InlineFormat.strike
                ? c != '~'
                : c != '*' && c != '_') {
              throw _ambiguous;
            }
            final tag = _Tag(format, c * format.marker.length, pos);
            consume(tag.marker);
            walk(children, [...tags, tag]);
            consume(tag.marker);
            tag.end = pos;
          default:
            // Leave simple links/images intact when formatting adjacent prose.
            final match = _link.matchAsPrefix(text, pos);
            if (match == null || (node is! MdLink && node is! MdImage)) {
              throw _ambiguous;
            }
            atoms.add(_Atom(pos, match.end, match[0]!, tags, opaque: true));
            pos = match.end;
        }
      }
    }

    walk(parseInline(text, true), const []);
    if (pos != text.length) throw _ambiguous;
  }

  final String text;
  final atoms = <_Atom>[];
  int pos = 0;
  static final _link =
      RegExp(r'!?\[(?:\\.|[^\[\]\\])*\]\((?:[^()\n]|\([^()\n]*\))*\)');
  void consume(String value) {
    if (!text.startsWith(value, pos)) throw _ambiguous;
    pos += value.length;
  }

  void checkEdge(int offset) {
    for (final t in near(offset)) {
      final n = t.marker.length;
      if ((offset > t.start && offset < t.start + n) ||
          (offset > t.end - n && offset < t.end)) {
        throw _ambiguous;
      }
    }
    final i = indexAt(offset);
    if (i < atoms.length && atoms[i].start < offset) throw _ambiguous;
    // Do not split a literal delimiter run. A generated empty pair has
    // its own identity and is handled before inspecting ordinary source.
    if (i > 0 &&
        i < atoms.length &&
        atoms[i - 1].end == offset &&
        atoms[i].start == offset &&
        atoms[i].raw.length == 1 &&
        atoms[i].raw == atoms[i - 1].raw &&
        MarkdownFormatting._markers.hasMatch(atoms[i].raw) &&
        !atoms[i].has(InlineFormat.code)) {
      throw _ambiguous;
    }
  }

  int indexAt(int offset) {
    var lo = 0, hi = atoms.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (atoms[mid].end <= offset) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  Iterable<_Tag> near(int offset) {
    final i = indexAt(offset);
    return {
      if (i > 0) ...atoms[i - 1].tags.reversed,
      if (i < atoms.length) ...atoms[i].tags.reversed
    };
  }

  // Links and images are indivisible source atoms. Boundaries just outside
  // the brackets remain ordinary insertion points.
  _Atom? objectAt(int caret) {
    if (plain) return null;
    final i = indexAt(caret);
    if (i == atoms.length) return null;
    final a = atoms[i];
    return a.opaque && a.start < caret ? a : null;
  }

  List<_Atom> selected(int start, int end, {bool wholeObject = false}) {
    checkEdge(start);
    checkEdge(end);
    if (start == end) return const [];
    final result = <_Atom>[];
    for (var i = indexAt(start);
        i < atoms.length && atoms[i].start < end;
        i++) {
      result.add(atoms[i]);
    }
    if (result.any((a) => a.opaque) && !(wholeObject && result.length == 1)) {
      throw _protected;
    }
    if (start != end && result.isEmpty) throw _ambiguous;
    return result;
  }

  List<_Tag> at(int caret) {
    checkEdge(caret);
    return near(caret)
        .where((t) =>
            caret >= t.start + t.marker.length &&
            caret <= t.end - t.marker.length)
        .toList();
  }
}

typedef _Row = ({
  int start,
  int end,
  int body,
  String content,
  bool blocked,
  bool ruler,
  bool plain,
  int? fenceLine,
  _PrefixLine prefix
});
typedef _Checkpoint = ({
  int offset,
  md.FenceOpen? fence,
  int? opener,
  bool rootFence,
  int quote,
  bool uncertain,
  _ListOwner? owner,
  bool previousBlank,
  bool table
});
typedef _Part = ({int offset, _InlineLine line, int lo, int hi});
typedef _Edit = ({String text, int lo, int hi});

class MarkdownFormatting {
  String _source = '';
  final _lines = <_Checkpoint>[
    (
      offset: 0,
      fence: null,
      opener: null,
      rootFence: false,
      quote: 0,
      uncertain: false,
      owner: null,
      previousBlank: true,
      table: false
    )
  ];
  final _parsed = <String, _InlineLine>{};
  int _cachedUnits = 0;
  String _prefix = '';
  int _cachedPrefixEnd = 0;
  int _prefixLine = 0;
  (TextEditingValue, InlineFormat)? _template;
  final _fenceEnds = <int, int>{};
  int scannedLines = 0;
  int parsedLines = 0;
  (int, _Row)? _recent;
  ((int, int, bool, bool), BlockOptions)? _recentBlocks;
  (int, int, TableTarget?)? _recentTable;

  // Verify the unchanged prefix before retaining fence checkpoints. A
  // TextEditingValue notification does not identify the changed range.
  void _sync(String text) {
    if (identical(text, _source)) return;
    _recent = null;
    _recentBlocks = null;
    _recentTable = null;
    _fenceEnds.clear();
    final end = _lines[_prefixLine].offset;
    if (_cachedPrefixEnd != end) {
      _prefix = _source.substring(0, end);
      _cachedPrefixEnd = end;
    }
    if (_prefixLine > 0 && text.startsWith(_prefix)) {
      _lines.removeRange(_prefixLine + 1, _lines.length);
    } else {
      _lines.removeRange(1, _lines.length);
      _prefixLine = 0;
      _prefix = '';
      _cachedPrefixEnd = 0;
    }
    _source = text;
  }

  int _lineAt(int offset) {
    var low = 0, high = _lines.length;
    while (low + 1 < high) {
      final mid = (low + high) ~/ 2;
      if (_lines[mid].offset <= offset) {
        low = mid;
      } else {
        high = mid;
      }
    }
    return low;
  }

  static final _prefixes = RegExp(
      r'^(?:[ \t]*(?:>[ \t]?|(?:[-+*]|\d{1,9}[.)])[ \t]+(?:\[[ xX]\][ \t]+)?|#{1,6}[ \t]+))+');
  static final _markers = RegExp(r'[*_`~]');
  static final _inlineSyntax = RegExp(r'[*_`~\\<>&$^!\[\]:|]');
  _Row _row(int index) {
    if (_recent case (final i, final row) when i == index) return row;
    final state = _lines[index];
    final start = state.offset;
    var end = _source.indexOf('\n', start);
    if (end < 0) end = _source.length;
    final raw = _source.substring(start, end);
    final content = raw.endsWith('\r') ? raw.substring(0, raw.length - 1) : raw;
    final prefix = _prefixes.matchAsPrefix(content)?.end ?? 0;
    final body = content.substring(prefix);
    var fence = state.fence;
    final depth = md.quoteDepth(content);
    if (depth < state.quote) fence = null;
    var quote = state.quote;
    final fenceText = md.unquoted(content);
    final open = fence == null
        ? md.fenceOpen(fenceText.trimLeft()) ?? md.fenceOpen(body.trimLeft())
        : null;
    final blocked = fence != null ||
        open != null ||
        content.startsWith('    ') ||
        content.startsWith('\t') ||
        md.isHr(content) ||
        content.trimLeft().startsWith('~~~');
    final opener = open != null
        ? index
        : fence != null
            ? state.opener
            : null;
    // A quoted marker is literal text inside a top-level code block.
    // Container-owned fences still use their existing container-relative closer.
    final closeText = state.rootFence ? content : fenceText;
    if (fence != null &&
        md.isFenceClose(closeText, fence) &&
        (!state.rootFence || md.indentWidth(closeText) <= 3)) {
      if (opener != null) _fenceEnds[opener] = index;
      fence = null;
    } else if (open != null) {
      fence = open;
      quote = depth;
    }
    final structure = _PrefixLine(
        content, start, state.owner, state.previousBlank, state.table,
        fenced: open != null || state.fence != null && depth >= state.quote);
    final continuation =
        !blocked && prefix == 0 && body.trim().isNotEmpty && state.uncertain;
    if (index + 1 == _lines.length && end < _source.length) {
      scannedLines++;
      var uncertain = continuation;
      if (!blocked && body.trim().isNotEmpty && _markers.hasMatch(body)) {
        // Unpaired literal delimiters can acquire a partner on a following
        // soft line. Do not interpret that continuation in isolation.
        try {
          uncertain |= _parse(body).atoms.any((a) =>
              !a.opaque &&
              !a.has(InlineFormat.code) &&
              _markers.hasMatch(a.raw) &&
              !a.raw.startsWith('\\') &&
              !(a.raw == '_' &&
                  a.start > 0 &&
                  a.end < body.length &&
                  !md.isAsciiPunctuation(body.codeUnitAt(a.start - 1)) &&
                  !md.isAsciiPunctuation(body.codeUnitAt(a.end)) &&
                  body[a.start - 1].trim().isNotEmpty &&
                  body[a.end].trim().isNotEmpty));
        } on FormatUnavailable {
          uncertain = true;
        }
      }
      _lines.add((
        offset: end + 1,
        fence: fence,
        opener: fence == null ? null : opener,
        rootFence: open == null
            ? fence != null && state.rootFence
            : structure.depth == 0 &&
                structure.kind == null &&
                structure.parent == null &&
                structure.indent <= 3 &&
                md.fenceOpen(content.trimLeft()) != null,
        quote: quote,
        uncertain: uncertain,
        owner: structure.nextOwner,
        previousBlank: structure.blank,
        table: structure.table
      ));
    }
    // An unresolved delimiter on a soft line may already be the opening
    // half of a multiline span. Protect that line as well as its continuation.
    final mayContinue = index + 1 < _lines.length &&
        _lines[index + 1].uncertain &&
        end + 1 < _source.length &&
        !_source.startsWith('\n', end + 1) &&
        !_source.startsWith('\r\n', end + 1);
    final row = (
      start: start,
      end: end,
      body: start + prefix,
      content: body,
      blocked: blocked || continuation || mayContinue,
      ruler: structure.table && _PrefixLine._separator.hasMatch(content),
      plain: !_inlineSyntax.hasMatch(body),
      fenceLine: opener,
      prefix: structure
    );
    _recent = (index, row);
    return row;
  }

  _InlineLine _parse(String line) {
    final existing = _parsed[line];
    if (existing != null) return existing;
    while (_parsed.isNotEmpty &&
        (_parsed.length >= 24 || _cachedUnits + line.length > 65536)) {
      final oldest = _parsed.keys.first;
      _parsed.remove(oldest);
      _cachedUnits -= oldest.length;
    }
    parsedLines++;
    final parsed = _InlineLine(line);
    _cachedUnits += line.length;
    return _parsed[line] = parsed;
  }

  void _validate(TextEditingValue v, {bool allowTemplate = false}) {
    if (!allowTemplate && _template?.$1 == v) throw _protected;
    if (v.composing.isValid && !v.composing.isCollapsed) {
      throw const FormatUnavailable('请先完成输入法组词。');
    }
    _sync(v.text);
    final s = v.selection;
    if (!s.isValid || s.end > v.text.length) {
      throw const FormatUnavailable('请先在正文中定位光标。');
    }
    for (final offset in [s.start, s.end]) {
      if (offset > 0 && offset < v.text.length) {
        final a = v.text.codeUnitAt(offset - 1), b = v.text.codeUnitAt(offset);
        if (a == 13 && b == 10 ||
            a >= 0xd800 && a <= 0xdbff && b >= 0xdc00 && b <= 0xdfff) {
          throw _ambiguous;
        }
      }
    }
  }

  List<_Part> _parts(TextEditingValue v, {bool statusOnly = false}) {
    _validate(v);
    final s = v.selection;
    var i = _lineAt(s.start);
    final parts = <_Part>[];
    while (true) {
      final row = _row(i);
      if (row.end >= s.start) {
        if (parts.isEmpty && _prefixLine != i) {
          _prefixLine = i;
        }
        if (row.blocked || row.ruler) throw _protected;
        final lo = (s.start - row.body).clamp(0, row.content.length);
        final hi = (s.end - row.body).clamp(0, row.content.length);
        if (s.isCollapsed &&
            (s.start < row.body || s.start > row.body + row.content.length)) {
          throw _protected;
        }
        _checkCell(row, lo, hi);
        if (s.isCollapsed ||
            hi > lo && row.content.substring(lo, hi).trim().isNotEmpty) {
          final line = statusOnly && row.plain
              ? _InlineLine.plain(row.content)
              : _parse(row.content);
          final object = s.isCollapsed ? line.objectAt(lo) : null;
          parts.add((
            offset: row.body,
            line: line,
            lo: object?.start ?? lo,
            hi: object?.end ?? hi
          ));
        }
      }
      if (s.end <= row.end ||
          row.end + 1 == s.end && !s.isCollapsed ||
          row.end == v.text.length) {
        break;
      }
      i++;
    }
    if (parts.isEmpty) throw _ambiguous;
    return parts;
  }

  // Keep inline edits within a cell. The table command itself operates
  // on a validated table range, including when several cells are selected.
  void _checkCell(_Row row, int lo, int hi) {
    if (lo == hi || row.plain || !row.content.contains('|')) return;
    if (!row.prefix.table &&
        (row.end == _source.length ||
            BlockFormatting._tableRuler.matchAsPrefix(_source, row.end + 1) ==
                null)) {
      return;
    }
    final line = _parse(row.content);
    for (var i = line.indexAt(lo); i < line.atoms.length; i++) {
      final a = line.atoms[i];
      if (a.start >= hi) break;
      if (a.raw == '|' && !a.has(InlineFormat.code)) throw _protected;
    }
  }

  void invalidateTemplate(TextEditingValue v) {
    if (_template?.$1 != v) _template = null;
  }

  FormatStatus status(TextEditingValue v) {
    try {
      if (_template case (final value, final f) when value == v) {
        return (active: f.bit, enabled: f.bit, reason: null);
      }
      final parts = _parts(v, statusOnly: true);
      var active = _all, enabled = _all;
      for (final p in parts) {
        if (p.line.plain) {
          active = 0;
          continue;
        }
        final selected = p.line.selected(p.lo, p.hi, wholeObject: true);
        if (selected.length == 1 && selected.single.opaque) {
          enabled &= ~InlineFormat.code.bit;
          // Both ends of a Markdown link are punctuation. A single star
          // against a word cannot flank it. An existing outer style can
          // supply its own delimiters, so only reject bare objects here.
          final object = selected.single;
          bool boundary(int c) =>
              md.isUnicodeWhitespace(c) || md.isUnicodePunctuation(c);
          if (object.tags.isEmpty &&
              (!boundary(md.codePointBefore(p.line.text, object.start)) ||
                  !boundary(md.codePointAt(p.line.text, object.end)))) {
            enabled &= ~InlineFormat.italic.bit;
          }
        }
        if (p.lo == p.hi) {
          final current = p.line.at(p.lo).fold(0, (v, t) => v | t.format.bit);
          active &= current;
          if (current & InlineFormat.code.bit != 0) {
            enabled &= InlineFormat.code.bit;
          }
        } else {
          int? surrounding;
          for (final a in selected.where((a) => !a.space)) {
            final styles = a.tags.fold(0, (v, t) => v | t.format.bit);
            active &= styles;
            // A single literal span cannot preserve transitions in emphasis.
            final emphasis = styles & ~InlineFormat.code.bit;
            surrounding ??= emphasis;
            if (emphasis != surrounding) enabled &= ~InlineFormat.code.bit;
            if (a.has(InlineFormat.code)) enabled &= InlineFormat.code.bit;
          }
        }
      }
      if (parts.length > 1) enabled &= ~InlineFormat.code.bit;
      return (active: active & enabled, enabled: enabled, reason: null);
    } on FormatUnavailable catch (e) {
      return (active: 0, enabled: 0, reason: e.reason);
    }
  }

  TextEditingValue apply(TextEditingValue v, FormatCommand command) {
    if (command is BlockFormat && command.section) {
      return _applySection(v, command);
    }
    if (command is BlockFormat) return _applyBlock(v, command);
    final f = command as InlineFormat;
    final state = status(v);
    if (state.enabled & f.bit == 0) {
      throw FormatUnavailable(state.reason ?? protectedFormat);
    }
    final s = v.selection;
    if (_template == (v, f)) {
      _template = null;
      final at = s.start - f.marker.length;
      return TextEditingValue(
          text: v.text.replaceRange(at, s.start + f.marker.length, ''),
          selection: TextSelection.collapsed(offset: at));
    }
    final remove = state.active & f.bit != 0;
    final parts = _parts(v, statusOnly: s.isCollapsed && !remove);
    if (s.isCollapsed && !remove && parts.single.lo == parts.single.hi) {
      final next = TextEditingValue(
          text: v.text.replaceRange(s.start, s.start, f.marker * 2),
          selection:
              TextSelection.collapsed(offset: s.start + f.marker.length));
      _template = (next, f);
      return next;
    }
    final out = StringBuffer();
    var cursor = 0, start = -1, end = -1;
    for (final p in parts) {
      final edit = _rewrite(p, f, remove);
      out.write(v.text.substring(cursor, p.offset));
      if (start < 0) start = out.length + edit.lo;
      end = out.length + edit.hi;
      out.write(edit.text);
      cursor = p.offset + p.line.text.length;
    }
    out.write(v.text.substring(cursor));
    if (s.isCollapsed && parts.single.lo != parts.single.hi) {
      // Restore the caret at the same offset inside the untouched object.
      final p = parts.single;
      final caret = start + (s.start - p.offset - p.lo);
      start = end = caret;
    }
    final forward = s.baseOffset <= s.extentOffset;
    return TextEditingValue(
        text: out.toString(),
        selection: TextSelection(
            baseOffset: forward ? start : end,
            extentOffset: forward ? end : start,
            isDirectional: s.isDirectional,
            affinity: s.affinity));
  }
}

enum _Spelling { original, separateRight, separateLeft, stars }

_Edit _rewrite(_Part p, InlineFormat format, bool remove) {
  final line = p.line;
  final atoms = line.atoms;
  var lo = p.lo, hi = p.hi;
  final caret = lo == hi;
  if (caret) {
    final enclosing = line.at(lo).firstWhere((t) => t.format == format);
    lo = enclosing.start;
    hi = enclosing.end;
  }
  final selected = line.selected(lo, hi, wholeObject: true);
  if (!remove && selected.every((a) => a.space || a.has(format))) {
    return (text: line.text, lo: p.lo, hi: p.hi);
  }
  var first = atoms.indexOf(selected.first),
      last = atoms.indexOf(selected.last);
  while (first <= last && atoms[first].space && format != InlineFormat.code) {
    first++;
  }
  while (last >= first && atoms[last].space && format != InlineFormat.code) {
    last--;
  }
  if (first > last) throw _ambiguous;

  // Removing an entire code span deliberately exposes its literal payload
  // as Markdown again (e.g. **text**). Verify that both neighbours still
  // have the same source spelling and formatting.
  if (remove && format == InlineFormat.code) {
    final tag = atoms[first].tags.lastWhere((t) => t.format == format);
    final bodyStart = atoms[first].start, bodyEnd = atoms[last].end;
    final entireSpan = atoms[last].tags.contains(tag) &&
        (first == 0 || !atoms[first - 1].tags.contains(tag)) &&
        (last + 1 == atoms.length || !atoms[last + 1].tags.contains(tag));
    if (entireSpan) {
      final body = line.text.substring(bodyStart, bodyEnd);
      final updated = line.text.replaceRange(tag.start, tag.end, body);
      if (md.fenceOpen(updated.trimLeft()) != null || md.isHr(updated)) {
        throw _ambiguous;
      }
      List<(String, int)> outside(List<_Atom> list, int left, int right) => [
            for (final a in list)
              if (a.end <= left || a.start >= right)
                (a.raw, a.tags.fold(0, (bits, t) => bits | t.format.bit)),
          ];
      final after = _InlineLine(updated);
      final beforeRuns = outside(atoms, tag.start, tag.end);
      final afterRuns =
          outside(after.atoms, tag.start, tag.start + body.length);
      if (beforeRuns.length != afterRuns.length ||
          !Iterable<int>.generate(beforeRuns.length)
              .every((i) => beforeRuns[i] == afterRuns[i])) {
        throw _ambiguous;
      }
      final offset = tag.start + (p.lo - bodyStart).clamp(0, body.length);
      return (
        text: updated,
        lo: caret ? offset : tag.start,
        hi: caret ? offset : tag.start + body.length
      );
    }
  }

  // Re-emit only the intersecting formatted runs. Raw spelling outside this
  // island (including escaped punctuation, indentation and EOLs) is copied.
  var left = atoms[first].start, right = atoms[last].end;
  void include(_Atom atom) {
    for (final t in atom.tags) {
      left = math.min(left, t.start);
      right = math.max(right, t.end);
    }
  }

  include(atoms[first]);
  include(atoms[last]);
  // Include the neighbouring delimiter pair when it touches this edit.
  // Extend to its outer envelope so nested tags are re-emitted in full.
  final adjacent = <_Tag>{};
  if (format != InlineFormat.code) {
    for (final (index, edge) in [(first - 1, first), (last + 1, last)]) {
      if (index < 0 || index >= atoms.length) continue;
      final neighbour = atoms[index];
      if (remove) {
        // An overlap may have split a surviving style into two runs.
        // Include its neighbour so we can rejoin it without a delimiter collision.
        if (neighbour.tags.any((t) =>
            t.format != format &&
            t.format != InlineFormat.code &&
            atoms[edge].has(t.format))) {
          include(neighbour);
        }
      } else {
        for (final tag in neighbour.tags) {
          if (tag.format == format && (tag.end == lo || tag.start == hi)) {
            adjacent.add(tag);
            include(neighbour);
          }
        }
      }
    }
  }
  final from = atoms.indexWhere((a) => a.end > left);
  final to = atoms.lastIndexWhere((a) => a.start < right);
  final original = line.text;

  // Trying inside/outside existing emphasis handles both **bold *inner***
  // and an italic run nested inside a newly bold selection. Reparse before
  // committing: an adjacent delimiter must not restyle unselected prose.
  // A collision can be separated on either side. Underscores at a word
  // boundary may work where intraword underscores on the other side cannot.
  // After removal an existing underscore may itself become intraword.
  final alternatives =
      (format == InlineFormat.bold || format == InlineFormat.italic) &&
          original.contains('*');
  for (final (outer, spelling) in [
    (true, _Spelling.original),
    if (!remove) (false, _Spelling.original),
    if (alternatives) ...[
      (false, _Spelling.separateRight),
      if (!remove) (true, _Spelling.separateRight),
      (false, _Spelling.separateLeft),
      if (!remove) (true, _Spelling.separateLeft),
    ],
    if (remove && original.contains('_')) (false, _Spelling.stars),
  ]) {
    final added = _Tag(format, format.marker, -1);
    final stacks = <List<_Tag>>[];
    for (var i = from; i <= to; i++) {
      final a = atoms[i];
      final tags = [...a.tags];
      if (i >= first && i <= last) {
        tags.removeWhere((t) => t.format == format);
        if (!remove) tags.insert(outer ? 0 : tags.length, added);
      } else if (!remove) {
        // Join adjacent parts of a target run crossed by this selection.
        for (var j = 0; j < tags.length; j++) {
          final t = tags[j];
          if (t.format == format &&
              (adjacent.contains(t) || t.start < hi && t.end > lo)) {
            tags[j] = added;
          }
        }
      }
      stacks.add(tags);
    }
    // Spaces at the split between formatted and plain words belong outside
    // emphasis delimiters. Spaces between two formatted words remain inside.
    for (var j = 0; j < stacks.length;) {
      if (!atoms[from + j].space) {
        j++;
        continue;
      }
      final begin = j++;
      while (j < stacks.length && atoms[from + j].space) {
        j++;
      }
      for (var k = begin; k < j; k++) {
        stacks[k].removeWhere((t) =>
            t.format == format &&
            format != InlineFormat.code &&
            (begin == 0 ||
                j == stacks.length ||
                !stacks[begin - 1].contains(t) ||
                !stacks[j].contains(t)));
      }
    }

    final result = StringBuffer(original.substring(0, left));
    final open = <_Tag>[];
    final closers = <String>[];
    final offsets = <int>[], ends = <int>[];
    for (var j = 0; j <= stacks.length; j++) {
      final stack = j < stacks.length ? stacks[j] : const <_Tag>[];
      final reconnect = remove &&
          format != InlineFormat.code &&
          from + j >= first &&
          from + j <= last + 1;
      var common = 0;
      while (common < stack.length &&
          common < open.length &&
          (identical(stack[common], open[common]) ||
              (reconnect &&
                  stack[common].format != InlineFormat.code &&
                  stack[common].format == open[common].format))) {
        // Continue tracking the right-hand run after joining two tags.
        // Keep the original closing delimiter paired with its opener.
        open[common] = stack[common];
        common++;
      }
      final afterStar = open.length > common
          ? closers[common].endsWith('*')
          : j == 0 && left > 0 && original[left - 1] == '*';
      while (open.length > common) {
        open.removeLast();
        result.write(closers.removeLast());
      }
      for (final t in stack.skip(common)) {
        var marker = t.marker;
        final separate = switch (spelling) {
          _Spelling.separateRight => afterStar && open.length == common,
          _Spelling.separateLeft => j == 0 && open.isEmpty,
          _ => false,
        };
        if (separate && marker.startsWith('*')) {
          marker = '_' * marker.length;
        } else if (spelling == _Spelling.stars && marker.startsWith('_')) {
          marker = '*' * marker.length;
        }
        var pad = '';
        if (t.format == InlineFormat.code) {
          var k = j + 1;
          while (k < stacks.length && stacks[k].contains(t)) {
            k++;
          }
          final body =
              atoms.sublist(from + j, from + k).map((a) => a.raw).join();
          final longest = RegExp(r'`+')
              .allMatches(body)
              .fold(0, (n, m) => math.max(n, m.end - m.start));
          marker = '`' * math.max(longest + 1, marker.length);
          if (body.startsWith('`') ||
              body.endsWith('`') ||
              body.startsWith(' ') &&
                  body.endsWith(' ') &&
                  body.trim().isNotEmpty) {
            pad = ' ';
          }
        }
        result.write(marker + pad);
        open.add(t);
        closers.add(pad + marker);
      }
      if (j < stacks.length) {
        offsets.add(result.length);
        result.write(atoms[from + j].raw);
        ends.add(result.length);
      }
    }
    result.write(original.substring(right));
    final next = result.toString();
    // At line start an otherwise valid inline rewrite can become a block.
    if (md.fenceOpen(next.trimLeft()) != null || md.isHr(next)) continue;
    try {
      final check = _InlineLine(next).atoms;
      if (check.length != atoms.length) continue;
      var valid = true;
      for (var i = 0; i < atoms.length && valid; i++) {
        final a = atoms[i], b = check[i];
        valid = a.raw == b.raw && a.opaque == b.opaque;
        for (final f in InlineFormat.values) {
          if (a.space && f == format) continue;
          final want =
              f == format && i >= first && i <= last ? !remove : a.has(f);
          if (b.has(f) != want) valid = false;
        }
      }
      if (!valid) continue;
      if (caret) {
        var i = first;
        while (i < last && atoms[i].end <= p.lo) {
          i++;
        }
        final mapped = offsets[i - from] +
            (p.lo - atoms[i].start).clamp(0, atoms[i].raw.length);
        return (text: next, lo: mapped, hi: mapped);
      }
      return (text: next, lo: offsets[first - from], hi: ends[last - from]);
    } on FormatUnavailable {
      continue;
    }
  }
  throw _ambiguous;
}

typedef LinkTarget = ({TextRange range, String label, String? address});

extension LinkFormatting on MarkdownFormatting {
  ({bool link, bool image}) linkOptions(TextEditingValue value) {
    try {
      final existing = _linkContext(value);
      return (link: existing?.$1 != true, image: existing?.$1 != false);
    } on FormatUnavailable {
      return (link: false, image: false);
    }
  }

  LinkTarget linkTarget(TextEditingValue value, {bool image = false}) {
    final existing = _linkContext(value, insertingImage: image);
    if (existing != null) {
      if (existing.$1 != image) throw _protected;
      return existing.$2;
    }
    final s = value.selection;
    return (
      range: TextRange(start: s.start, end: s.end),
      label: s.textInside(value.text),
      address: null
    );
  }

  // Both insertion buttons share the same boundary checks. Only probe a
  // rewritten line on execution, or to validate an editor-created empty pair.
  (bool, LinkTarget)? _linkContext(TextEditingValue value,
      {bool? insertingImage}) {
    _validate(value, allowTemplate: true);
    final s = value.selection;
    final row = _row(_atOffset(s.start));
    if (s.end > row.body + row.content.length || s.start < row.body) {
      throw _protected;
    }
    final lo = s.start - row.body, hi = s.end - row.body;
    final template = _template;
    if (template != null && template.$1 == value) {
      if (template.$2 == InlineFormat.code) throw _protected;
      _checkLinkProbe(
          row.content, lo, hi, insertingImage ?? false, template.$2);
      return null;
    }
    if (row.blocked || row.ruler) throw _protected;
    _checkCell(row, lo, hi);
    if (row.plain && insertingImage == null) return null;
    final line = _parse(row.content);
    final index = line.indexAt(lo);
    if (index < line.atoms.length) {
      final atom = line.atoms[index];
      if (atom.opaque && hi > atom.start) {
        if (!s.isCollapsed && (lo != atom.start || hi != atom.end)) {
          throw _ambiguous;
        }
        final image = atom.raw.startsWith('!');
        // MdImage flattens emphasis in its alt text. Parse the label as a link
        // so edits reject nested markup instead of silently stripping it.
        final nodes =
            parseInline(image ? atom.raw.substring(1) : atom.raw, true);
        if (nodes.length != 1 || nodes.first is! MdLink) throw _protected;
        final link = nodes.first as MdLink;
        if (link.title != null || link.children.any((n) => n is! MdText)) {
          throw _ambiguous;
        }
        return (
          image,
          (
            range: TextRange(
                start: row.body + atom.start, end: row.body + atom.end),
            label: link.children.cast<MdText>().map((n) => n.text).join(),
            address: link.url
          )
        );
      }
    }
    final selected = line.selected(lo, hi);
    final tags = line.at(lo);
    if (tags.any((t) => t.format == InlineFormat.code) ||
        selected.any((a) =>
            a.tags.length != tags.length || !a.tags.every(tags.contains)) ||
        line.at(hi).length != tags.length ||
        (lo > 0 && (line.text[lo - 1] == '!' || line.text[lo - 1] == '\\'))) {
      throw _ambiguous;
    }
    if (insertingImage != null) {
      _checkLinkProbe(line.text, lo, hi, insertingImage, null);
    }
    return null;
  }

  void _checkLinkProbe(
      String text, int lo, int hi, bool image, InlineFormat? expected) {
    // Check both boundaries in context. A backslash, unmatched bracket or
    // emphasis delimiter must not swallow the new link or turn it into an image.
    final probe = image ? '![image](target)' : '[link](target)';
    final candidate = _parse(text.replaceRange(lo, hi, probe));
    if (!candidate.atoms.any((a) =>
        a.start == lo &&
        a.opaque &&
        a.raw == probe &&
        (expected == null || a.has(expected)))) {
      throw _ambiguous;
    }
  }
}
