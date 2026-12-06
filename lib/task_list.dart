import 'package:flutter/material.dart';
import 'package:gpt_markdown/custom_widgets/bidi_rich_text.dart' show BidiText;
import 'package:gpt_markdown/gpt_markdown.dart';

Widget buildTaskCheckbox(
  BuildContext context,
  bool checked,
  Widget label,
  CheckboxStyle style,
) =>
    _TaskRow(checked: checked, label: label);

Widget buildTaskAwareListItem(
  BuildContext context,
  Widget child,
  GptMarkdownConfig config,
) {
  // In gpt_markdown 1.4 the list builder receives the rendered paragraph.
  // Nested paragraphs have an extra MediaQuery.withNoTextScaling wrapper.
  var paragraph = child;
  if (!config.blocksRenderDirectly && child is Builder) {
    final wrapper = child.builder(context);
    if (wrapper is MediaQuery) paragraph = wrapper.child;
  }
  final span = switch (paragraph) {
    Text(:final textSpan) => textSpan,
    BidiText(:final textSpan) => textSpan,
    _ => null,
  };
  final parts = span is TextSpan ? span.children : null;
  if (parts?.firstOrNull case final RevealableSpan first) {
    if (first.children?.firstOrNull
        case BlockWidgetSpan(bare: _TaskRow(:final checked))) {
      // Replace only the leading checkbox block. Indented continuations and
      // sublists stay with the label, under the same hanging indent.
      final label = config.getRich(
        TextSpan(children: [...first.content, ...parts!.skip(1)]),
        ambientScaling: config.blocksRenderDirectly,
      );
      return _TaskRow(checked: checked, label: label, style: config.style);
    }
  }
  // Delegate the original marker, spacing and scaling to the package.
  return unorderedListItem(
      context,
      GptMarkdownConfig(
        style: config.style,
        styleSheet: config.styleSheet,
        textDirection: config.textDirection,
        blocksRenderDirectly: config.blocksRenderDirectly,
      ),
      child);
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({required this.checked, required this.label, this.style});
  final bool checked;
  final Widget label;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final body = DefaultTextStyle.of(context).style.merge(style);
    final size = MarkdownTextScaling.fontSize(context, body.fontSize ?? 16);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Center the marker on the first line, including for multiline labels.
        // The checkbox paints no glyph for the preview finder to align.
        SizedBox(
          width: size,
          height: size * (body.height ?? 1.2),
          child: Center(
            child: FittedBox(
              child: SizedBox.square(
                dimension: Checkbox.width,
                child: Checkbox(
                  value: checked,
                  onChanged: null,
                  fillColor: WidgetStatePropertyAll(
                    checked ? scheme.onSurface : Colors.transparent,
                  ),
                  side: BorderSide(color: scheme.onSurface, width: 1.6),
                  checkColor: scheme.surface,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(child: label),
      ],
    );
  }
}
