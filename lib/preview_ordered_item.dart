import 'package:flutter/material.dart';
import 'package:gpt_markdown/custom_widgets/unordered_ordered_list.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

/// The renderer lifts sibling blocks into a Column. Nested list items remain
/// block placeholders in their containing paragraph. Only inspect that level.
class PreviewOrderedItem extends StatelessWidget {
  const PreviewOrderedItem(this.number, this.child, this.config, {super.key});
  final String number;
  final Widget child;
  final GptMarkdownConfig config;

  static final _columns = Expando<int>();
  static int _digits(Widget parent) {
    var digits = 1;
    void marker(Widget? w) {
      if (w is PreviewOrderedItem && w.number.length > digits) {
        digits = w.number.length;
      }
    }

    void visit(InlineSpan span) {
      if (span is BlockWidgetSpan) {
        marker(span.bare);
      } else if (span is TextSpan && span.children != null) {
        span.children!.forEach(visit);
      }
    }

    if (parent is Column) parent.children.forEach(marker);
    if (parent is RichText) visit(parent.text);
    return digits;
  }

  @override
  Widget build(BuildContext context) {
    var digits = number.length;
    context.visitAncestorElements((element) {
      final w = element.widget;
      if (w is! Column && w is! RichText) return true;
      final widest = _columns[w] ??= _digits(w);
      if (widest > digits) digits = widest;
      return false;
    });
    final style = DefaultTextStyle.of(context)
        .style
        .merge(config.style)
        .copyWith(
            fontWeight: FontWeight.w100,
            fontFeatures: const [FontFeature.tabularFigures()]);
    // Preserve the renderer's baseline, scaling and non-selectable marker.
    var extra = 0.0;
    if (digits > number.length) {
      final painter = TextPainter(
          text: TextSpan(text: '0', style: style),
          textDirection: config.textDirection,
          textScaler: config.blocksRenderDirectly
              ? MediaQuery.textScalerOf(context)
              : TextScaler.noScaling)
        ..layout();
      extra = (digits - number.length) * painter.width;
      painter.dispose();
    }
    return OrderedListView(
        no: '$number.',
        padding: 6 + extra,
        style: style,
        scalesItsOwnText: config.blocksRenderDirectly,
        textDirection: config.textDirection,
        child: child);
  }
}
