import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_reader/formatting_toolbar.dart';
import 'package:markdown_reader/markdown_formatting.dart';

TextEditingValue at(String text, int start, [int? end]) => TextEditingValue(
    text: text,
    selection: TextSelection(baseOffset: start, extentOffset: end ?? start));

FormattingSession sessionFor(TextEditingValue value) {
  final editor = TextEditingController.fromValue(value);
  final session = FormattingSession(editor);
  addTearDown(editor.dispose);
  addTearDown(session.dispose);
  return session;
}

void main() {
  test('Empty pairs can be cancelled, never split, and differ from typed marks',
      () {
    for (final f in InlineFormat.values) {
      final session = sessionFor(at('', 0));
      final pair = session.execute(f, session.target)!;
      session.editor.value = pair;
      final state = session.liveStatus;
      expect(state.inline.enabled, f.bit);
      expect(state.inline.active, f.bit);
      expect(state.blocks, 0);
      expect(state.table, isFalse);
      expect(() => session.tableTarget(session.target),
          throwsA(isA<FormatUnavailable>()));
      expect(state.link, f != InlineFormat.code, reason: '$f');
      expect(state.image, state.link);
      if (state.link) {
        for (final image in [false, true]) {
          expect(session.linkTarget(session.target, image: image).range.start,
              f.marker.length);
        }
      }
      expect(session.execute(f, session.target), at('', 0));
      final manual = sessionFor(pair).value;
      expect(manual.inline.active, 0);
      expect(manual.table, isFalse);
    }
  });

  test('Fences, partial selections and table rulers protect their contents',
      () {
    for (final value in [
      at('~~~js\n- **abc**\n~~~', 11),
      at('```\nabc\n```', 5),
      at('~~~\nabc', 5),
      at('> ~~~\n> abc\n> ~~~', 9),
      at('~~~\nabc\n~~~', 1, 6),
    ]) {
      final state = sessionFor(value).value;
      expect(state.inline.enabled, 0);
      expect(state.blocks, state.fenced ? BlockFormat.codeBlock.bit : 0);
      expect(state.link || state.image || state.table, isFalse);
    }
    final ruler = sessionFor(at('|a|b|\n|---|---|\n|c|d|', 8)).value;
    expect(ruler.table, isTrue);
    final crossCells = sessionFor(at('|a|b|\n|---|---|\n|c|d|', 1, 4)).value;
    expect(crossCells.table, isTrue);
    expect(crossCells.inline.enabled, 0);
    expect(crossCells.link || crossCells.image, isFalse);
    final mixed = sessionFor(at('**a**b', 0, 6)).value;
    expect(mixed.allows(InlineFormat.bold), isTrue);
    expect(mixed.allows(InlineFormat.code), isFalse);
    expect(ruler.inline.enabled, 0);
    expect(ruler.blocks, 0);
    expect(ruler.link || ruler.image, isFalse);
    expect(sessionFor(at('|a|b|\n|---|---|\n|c|', 2)).value.table, isFalse);
  });

  test('Protect code payloads without locking a whole line containing code',
      () {
    const text = 'a `code` b';
    final session = sessionFor(at(text, 4));
    expect(session.value.blocks, 0);
    expect(session.value.inline.enabled, InlineFormat.code.bit);
    expect(session.value.link || session.value.image || session.value.table,
        isFalse);
    session.editor.selection = const TextSelection.collapsed(offset: 0);
    expect(session.value.allows(BlockFormat.h1), isTrue);
    session.editor.selection =
        const TextSelection(baseOffset: text.length, extentOffset: 0);
    expect(session.value.allows(BlockFormat.bullet), isTrue);
    expect(session.value.allows(BlockFormat.codeBlock), isTrue);
  });

  test('Safe nested styles and independent task, quote and link actions', () {
    final nested = sessionFor(at('***bold***', 4)).value;
    expect(
        nested.inline.active, InlineFormat.bold.bit | InlineFormat.italic.bit);
    expect(nested.allows(BlockFormat.h1), isTrue);
    expect(nested.allows(BlockFormat.ordered), isTrue);
    expect(nested.table, isFalse);
    final parent = sessionFor(at('- [x] parent\n  - child', 8)).value;
    expect(parent.allows(BlockFormat.task), isFalse);
    expect(parent.allows(BlockFormat.checked), isTrue);
    expect(parent.allows(BlockFormat.toggle), isTrue);
    expect(parent.allows(BlockFormat.quote), isFalse);
    final plain = sessionFor(at('', 0)).value;
    expect(plain.allows(BlockFormat.clearQuote), isFalse);
    expect(plain.allows(BlockFormat.toggle), isFalse);
    expect(plain.allows(BlockFormat.checked), isTrue);
    expect(plain.allows(BlockFormat.quote), isTrue);
    final continuation = sessionFor(at('- item\n  body', 10)).value;
    expect(continuation.allows(BlockFormat.ordered), isFalse);
    expect(continuation.allows(BlockFormat.quote), isFalse);
    final link = sessionFor(at('one\n[abc](url)', 6)).value;
    expect(link.link, isTrue);
    expect(link.image || link.table, isFalse);
    final image = sessionFor(at('![abc](url)', 11, 0)).value;
    expect(image.image, isTrue);
    expect(image.link || image.table, isFalse);
    final mixed = sessionFor(at('**abc** and [abc](url)', 4, 16)).value;
    expect(mixed.link || mixed.image || mixed.table, isFalse);
    expect(mixed.inline.enabled, 0);
  });

  test('Offered actions pass final checks on representative targets', () {
    for (final value in [
      at('', 0),
      at('plain', 2),
      at('plain', 4, 1),
      at('**abc**', 4),
      at('***abc***', 4),
      at('**abc**', 2, 5),
      at('a `code`', 4),
      at('> - [x] item', 10),
      at('## title', 6),
      at('> a\nplain', 9, 0),
      at('~~~\nabc\n~~~', 5),
      at('one\ntwo', 1, 6),
      at('[abc](url)', 4),
      at('![abc](url)', 3),
      at('|a|b|\n|---|---|\n|c|d|', 17),
    ]) {
      final session = sessionFor(value);
      final state = session.value;
      for (final cmd in <FormatCommand>[
        ...InlineFormat.values,
        ...BlockFormat.values
      ]) {
        if (!state.allows(cmd)) continue;
        expect(() => MarkdownFormatting().apply(value, cmd), returnsNormally,
            reason: '$cmd $value');
      }
      if (state.link) {
        expect(() => session.linkTarget(session.target), returnsNormally);
      }
      if (state.image) {
        expect(() => session.linkTarget(session.target, image: true),
            returnsNormally);
      }
      if (state.table) {
        expect(() => session.tableTarget(session.target), returnsNormally);
      }
    }
  });

  test('Live command validation respects revision, composition and preview',
      () {
    final session = sessionFor(at('text', 2));
    final captured = session.target;
    session.editor.value = at('~~~\nabc', 6);
    expect(session.execute(InlineFormat.bold, captured), isNull);
    expect(session.execute(InlineFormat.bold, session.target), isNull);
    final committed = session.value;
    session.editor.value =
        at('pinyin', 6).copyWith(composing: const TextRange(start: 0, end: 6));
    expect(session.value, committed);
    session.setEditable(false);
    expect(session.value.blocks, 0);
    expect(session.value.inline.enabled, 0);
    expect(session.value.table || session.value.image || session.value.link,
        isFalse);
  });
}
