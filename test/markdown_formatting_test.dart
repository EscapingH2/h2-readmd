import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_reader/markdown_formatting.dart';

TextEditingValue select(String source, String value, {bool reverse = false}) {
  final start = source.indexOf(value);
  expect(start, greaterThanOrEqualTo(0));
  return TextEditingValue(
      text: source,
      selection: TextSelection(
          baseOffset: reverse ? start + value.length : start,
          extentOffset: reverse ? start : start + value.length));
}

TextEditingValue caret(String source, int at) => TextEditingValue(
    text: source, selection: TextSelection.collapsed(offset: at));

void main() {
  const bold = InlineFormat.bold,
      italic = InlineFormat.italic,
      code = InlineFormat.code;
  test('Each command wraps, retains backwards payload and unwraps', () {
    for (final f in InlineFormat.values) {
      final engine = MarkdownFormatting();
      final v = select('前 中文🙂 后', '中文🙂', reverse: true);
      final next = engine.apply(v, f);
      expect(next.text, '前 ${f.marker}中文🙂${f.marker} 后');
      expect(
          next.selection.baseOffset, greaterThan(next.selection.extentOffset));
      expect(next.selection.textInside(next.text), '中文🙂');
      expect(engine.apply(next, f), v);
    }
  });
  test('Mixed emphasis is unified and partial removal preserves the rest', () {
    final engine = MarkdownFormatting();
    final mixed = select('**甲**和乙', '**甲**和乙');
    expect(engine.status(mixed).active, 0);
    expect(engine.apply(mixed, bold).text, '**甲和乙**');
    expect(engine.apply(select('**甲乙丙**', '乙'), bold).text, '**甲**乙**丙**');
    expect(engine.apply(caret('***甲乙***', 4), bold).text, '*甲乙*');
    expect(engine.apply(caret('***甲乙***', 4), italic).text, '**甲乙**');
    expect(
        engine.apply(select('_甲_ 和 **乙**', '乙'), italic).text, '_甲_ 和 ***乙***');
  });

  test('Touching emphasis merges on either side without changing unselected styles', () {
    final engine = MarkdownFormatting();
    for (final format in [bold, italic, InlineFormat.strike]) {
      final m = format.marker;
      for (final source in ['是$m甲$m', '$m甲$m是', '$m乙$m是$m甲$m']) {
        final input = select(source, '是', reverse: true);
        final result = engine.apply(input, format);
        expect(result.text, '$m${source.replaceAll(m, '')}$m');
        expect(result.selection.textInside(result.text), '是');
        expect(result.selection.baseOffset, greaterThan(result.selection.extentOffset));
        expect(engine.apply(result, format).text, source);
      }
    }
    expect(engine.apply(select('这是**加*粗*文字**', '是'), bold).text,
        '这**是加*粗*文字**');
    final unsafe = select('这是**粗体**', '是*');
    expect(() => engine.apply(unsafe, bold), throwsA(isA<FormatUnavailable>()));
  });
  test('Empty pairs toggle only at the original insertion point', () {
    final engine = MarkdownFormatting();
    final v = caret('', 0);
    for (final f in InlineFormat.values) {
      final next = engine.apply(v, f);
      expect(next.selection.extentOffset, f.marker.length);
      expect(engine.status(next).active, f.bit);
      expect(engine.apply(next, f), v);
    }
    expect(engine.status(caret('****', 2)).active, 0);
  });
  test('Code delimiters, escaping, raw CRLF and multi-line atomic rejection',
      () {
    final engine = MarkdownFormatting();
    final raw = select('x a`b y', 'a`b');
    final next = engine.apply(raw, code);
    expect(next.text, 'x ``a`b`` y');
    expect(engine.apply(next, code), raw);
    final v = caret('``a`**b**``', 6);
    expect(engine.status(v).active, code.bit);
    expect(engine.status(v).enabled & bold.bit, 0);
    expect(engine.apply(caret('`**甲**`', 3), code).text, '**甲**');
    expect(engine.status(caret('正文 `未结束\n**代码**`', 5)).enabled, 0);
    expect(engine.status(caret('正文 `未结束\n**代码**`', 12)).enabled, 0);
    expect(engine.status(caret(r'\*原文\*', 3)).active, 0);
    expect(engine.status(caret('**正文**', 1)).enabled, 0);
    expect(engine.status(caret('**正文**', 2)).active, bold.bit);
    expect(engine.status(caret('**正文**', 6)).active, 0);
    final multi = select('甲\r\n- 乙', '甲\r\n- 乙');
    expect(engine.apply(multi, bold).text, '**甲**\r\n- **乙**');
    final unsafe = select('甲\n```\n代码', '甲\n```\n代码');
    expect(() => engine.apply(unsafe, bold), throwsA(isA<FormatUnavailable>()));
    expect(engine.status(caret('```\na **b**', 8)).enabled, 0);
  });
  test('Cached cursor moves and tail edits preserve earlier fence checkpoints',
      () {
    final engine = MarkdownFormatting();
    final prefix = '带有 **加粗** 的普通中文段落，附带 `inline code`。\n' * 5000;
    var text = '$prefix**尾部**';
    expect(engine.status(caret(text, text.length - 2)).active, bold.bit);
    final initial = engine.scannedLines, parsed = engine.parsedLines;
    final timer = Stopwatch()..start();
    for (var i = 0; i < 80; i++) {
      engine.status(caret(text, text.length - 2 - i % 2));
    }
    expect(engine.scannedLines, initial);
    expect(engine.parsedLines, parsed);
    final cursorMicros = timer.elapsedMicroseconds;
    timer.reset();
    for (var i = 0; i < 80; i++) {
      text = prefix + (i.isEven ? '**尾部甲**' : '**尾部**');
      expect(engine.status(caret(text, text.length - 2)).active, bold.bit);
    }
    expect(engine.scannedLines, initial);
    final tailMicros = timer.elapsedMicroseconds;
    final firstEnd = text.indexOf('\n');
    text = '```${' ' * (firstEnd - 3)}${text.substring(firstEnd)}';
    expect(engine.status(caret(text, text.length - 2)).enabled, 0);
    expect(engine.scannedLines, greaterThan(initial));
    // Informational only; wall-clock timings vary across test machines.
    debugPrint('5000 lines, ${prefix.length} UTF-16 units; '
        '80 caret state queries: $cursorMicros us; 80 tail edit queries: $tailMicros us; '
        'tail prefix lines reparsed: 0');
  });
}
