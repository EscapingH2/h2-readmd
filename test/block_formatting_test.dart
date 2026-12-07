import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_reader/markdown_formatting.dart';

TextEditingValue range(String text, int base, [int? extent]) =>
    TextEditingValue(
        text: text,
        selection:
            TextSelection(baseOffset: base, extentOffset: extent ?? base));
TextEditingValue all(String s) => range(s, 0, s.length);

void main() {
  final engine = MarkdownFormatting();
  test(
      'Heading levels replace ATX syntax and preserve selection direction, CRLF and quote',
      () {
    final doc = '> ## 甲 ###\r\n> 乙\r\n\r\n丙';
    final v = range(doc, doc.indexOf('丙'), 0);
    expect(engine.blockStatus(v).heading, isNull);
    for (final heading in BlockFormat.values.skip(1).take(6)) {
      final next = engine.apply(v, heading);
      expect(next.text,
          '> ${'#' * heading.index} 甲 ###\r\n> ${'#' * heading.index} 乙\r\n\r\n丙');
      expect(engine.blockStatus(next).heading, heading.index);
      expect(
          next.selection.baseOffset, greaterThan(next.selection.extentOffset));
      expect(engine.apply(next, BlockFormat.paragraph).text,
          '> 甲\r\n> 乙\r\n\r\n丙');
    }
    expect(
        engine.apply(range('', 0), BlockFormat.h2).selection.extentOffset, 3);
  });
  test('Numbering widens at ten and shifts descendants by marker width only',
      () {
    final v = all('9. A\n- B\n  continuation\n  - child\n    more\n- C');
    final numbered = engine.apply(v, BlockFormat.ordered);
    expect(numbered.text,
        '9. A\n10. B\n    continuation\n    1. child\n       more\n11. C');
    final partial = range(v.text, v.text.indexOf('B'));
    final onlyB = engine.apply(partial, BlockFormat.ordered);
    expect(onlyB.text,
        '9. A\n10. B\n    continuation\n    - child\n      more\n- C');
    expect(onlyB.text[onlyB.selection.extentOffset], 'B');
  });
  test('Task main toggle, assignments and state inversion are distinct', () {
    final v = all('- [X] A\n2. B\nC');
    // Use independent items; an unmarked lazy continuation remains text.
    expect(engine.apply(v, BlockFormat.task).text, '- [X] A\n- [ ] B\nC');
    final tasks = all('- [X] A\n- [ ] B');
    expect(engine.blockStatus(tasks).checked, isNull);
    expect(engine.blockStatus(engine.apply(tasks, BlockFormat.checked)).checked,
        isTrue);
    expect(engine.apply(tasks, BlockFormat.checked).text, '- [X] A\n- [x] B');
    expect(engine.apply(tasks, BlockFormat.unchecked).text, '- [ ] A\n- [ ] B');
    expect(engine.apply(tasks, BlockFormat.toggle).text, '- [ ] A\n- [x] B');
    expect(engine.apply(tasks, BlockFormat.task).text, 'A\nB');
    expect(
        engine
            .apply(
                engine.apply(tasks, BlockFormat.checked), BlockFormat.checked)
            .text,
        '- [X] A\n- [x] B');
    expect(engine.apply(all('plain\n- [X] A'), BlockFormat.toggle).text,
        'plain\n- [ ] A');
  });
  test('Quote commands change each selected line relative to its own depth',
      () {
    const text = '甲\r\n> 乙\r\n>> 丙\r\n丁';
    final v = range(text, text.indexOf('丁'), 0);
    final deeper = engine.apply(v, BlockFormat.quote);
    expect(deeper.text, '> 甲\r\n> > 乙\r\n> >> 丙\r\n丁');
    expect(deeper.selection.baseOffset,
        greaterThan(deeper.selection.extentOffset));
    expect(engine.blockStatus(deeper).quote, isTrue);
    expect(engine.apply(deeper, BlockFormat.decreaseQuote), v);
    expect(
        engine.apply(v, BlockFormat.decreaseQuote).text, '甲\r\n乙\r\n> 丙\r\n丁');
    final cleared = engine.apply(v, BlockFormat.clearQuote);
    expect(cleared.text, '甲\r\n乙\r\n丙\r\n丁');
    expect(engine.apply(cleared, BlockFormat.clearQuote), same(cleared));
    expect(engine.apply(cleared, BlockFormat.decreaseQuote), same(cleared));
  });
  test(
      'Quote commands preserve lists, selected blank lines and protected containers',
      () {
    final v = all('  > > - [X] item\n  > >   - child\n  > >   continued');
    expect(engine.apply(v, BlockFormat.clearQuote).text,
        '- [X] item\n  - child\n  continued');
    expect(engine.apply(all('甲\n\n乙'), BlockFormat.quote).text, '> 甲\n> \n> 乙');
    for (final cmd in [
      BlockFormat.quote,
      BlockFormat.decreaseQuote,
      BlockFormat.clearQuote
    ]) {
      expect(() => engine.apply(range('> - item\n>   - child', 6), cmd),
          throwsA(isA<FormatUnavailable>()));
    }
  });
  test('Atomic refusal for protected ranges and unsafe ownership', () {
    for (final v in [
      all('甲\n```\n乙\n```'),
      range('标题\n===', 0),
      all('| a | b |\n|---|---|'),
      range('- parent\n  - child', 3)
    ]) {
      expect(() => engine.apply(v, BlockFormat.bullet),
          throwsA(isA<FormatUnavailable>()));
    }
    expect(
        () =>
            engine.apply(range('- item\n  continued', 12), BlockFormat.ordered),
        throwsA(isA<FormatUnavailable>()));
    expect(engine.apply(range('> - [X] 子', 8), BlockFormat.h3).text,
        '> - [X] ### 子');
    expect(
        () => engine.apply(
            range('- parent\n  > quoted child', 3), BlockFormat.ordered),
        throwsA(isA<FormatUnavailable>()));
    expect(engine.apply(all('用 `a | b` 表示'), BlockFormat.h1).text,
        '# 用 `a | b` 表示');
    expect(
        engine
            .apply(range('9. A\n- B\n  - C', 5, 9), BlockFormat.ordered)
            .selection
            .end,
        '9. A\n10. B\n'.length);
  });
}
