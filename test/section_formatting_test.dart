import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_reader/markdown_formatting.dart';

void main() {
  final engine = MarkdownFormatting();
  const code = BlockFormat.codeBlock, rule = BlockFormat.rule;
  TextEditingValue v(String text, int start, [int? end]) => TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: start, extentOffset: end ?? start));
  test('Templates keep the sentence intact and follow local line endings', () {
    for (final (input, offset, expected, caret) in [
      ('', 0, '```\n\n```', 4),
      ('中文', 2, '中文\n```\n\n```', 7),
      ('a\r\n\r\nb', 3, 'a\r\n```\r\n\r\n```\r\nb', 8),
      ('a\r\nb', 4, 'a\r\nb\r\n```\r\n\r\n```', 11)
    ]) {
      final next = engine.apply(v(input, offset), code);
      expect(next.text, expected);
      expect(next.selection, TextSelection.collapsed(offset: caret));
      expect(engine.inClosedFence(next), isTrue);
      expect(engine.status(next).enabled, 0);
    }
  });
  test(
      'Wraps complete lines, preserves reversed text selection and avoids delimiter collisions',
      () {
    const source = 'alpha ``` ~~~~~\r\nbeta\r\nlast';
    final value = v(source, source.indexOf('last'), 2);
    final wrapped = engine.apply(value, code);
    expect(wrapped.text, '````\r\nalpha ``` ~~~~~\r\nbeta\r\n````\r\nlast');
    expect(wrapped.selection.baseOffset,
        greaterThan(wrapped.selection.extentOffset));
    expect(SectionFormatting.partialLines(value), isTrue);
    expect(engine.apply(wrapped, code).text, source);
    const example = 'intro\n```md\nliteral\n```\nend';
    expect(engine.apply(v(example, 0, example.length), code).text,
        '~~~\n$example\n~~~');
  });
  test(
      'Removes both fence lines and info, leaves literal quoted markers and indentation untouched',
      () {
    const text = '```dart\r\n> ```\r\n    ```\r\n  data\r\n````\r\nnext';
    final pos = text.indexOf('data');
    final inside = v(text, pos);
    expect(engine.inClosedFence(inside), isTrue);
    final out = engine.apply(inside, code);
    expect(out.text, '> ```\r\n    ```\r\n  data\r\nnext');
    expect(out.text.substring(out.selection.start), startsWith('data'));
    expect(engine.apply(v('~~~lang\n~~~\na', 1), code).text, 'a');
    expect(engine.apply(v('~~~lang\n\n~~~\na', 1), code).text, '\na');
  });
  test('Ambiguous fence and container edits are atomic refusals', () {
    for (final value in [
      v('```\nx', 4),
      v('```\nx\n```', 0, 4),
      v('```\nx\n```\na\n~~~\ny', 4, 17),
      v('> ```\n> x\n> ```', 8)
    ]) {
      expect(engine.inClosedFence(value), isFalse);
      expect(
          () => engine.apply(value, code), throwsA(isA<FormatUnavailable>()));
    }
    for (final text in [
      '- item',
      '> text',
      'a | b\n--- | ---',
      'a\n===',
      '```\nx\n```'
    ]) {
      expect(() => engine.apply(v(text, 0), rule),
          throwsA(isA<FormatUnavailable>()));
    }
  });
  test(
      'Rules reuse blank lines, preserve selection end boundary and avoid Setext',
      () {
    for (final (source, caret, expected) in [
      ('', 0, '---'),
      ('a\n\n', 3, 'a\n\n---'),
      ('a\n\nb', 2, 'a\n\n---\n\nb'),
      ('# title\r\n- item', 7, '# title\r\n\r\n---\r\n\r\n- item'),
      ('a\n> text', 1, 'a\n\n---\n\n> text'),
      ('a\n```\nx\n```', 1, 'a\n\n---\n\n```\nx\n```'),
      ('~~~\nx\n~~~', 9, '~~~\nx\n~~~\n\n---')
    ]) {
      expect(engine.apply(v(source, caret), rule).text, expected);
    }
    expect(() => engine.apply(v('a\nb\nc', 4, 0), rule),
        throwsA(isA<FormatUnavailable>()));
  });

  test(
      'Line-end insertion and cache distinguish mid-line, selections and unwrap',
      () {
    for (final text in ['abcd', '[link](url)', '![alt](path)', '中文\r\n后']) {
      final end = text.split('\r').first.length;
      for (final cmd in [code, rule]) {
        for (final pos in [1, end, 0, end]) {
          final value = v(text, pos);
          expect(engine.blockOptions(value).enabled & cmd.bit != 0, pos == end);
          if (pos == end) {
            expect(engine.apply(value, cmd).text,
                startsWith(text.substring(0, end)));
          } else {
            expect(() => engine.apply(value, cmd),
                throwsA(isA<FormatUnavailable>()));
          }
        }
        expect(engine.apply(v('a\n  \nb', 3), cmd).text,
            contains(cmd == code ? '```' : '---'));
      }
    }
    final selected = v('abc', 2, 1);
    expect(engine.blockOptions(selected).enabled & rule.bit, 0);
    expect(engine.apply(selected, code).text, '```\nabc\n```');
    final inside = v('~~~\nabc\n~~~', 5);
    expect(engine.apply(inside, code).text, 'abc');
  });
}
