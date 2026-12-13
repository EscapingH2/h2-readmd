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
  test('Link and image objects keep source, caret, active styles and direction',
      () {
    for (final obj in [
      r'[外部](https://example.org/a%20b)',
      r'![a\]b](目录/图.png)',
      '[文](a(b).pdf)'
    ]) {
      final engine = MarkdownFormatting();
      final source = '前 $obj 后';
      final original = caret(source, source.indexOf('(') + 2);
      var value = original;
      var bits = 0;
      final styles = [bold, italic, InlineFormat.strike];
      for (final cmd in [...styles, ...styles.reversed]) {
        final before = engine.status(value);
        expect(before.enabled & code.bit, 0);
        expect(
            () => engine.apply(value, code), throwsA(isA<FormatUnavailable>()));
        value = engine.apply(value, cmd);
        bits ^= cmd.bit;
        expect(value.text, contains(obj));
        expect(value.selection.isCollapsed, isTrue);
        expect(value.selection.start - value.text.indexOf(obj),
            original.selection.start - 2);
        expect(engine.status(value).active, bits, reason: value.text);
        final target = engine.linkTarget(value, image: obj.startsWith('!'));
        expect(target.range.textInside(value.text), obj);
      }
      expect(value, original);
      for (final cmd in styles) {
        final selected = select(source, obj, reverse: true);
        final result = engine.apply(selected, cmd);
        expect(result.selection.baseOffset,
            greaterThan(result.selection.extentOffset));
        expect(result.selection.textInside(result.text), obj);
        expect(engine.status(result).active, cmd.bit);
        expect(engine.apply(result, cmd), selected);
      }
      expect(
          engine
              .status(select(source, obj.substring(1, obj.length - 1)))
              .enabled,
          0);
      final touching = caret('左$obj右', 3);
      expect(engine.status(touching).enabled & italic.bit, 0);
      expect(() => engine.apply(touching, italic),
          throwsA(isA<FormatUnavailable>()));
      expect(engine.apply(touching, bold).text, '左**$obj**右');
    }
  });

  test('Adjacent crossing emphasis keeps all four visible styles on reparse',
      () {
    for (final letters in ['hhhh', '普通中文', 'abcd']) {
      final engine = MarkdownFormatting();
      final pair = engine.apply(
          TextEditingValue(
              text: letters,
              selection: const TextSelection(baseOffset: 1, extentOffset: 3)),
          bold);
      final result = engine.apply(
          TextEditingValue(
              text: pair.text,
              selection:
                  TextSelection(baseOffset: pair.text.length, extentOffset: 4)),
          italic);
      expect(result.text.replaceAll(RegExp('[*_]'), ''), letters);
      expect(engine.apply(result, italic).text, pair.text);
      final tail = letters[3];
      final prefix = '${letters[0]}**${letters[1]}*${letters[2]}***';
      final last = engine.apply(TextEditingValue(
          text: '$prefix$tail',
          selection: TextSelection(baseOffset: prefix.length, extentOffset: prefix.length + 1)), italic);
      expect(last.text, '${prefix}_${tail}_');
      final styles = [0, bold.bit, bold.bit | italic.bit, italic.bit];
      final positions = RegExp('[^*_]').allMatches(result.text).toList();
      for (var i = 0; i < positions.length; i++) {
        final m = positions[i];
        final selected = TextEditingValue(
            text: result.text,
            selection: TextSelection(baseOffset: m.start, extentOffset: m.end));
        expect(engine.status(selected).active, styles[i], reason: result.text);
      }
      expect(result.selection.baseOffset,
          greaterThan(result.selection.extentOffset));
    }
  });

  // Select by visible character, excluding the surrounding delimiters.
  TextEditingValue run(String text, int first, int last) {
    final positions = RegExp('[a-z]').allMatches(text).toList();
    return TextEditingValue(
        text: text,
        selection: TextSelection(
            baseOffset: positions[last].end,
            extentOffset: positions[first].start));
  }

  test('Crossing italic then bold separates adjacent bold delimiters', () {
    final engine = MarkdownFormatting();
    final first = engine.apply(run('hhhh', 1, 2), italic);
    final both = engine.apply(run(first.text, 2, 3), bold);
    expect(both.text, 'h*h**h***__h__');
    expect(engine.apply(both, bold).text, first.text);
  });

  for (final a in [bold, italic, InlineFormat.strike]) {
    for (final b in [bold, italic, InlineFormat.strike]) {
      if (a == b) continue;
      test('Overlap and adjacency: $a then $b', () {
        final engine = MarkdownFormatting();
        void verify(TextEditingValue v, List<int> styles) {
          expect(v.text.replaceAll(RegExp('[*_~]'), ''), 'abcd');
          for (var i = 0; i < styles.length; i++) {
            expect(engine.status(run(v.text, i, i)).active, styles[i],
                reason: v.text);
          }
        }

        final first = engine.apply(run('abcd', 1, 2), a);
        final both = engine.apply(run(first.text, 2, 3), b);
        verify(both, [0, a.bit, a.bit | b.bit, b.bit]);
        expect(both.selection.baseOffset,
            greaterThan(both.selection.extentOffset));
        final right = engine.apply(run('abcd', 2, 3), b);
        final reversed = engine.apply(run(right.text, 1, 2), a);
        verify(reversed, [0, a.bit, a.bit | b.bit, b.bit]);
        final withoutB = engine.apply(both, b);
        verify(withoutB, [0, a.bit, a.bit, 0]);
        final withoutA = engine.apply(run(both.text, 1, 2), a);
        verify(withoutA, [0, 0, b.bit, b.bit]);
        expect(engine.apply(run(withoutA.text, 2, 3), b).text, 'abcd');
        final adjacent = engine.apply(run(first.text, 3, 3), b);
        verify(adjacent, [0, a.bit, a.bit, b.bit]);
        expect(engine.apply(adjacent, b).text, first.text);
      });
    }
  }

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
