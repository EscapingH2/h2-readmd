import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/plusparse/inline_parser.dart' show parseInline;
import 'package:gpt_markdown/plusparse/plusparse.dart';
import 'package:markdown_reader/document_history.dart';
import 'package:markdown_reader/markdown_formatting.dart';

typedef _Run = ({InlineFormat format, int start, int end});

TextEditingValue _select(String source, _Run run, {required bool reverse}) {
  final chars = 'h'.allMatches(source).toList();
  final start = chars[run.start].start;
  final end = chars[run.end - 1].end;
  return TextEditingValue(
    text: source,
    selection: TextSelection(
      baseOffset: reverse ? end : start,
      extentOffset: reverse ? start : end,
    ),
  );
}

// Check the renderer's tree independently of the toolbar's status calculation.
void _verify(TextEditingValue value, List<_Run> runs, String description) {
  final visible = StringBuffer();
  final styles = <int>[];
  void visit(List<MdNode> nodes, int mask) {
    for (final node in nodes) {
      switch (node) {
        case MdText(:final text):
          visible.write(text);
          styles.addAll(List.filled(text.length, mask));
        case MdBold(:final children):
          visit(children, mask | InlineFormat.bold.bit);
        case MdItalic(:final children):
          visit(children, mask | InlineFormat.italic.bit);
        case MdStrike(:final children):
          visit(children, mask | InlineFormat.strike.bit);
        default:
          fail('Unexpected markup in $description: $node');
      }
    }
  }

  visit(parseInline(value.text, true), 0);
  final expected = List.filled(4, 0);
  for (final run in runs) {
    for (var i = run.start; i < run.end; i++) {
      expected[i] |= run.format.bit;
    }
  }
  final reason = '$description: ${value.text}';
  expect(visible.toString(), 'hhhh', reason: reason);
  expect(styles, expected, reason: reason);
}

void main() {
  const formats = [InlineFormat.bold, InlineFormat.italic, InlineFormat.strike];
  final runs = [
    for (final format in formats)
      for (var start = 0; start < 4; start++)
        for (var end = start + 1; end <= 4; end++)
          (format: format, start: start, end: end),
  ];

  test(
      'All four-character emphasis pairs, both cancellation orders and history',
      () {
    final failures = <String>[];
    var applied = 0, cancelled = 0;
    for (final a in runs) {
      for (final b in runs) {
        if (a.format == b.format) continue;
        final engine = MarkdownFormatting();
        final controller = TextEditingController(text: 'hhhh');
        final history = DocumentHistory(controller);
        var step = 'apply';
        final pair = '$a then $b';
        TextEditingValue toggle(_Run run, List<_Run> expected) {
          final reverse = run == b;
          final before = _select(controller.text, run, reverse: reverse);
          controller.value = before;
          final after = engine.apply(before, run.format);
          _verify(after, expected, '$pair $step');
          expect(after.selection,
              _select(after.text, run, reverse: reverse).selection,
              reason: pair);
          history.replace(after);
          history.undo();
          expect(controller.value, before, reason: pair);
          history.redo();
          expect(controller.value, after, reason: pair);
          return after;
        }

        try {
          toggle(a, [a]);
          final both = toggle(b, [a, b]);
          applied++;
          for (final (remove, keep) in [(a, b), (b, a)]) {
            step = 'remove ${remove.format} from ${both.text}';
            toggle(remove, [keep]);
            toggle(keep, []);
            cancelled++;
            history.undo();
            history.undo();
            expect(controller.text, both.text);
          }
          history.undo();
          history.undo();
          expect(controller.text, 'hhhh');
          expect(history.canUndo, isFalse);
        } on FormatUnavailable catch (e) {
          failures.add('$pair $step ${e.reason}');
        } finally {
          history.dispose();
          controller.dispose();
        }
      }
    }
    debugPrint(
        'Applied $applied, cancelled $cancelled, rejected ${failures.length}');
    expect(failures, isEmpty);
    expect(applied, 600);
    expect(cancelled, 1200);
  });
}
