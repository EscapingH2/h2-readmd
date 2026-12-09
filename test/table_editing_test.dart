import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_reader/markdown_formatting.dart';

TextEditingValue caret(String text, int offset) => TextEditingValue(
    text: text, selection: TextSelection.collapsed(offset: offset));

void main() {
  final format = MarkdownFormatting();
  final sample = MarkdownTable.parse([
    '|A|B|C|D|',
    '|:---|:---:|---:|---|',
    '|1|2|3|4|',
    '|5|6|7|8|',
    '|9|0|x|y|'
  ]);
  test('Table empty sizes include header and round trip through preview parser',
      () {
    for (final (r, c) in [(1, 1), (3, 3), (2, 5), (7, 7)]) {
      final t = MarkdownTable.empty(r, c);
      expect(
          t.source(),
          [
            '|' * (c + 1),
            '|${':---|' * c}',
            for (var i = 1; i < r; i++) '|' * (c + 1)
          ].join('\n'));
      final parsed = format.tableTarget(caret(t.source(), 1)).table!;
      expect((parsed.rows, parsed.columns), (r, c));
      expect(parsed.alignment(c - 1), ColumnAlignment.left);
    }
  });
  test('Table insertion keeps blocks separate and respects CRLF', () {
    final v = caret('甲乙\r\n后', 1);
    final result = format.tableTarget(v).replace(v, MarkdownTable.empty(1, 1));
    expect(result.text, '甲\r\n\r\n||\r\n|:---|\r\n\r\n乙\r\n后');
    expect(format.tableTarget(result).table!.rows, 1);
  });
  test('Table inserts adjacent to each original column with its own marker',
      () {
    for (final (set, left, right) in [
      ({1, 2}, '|A||B||C|D|', '|A|B||C||D|'),
      ({1, 3}, '|A||B|C||D|', '|A|B||C|D||'),
    ]) {
      for (final op in [TableOperation.before, TableOperation.after]) {
        final t = sample.change(false, set, op);
        expect(t.source().split('\n').first,
            op == TableOperation.before ? left : right);
        expect([
          for (var i = 0; i < t.columns; i++) t.alignment(i)
        ], [
          for (var i = 0; i < 4; i++) ...[
            sample.alignment(i),
            if (set.contains(i)) sample.alignment(i)
          ]
        ]);
      }
    }
  });
  test('Table row insertion, promotion and deleting columns', () {
    for (final indices in [
      {0},
      {1, 2},
      {1, 3}
    ]) {
      for (final op in [TableOperation.before, TableOperation.after]) {
        final t = sample.change(true, indices, op);
        expect([
          for (var i = 0; i < t.rows; i++) t.cell(i, 0)
        ], [
          for (var i = 0; i < 4; i++) ...[
            if (indices.contains(i) && op == TableOperation.before) '',
            sample.cell(i, 0),
            if (indices.contains(i) && op == TableOperation.after) ''
          ]
        ]);
        expect(t.source().split('\n')[1], sample.source().split('\n')[1]);
      }
    }
    final promoted = sample.change(true, {0, 2}, TableOperation.delete);
    expect(promoted.cell(0, 0), '1');
    expect(promoted.change(false, {0, 2}, TableOperation.delete).source(),
        '|2|4|\n|:---:|---|\n|0|y|');
    expect(() => sample.change(true, {0, 1, 2, 3}, TableOperation.delete),
        throwsA(isA<FormatUnavailable>()));
  });
  test('Table editing preserves adjacent source and valid caret boundaries',
      () {
    const source = '前\r\n\r\n|a|b|\r\n|---|---|\r\n|😀|x|\r\n\r\n后';
    final value = caret(source, source.indexOf('😀') + 2);
    final target = format.tableTarget(value);
    final next =
        target.replace(value, target.table!.align({0}, ColumnAlignment.right));
    expect(next.text, source.replaceFirst('---', '---:'));
    expect(next.selection.start, next.text.indexOf('😀') + 2);
    expect(format.tableTarget(next).table!.rows, 2);
  });

  test('Table preserves literal cell markup, escaped bars and code', () {
    const raw = r'| **甲** *乙* ~~丙~~ | [链接](a) ![图](b) | `x|y`<br>a\|b |';
    final t = MarkdownTable.parse(['a|b|c', '---|---|---', raw]);
    expect(
        t
            .change(false, {1}, TableOperation.before)
            .change(false, {1}, TableOperation.delete)
            .align({0, 2}, ColumnAlignment.right)
            .source()
            .split('\n')
            .last,
        raw);
  });
  test(
      'Table rejects unsafe rows, fenced source, incomplete links and composing',
      () {
    for (final text in [
      '|a|b|\n|---|---|\n|c|',
      '```\n|x|\n|---|\n```',
      '|a|b|\n|---|---|\n|[a](x|y)|'
    ]) {
      expect(() => format.tableTarget(caret(text, text.indexOf('|') + 1)),
          throwsA(isA<FormatUnavailable>()));
    }
    expect(
        () => format.tableTarget(caret('中文', 1)
            .copyWith(composing: const TextRange(start: 0, end: 1))),
        throwsA(isA<FormatUnavailable>()));
  });
}
