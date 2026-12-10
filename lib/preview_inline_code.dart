import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'preview_image.dart';
import 'preview_text_config.dart';
import 'windows_typography.dart';

// The renderer caches spans independently of builder callbacks. Include the
// content width in its cache comparison while keeping the sliver mounted.
class PreviewMarkdownConfig extends PreviewTextConfig {
  PreviewMarkdownConfig(
      {required this.availableWidth,
      required this.document,
      super.style,
      super.styleSheet,
      super.onLinkTap,
      super.orderedListBuilder,
      super.checkboxBuilder,
      super.unOrderedListBuilder})
      : super(
            imageBuilder: availableWidth == null
                ? null
                : (context, url, width, height) =>
                    previewImage(context, url, width, height, document),
            inlineCodeBuilder: availableWidth == null
                ? null
                : (context, code, style, chip) => _buildInlineCode(
                    context, code, style, chip, availableWidth));

  final double? availableWidth;
  final String? document;

  @override
  bool isSame(GptMarkdownConfig other) =>
      other is PreviewMarkdownConfig &&
      document == other.document &&
      availableWidth == other.availableWidth &&
      super.isSame(other);
}

const _inset = 4.0;
final _identifier = RegExp(r'^[\p{Script=Latin}\p{Nd}_]', unicode: true);

InlineSpan _buildInlineCode(BuildContext context, String code, TextStyle style,
    InlineCodeStyle codeStyle, double availableWidth) {
  if (code.isEmpty) return const TextSpan();
  final chars = code.characters;
  final first = chars.first;
  final last = chars.last;

  // Keep complete edge words together when they can fit on a fresh line.
  // If an identifier needs an emergency wrap, leave its interior in the
  // surrounding paragraph. Never split a combined character or emoji.
  String edgeWord(Iterable<String> graphemes, String outer, bool reverse) {
    if (!_identifier.hasMatch(outer)) return outer;
    final parts = graphemes.takeWhile(_identifier.hasMatch).toList();
    if (parts.length == 1) return outer;
    final word = (reverse ? parts.reversed : parts).join();
    final painter = TextPainter(
      text: TextSpan(
          text: word, style: DefaultTextStyle.of(context).style.merge(style)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final fits =
        painter.width + (word == code ? 2 : 1) * _inset <= availableWidth;
    painter.dispose();
    return fits ? word : outer;
  }

  WidgetSpan edge(String text, {bool start = false, bool end = false}) =>
      baselineWidgetSpan(Padding(
        padding: EdgeInsetsDirectional.only(
            start: start ? _inset : 0, end: end ? _inset : 0),
        child: Text.rich(
          windowsTextSpan(text),
          style: style,
          textScaler: TextScaler.noScaling,
          textHeightBehavior: const TextHeightBehavior(
              applyHeightToFirstAscent: false, applyHeightToLastDescent: false),
        ),
      ));
  final head = edgeWord(chars, first, false);
  final single = head == code;
  final tail = single ? '' : edgeWord(chars.toList().reversed, last, true);
  final middle = code.substring(head.length, code.length - tail.length);
  return CodeTextSpan.revealing(style: style, codeStyle: codeStyle, children: [
    edge(head, start: true, end: single),
    if (middle.isNotEmpty) windowsTextSpan(middle),
    if (!single) edge(tail, end: true),
  ]);
}
